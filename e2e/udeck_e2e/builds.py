"""uDeck, built for the lab: the release configuration, a throwaway feed and key.

An update check has to be run against real builds — the thing Sparkle downloads
and installs is an application bundle, and nothing smaller proves it works. So
the lab builds uDeck itself, twice, from the checkout it is running in: one
version to install and a newer one to be offered.

Three things make a lab build different from a build a person makes, and each
was decided rather than assumed:

* It goes to a directory of the run's own, never `dist/`, where the copies a
  person builds and uses live.
* It carries a version of the lab's choosing, in both keys — the one people read
  and `CFBundleVersion`, which is the one Sparkle compares.
* It stays a zip on this Mac and is unpacked only inside a machine. A lab build
  carries the release's bundle identifier, so an unpacked copy here could take
  the release's login item merely by being launched. Nothing in this module
  unpacks one.
* **It never reads its plugin catalogue from github.com.** uDeck reads the
  official catalogue by itself a few seconds after it starts, so every lab build
  — whichever check it is for — is pointed at the fake GitHub the plugin checks
  serve on the guest's loopback (`--test-plugins`, `plugin_repository`). A check
  that does not serve the fake leaves nothing listening there, and uDeck reads
  nothing; a build that shipped the real addresses would reach out to GitHub from
  every guest with a network, so `_verify` refuses it. One check alone keeps
  them — `smoke.real-pull-request`, which runs only when it is named, only on a
  GitHub runner, and is about the real GitHub (`smoke`) — and `_verify` holds
  its build to them exactly as `Sources/uDeck/Support/Info.plist` ships them.

**The compiling can be done once, elsewhere** (`--prebuilt DIR`). Every lab
build of one checkout is the same binary with a different Info.plist, a
different key and a different zip, so on GitHub one job compiles uDeck and the
jobs that run the checks only assemble, sign and zip it (`Scripts/make-app.sh
--prebuilt`). The directory says which commit it was compiled from
(`PREBUILT_COMMIT`), and a directory from another commit is refused
(`prebuilt_problem`): a check about a binary of some other checkout is a check
about nothing this run was asked.

A build of this checkout that is to be offered a *published* release carries
that release's public key instead (`PublicKey`), read out of the release's own
bundle: the private half lives only in GitHub's secrets, so this is the one way
a lab build can accept what the release key signed. Nothing is signed with it,
and the build is held to every rule above all the same (`Builder._verify`). A
released zip itself never comes through here (`releases`).

The signing key is made here and thrown away with the run. Sparkle's own
`generate_keys` would put a private key in the login keychain — a permanent
change to this Mac for a test that lasts minutes — so the key is generated in
Python and handed to `sign_update` as a file. Measured: that file holds the
base64 of the 32-byte seed, and a signature `sign_update` makes with it verifies
against the matching public key.
"""

from __future__ import annotations

import base64
import hashlib
import os
import plistlib
import shutil
import signal
import subprocess
import time
import zipfile
from collections.abc import Callable
from dataclasses import dataclass, field
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

from udeck_e2e import config, plugin_repository
from udeck_e2e.errors import LabError

Note = Callable[[str], None]

MAKE_APP = Path("Scripts") / "make-app.sh"

# Where the bundle's plist sits inside the zip the script makes.
INFO_PLIST = "uDeck.app/Contents/Info.plist"
# The plist the script starts from, which carries the addresses a release ships with — and GitHub's raw host.
SHIPPED_PLIST = Path("Sources") / "uDeck" / "Support" / "Info.plist"
GITHUB_RAW = "https://raw.githubusercontent.com"
# The Info.plist key a lab build reads each GitLab's API at (stage 4, R2): `{host: base URL}`.
HOST_MAP = "UDeckPluginsHostMap"


def host_map(plugins_url: str) -> dict[str, str]:
    """The host map a lab build pointed at the fake at `plugins_url` carries: each GitLab the fake answers as, and
    github.com's web for Sign in, on its own port of the same host (`config.HOST_MAP_PORTS`, `Scripts/make-app.sh`'s
    TEST_GITLAB_PORTS)."""
    scheme, _, rest = plugins_url.rstrip("/").partition("://")
    host = rest.split("/", 1)[0].rsplit(":", 1)[0]
    return {name: f"{scheme}://{host}:{port}" for name, port in config.HOST_MAP_PORTS.items()}

# What a directory of binaries compiled elsewhere has to hold (`--prebuilt`):
# the two products `make-app.sh` puts in the bundle, and the commit they were
# compiled from, in a file of its own.
PREBUILT_PRODUCTS = ("uDeck", "udeck-plugin")
PREBUILT_COMMIT = "commit"
# What the binaries are compiled from: a change to any of it in the working copy
# makes the commit's binaries someone else's.
COMPILED_FROM = ("Sources", "Packages", "Package.swift", "Package.resolved")


def prebuilt_problem(
    directory: Path,
    repo_root: Path,
    head: Callable[[Path], str | None] | None = None,
    changed: Callable[[Path], list[str] | None] | None = None,
) -> str | None:
    """Why the binaries in `directory` may not be this run's builds — or None when they may.

    They are this checkout's only when they were compiled from its commit and
    nothing they are compiled from has changed in the working copy since: the
    lab's checks are of the working copy, and binaries of the commit underneath
    an edit would check the code before it.
    """
    missing = [name for name in PREBUILT_PRODUCTS if not (directory / name).is_file()]
    if missing:
        return f"--prebuilt {directory} has no {', '.join(missing)}"
    try:
        commit = (directory / PREBUILT_COMMIT).read_text().strip()
    except OSError:
        return f"--prebuilt {directory} does not say which commit it was compiled from (no {PREBUILT_COMMIT} file)"
    checkout = (head or _head)(repo_root)
    if checkout is None:
        return "the lab could not read this checkout's commit, so it cannot tell whose binaries --prebuilt holds"
    if commit != checkout:
        return f"--prebuilt {directory} was compiled from {commit[:12]}, and this checkout is {checkout[:12]}"
    edited = (changed or _changed)(repo_root)
    if edited is None:
        return "the lab could not read whether this checkout's sources changed, so it cannot tell whose binaries --prebuilt holds"
    if edited:
        shown = ", ".join(edited[:3]) + (f" and {len(edited) - 3} more" if len(edited) > 3 else "")
        return f"--prebuilt {directory} was compiled from {commit[:12]}, and this working copy has changed {shown} since"
    return None


def _changed(repo_root: Path) -> list[str] | None:
    """What the working copy changed of what the binaries are compiled from (`COMPILED_FROM`), or None if git cannot say."""
    try:
        done = subprocess.run(
            ["git", "--no-optional-locks", "-C", str(repo_root), "status", "--porcelain", "--untracked-files=all",
             "--", *COMPILED_FROM],
            capture_output=True, text=True, timeout=30, check=False,
        )  # fmt: skip
    except (OSError, subprocess.SubprocessError):
        return None
    if done.returncode != 0:
        return None
    return [line[3:] for line in done.stdout.splitlines() if line.strip()]


def _head(repo_root: Path) -> str | None:
    try:
        done = subprocess.run(
            ["git", "--no-optional-locks", "-C", str(repo_root), "rev-parse", "HEAD"],
            capture_output=True, text=True, timeout=10, check=False,
        )  # fmt: skip
    except (OSError, subprocess.SubprocessError):
        return None
    return done.stdout.strip() if done.returncode == 0 else None


@dataclass(frozen=True)
class SigningKey:
    """A key pair for one run: the file `sign_update` signs with, and what the bundle carries."""

    private_key_file: Path = field(repr=False)
    public_key: str


@dataclass(frozen=True)
class PublicKey:
    """A key whose private half the lab does not have: a published release's, read out of its own bundle.

    A build carrying it accepts what the release key signed and nothing the lab
    can sign — which is the whole of what it is for: a build of this checkout that
    a published release can be offered to (`pairs`). Nothing is ever signed with it.
    """

    public_key: str


def make_key(directory: Path) -> SigningKey:
    """A throwaway EdDSA key for this run. Never the keychain, never the repository."""
    step = "making this run's signing key"
    try:
        directory.mkdir(parents=True, exist_ok=True)
        key = Ed25519PrivateKey.generate()
        seed = key.private_bytes(
            serialization.Encoding.Raw, serialization.PrivateFormat.Raw, serialization.NoEncryption()
        )
        public = key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        path = directory / "sparkle-key"
        # Written before anyone else can read it, not written and then narrowed.
        with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as file:
            file.write(base64.b64encode(seed).decode())
    except OSError as error:
        raise LabError(step, str(error)) from None
    return SigningKey(path, base64.b64encode(public).decode())


@dataclass(frozen=True)
class Build:
    """One lab build, as it sits on this Mac: a zip, never unpacked here."""

    version: str
    build_number: str
    zip: Path


class Builder:
    """Makes lab builds from the checkout the lab is running in."""

    def __init__(
        self,
        *,
        repo_root: Path,
        work_dir: Path,
        feed_url: str,
        key: SigningKey | PublicKey,
        note: Note,
        plugins_url: str | None = plugin_repository.base_url(),
        prebuilt: Path | None = None,
        identity: str | None = None,
        popen: Callable[..., subprocess.Popen[str]] = subprocess.Popen,
        seconds: float = config.BUILD_SECONDS,
        sleep: Callable[[float], None] = time.sleep,
        clock: Callable[[], float] = time.monotonic,
        killpg: Callable[[int, int], None] = os.killpg,
        getpgid: Callable[[int], int] = os.getpgid,
    ) -> None:
        self.repo_root = repo_root
        # A directory per feed: two checks serving their own appcast build the same
        # versions, and the second must not overwrite what the first is still using.
        # And per key when the key is a release's, so that a build carrying it never
        # stands where one carrying the run's own key does.
        mark = feed_url if isinstance(key, SigningKey) else f"{feed_url} {key.public_key}"
        self.work_dir = work_dir / hashlib.sha256(mark.encode()).hexdigest()[:8]
        self.feed_url = feed_url
        self.plugins_url = plugins_url
        self.prebuilt = prebuilt
        # A code-signing identity for `make-app.sh --sign`, or None for ad-hoc —
        # every lab build's way but one check's (`lab.yml`'s identity of the run).
        self.identity = identity
        self.key = key
        self.note = note
        self.seconds = seconds
        self._popen = popen
        self._sleep = sleep
        self._clock = clock
        self._killpg = killpg
        self._getpgid = getpgid

    def build(self, version: str, build_number: str) -> Build:
        """uDeck at `version`, zipped, pointed at this run's feed and key."""
        step = f"building uDeck {version} ({build_number}) for the lab"
        out = self.work_dir / f"{version}-{build_number}"
        self.note(f"   building uDeck {version} — the first one takes a few minutes")
        try:
            out.mkdir(parents=True, exist_ok=True)
        except OSError as error:
            raise LabError(step, f"could not prepare {out}: {error}") from None
        zip_path = out / f"uDeck-{version}.zip"
        try:
            self._call(
                [
                    str(self.repo_root / MAKE_APP),
                    "--out", str(out),
                    "--version", version,
                    "--build", build_number,
                    "--zip",
                    "--test-feed", self.feed_url,
                    "--test-key", self.key.public_key,
                    *(["--test-plugins", self.plugins_url] if self.plugins_url is not None else []),
                    *(["--prebuilt", str(self.prebuilt)] if self.prebuilt is not None else []),
                    *(["--sign", self.identity] if self.identity is not None else []),
                ],
                step,
                out / "build.log",
            )  # fmt: skip
            if not zip_path.is_file():
                raise LabError(step, f"{MAKE_APP} said it was done, but {zip_path.name} is not there")
            # Q41: nothing unpacked stays on this Mac. A bundle here would carry the
            # release's identifier and could take its login item by being launched.
            if (out / "uDeck.app").exists():
                raise LabError(step, f"{MAKE_APP} left {out / 'uDeck.app'} unpacked on this Mac")
            self._verify(zip_path, version, build_number, step)
        finally:
            # A build that died between assembling the bundle and zipping it —
            # a failed signature, a full disk, the deadline — leaves that bundle
            # behind. It carries the release's identifier, so it goes, whatever
            # else happened.
            self._remove_bundle(out / "uDeck.app")
        self.note(f"   built {self.shown(zip_path)} ({zip_path.stat().st_size // 1_000_000} MB)")
        return Build(version, build_number, zip_path)

    def _remove_bundle(self, bundle: Path) -> None:
        if not bundle.exists():
            return
        try:
            shutil.rmtree(bundle)
            self.note(f"   removed the bundle {self.shown(bundle)} that the build left behind")
        except OSError as error:
            self.note(f"   ⚠️ could not remove {self.shown(bundle)}, which carries the release's identifier: {error}")

    def _verify(self, zip_path: Path, version: str, build_number: str, step: str) -> None:
        """Read the bundle's plist out of the zip and check it is the build that was asked for.

        In memory: nothing is extracted here. A build that silently ignored an
        option would otherwise be found only by a check failing for the wrong
        reason — an update that is not newer, a feed nobody serves.
        """
        try:
            with zipfile.ZipFile(zip_path) as archive:
                plist = plistlib.loads(archive.read(INFO_PLIST))
        except (OSError, KeyError, ValueError, zipfile.BadZipFile) as error:
            raise LabError(step, f"could not read {INFO_PLIST} from the build: {error}") from None
        wanted = {
            "CFBundleShortVersionString": version,
            # The one Sparkle compares.
            "CFBundleVersion": build_number,
            "SUFeedURL": self.feed_url,
            "SUPublicEDKey": self.key.public_key,
            # The plugin catalogue, at the fake in the guest and never at GitHub:
            # a build that kept the shipped addresses reads github.com a few
            # seconds after every launch in every check. Only the smoke's build
            # (`plugins_url` None) keeps them, and is held to them as shipped.
            **(self._shipped_plugin_addresses(step) if self.plugins_url is None else {
                "UDeckPluginsAPIBase": f"{self.plugins_url.rstrip('/')}/api",
                "UDeckPluginsRawBase": f"{self.plugins_url.rstrip('/')}/raw",
            }),
            # The repository stays the official one's name, which is what the
            # fake answers for — and its number is the fake's, which the
            # catalogue's describe is held to; the shipped build's and the
            # smoke's are GitHub's own (stage 4, S4-13).
            "UDeckPluginsRepository": config.PLUGINS_REPOSITORY,
            "UDeckPluginsRepositoryID": (self._shipped_repository_id(step) if self.plugins_url is None
                                         else config.PLUGINS_REPOSITORY_ID),
            # The applications Sign in asks as (S4-23): the lab's made-up ones, which only the fake knows — or, in the
            # smoke's build, the shipped ones, the checkout's own.
            **(self._shipped_sign_in(step) if self.plugins_url is None else config.LAB_SIGN_IN),
        }
        wrong = [f"{key} is {plist.get(key)!r}, not {value!r}" for key, value in wanted.items() if plist.get(key) != value]
        # Where a lab build reads each GitLab: the fake's ports (`config.GITLAB_PORTS`), on the fake's host. A build as
        # shipped, and the smoke's, carry no map at all — one put into an installed build would send a host's
        # requests elsewhere, and the build says so under Your sources (stage 4, S4-21).
        mapped = plist.get(HOST_MAP)
        if self.plugins_url is None:
            self._shipped_host_map(step)
            if HOST_MAP in plist:
                wrong.append(f"{HOST_MAP} is {mapped!r}, and a build as shipped carries none")
        elif mapped != host_map(self.plugins_url):
            wrong.append(f"{HOST_MAP} is {mapped!r}, not {host_map(self.plugins_url)!r}")
        transport = plist.get("NSAppTransportSecurity")
        if not (isinstance(transport, dict) and transport.get("NSAllowsLocalNetworking") is True):
            # For the fake, plain HTTP on the loopback: a catalogue fetch refused
            # before the request left uDeck would be a silence every plugin check
            # read as uDeck's. Whether uDeck's own fetch needs it is not measured;
            # Sparkle's does not — a released 0.5.0, which lacks it, fetched the
            # lab's plain-HTTP appcast and archive on 127.0.0.1 (e2e/README.md,
            # updates.wrong-key with a real "from", 2026-10-09).
            wrong.append(f"NSAppTransportSecurity is {transport!r}, without NSAllowsLocalNetworking")
        identifier = str(plist.get("CFBundleIdentifier", ""))
        if identifier.endswith(".debug"):
            # A lab build has to be the application that is released, identifier
            # and all; a debug identifier would test something nobody ships.
            wrong.append(f"CFBundleIdentifier is {identifier!r}, which is the debug application")
        if wrong:
            raise LabError(step, "the build is not the one that was asked for: " + "; ".join(wrong))

    def _shipped_plugin_addresses(self, step: str) -> dict[str, str]:
        """The plugin catalogue's addresses as this checkout ships them (`SHIPPED_PLIST`): GitHub's own."""
        try:
            shipped = plistlib.loads((self.repo_root / SHIPPED_PLIST).read_bytes())
        except (OSError, ValueError) as error:
            raise LabError(step, f"could not read {SHIPPED_PLIST}: {error}") from None
        addresses = {key: shipped.get(key) for key in ("UDeckPluginsAPIBase", "UDeckPluginsRawBase")}
        if addresses != {"UDeckPluginsAPIBase": config.GITHUB_API, "UDeckPluginsRawBase": GITHUB_RAW}:
            raise LabError(step, f"{SHIPPED_PLIST} does not ship GitHub's own addresses: {addresses}")
        return addresses

    def _shipped_sign_in(self, step: str) -> dict[str, str]:
        """The applications Sign in asks as, as this checkout ships them (`SHIPPED_PLIST`): uDeck's own."""
        try:
            shipped = plistlib.loads((self.repo_root / SHIPPED_PLIST).read_bytes())
        except (OSError, ValueError) as error:
            raise LabError(step, f"could not read {SHIPPED_PLIST}: {error}") from None
        ids = {key: shipped.get(key) for key in config.SHIPPED_SIGN_IN}
        if ids != config.SHIPPED_SIGN_IN:
            raise LabError(step, f"{SHIPPED_PLIST} ships the Sign in applications {ids}, not {config.SHIPPED_SIGN_IN}")
        return ids

    def _shipped_host_map(self, step: str) -> None:
        """The checkout ships no host map (`SHIPPED_PLIST`): a lab build's own is written by make-app.sh alone."""
        try:
            shipped = plistlib.loads((self.repo_root / SHIPPED_PLIST).read_bytes())
        except (OSError, ValueError) as error:
            raise LabError(step, f"could not read {SHIPPED_PLIST}: {error}") from None
        if HOST_MAP in shipped:
            raise LabError(step, f"{SHIPPED_PLIST} ships {HOST_MAP} {shipped[HOST_MAP]!r}: a build as shipped carries none")

    def _shipped_repository_id(self, step: str) -> int:
        """The official repository's number as this checkout ships it (`SHIPPED_PLIST`): GitHub's own."""
        try:
            shipped = plistlib.loads((self.repo_root / SHIPPED_PLIST).read_bytes())
        except (OSError, ValueError) as error:
            raise LabError(step, f"could not read {SHIPPED_PLIST}: {error}") from None
        number = shipped.get("UDeckPluginsRepositoryID")
        if number != config.SHIPPED_REPOSITORY_ID:
            raise LabError(step, f"{SHIPPED_PLIST} ships UDeckPluginsRepositoryID {number!r}, not GitHub's own "
                                 f"{config.SHIPPED_REPOSITORY_ID} for {config.PLUGINS_REPOSITORY}")
        return number

    def shown(self, path: Path) -> str:
        try:
            return str(path.relative_to(self.repo_root))
        except ValueError:
            return str(path)

    def _call(self, args: list[str], step: str, log: Path) -> None:
        """Run the build, and make sure nothing of it outlives this call.

        The script is a shell that starts a compiler: killing the shell alone
        leaves `swift build` running — reparented, still compiling into the
        checkout, still holding SwiftPM's lock — after the lab has given up on it.
        So the build gets a session of its own (which also keeps Ctrl-C for the
        lab) and is ended by its process group: the shell and everything it
        started, together.
        """
        try:
            process = self._popen(
                args,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                errors="replace",
                cwd=str(self.repo_root),
                # See Tart.call: never the operator's terminal, and Ctrl-C belongs
                # to the lab, not to its children.
                stdin=subprocess.DEVNULL,
                start_new_session=True,
            )
        except OSError as error:
            raise LabError(step, f"could not run '{MAKE_APP}': {error}") from None
        try:
            out, err = process.communicate(timeout=self.seconds)
            timed_out = False
        except subprocess.TimeoutExpired:
            self._end_the_build(process)
            out, err = process.communicate()
            timed_out = True
        except BaseException:
            # Ctrl-C, or anything else that unwinds through here: the build does
            # not go on using the Mac after the lab has stopped.
            self._end_the_build(process)
            process.communicate()
            raise
        self._save(log, (out or "") + (err or "") + ("\n… killed at the deadline\n" if timed_out else ""))
        if timed_out:
            raise LabError(step, f"'{MAKE_APP}' did not finish in {self.seconds:.0f}s; its log says how far it got")
        if process.returncode != 0:
            lines = (err or out or "").strip().splitlines()
            said = lines[-1] if lines else f"exit {process.returncode}, no output"
            raise LabError(step, f"'{MAKE_APP}' exited {process.returncode}: {said}")

    def _end_the_build(self, process: subprocess.Popen[str]) -> None:
        """Stop the shell and everything it started, by their process group."""
        try:
            group = self._getpgid(process.pid)
        except OSError:
            return
        for sig, grace in ((signal.SIGTERM, config.BUILD_STOP_GRACE_SECONDS), (signal.SIGKILL, 0.0)):
            try:
                self._killpg(group, sig)
            except OSError:
                return
            deadline = self._clock() + grace
            while process.poll() is None and self._clock() < deadline:
                self._sleep(0.2)
            if process.poll() is not None:
                return

    def _save(self, log: Path, text: str) -> None:
        try:
            log.write_text(text, encoding="utf-8", errors="backslashreplace")
        except OSError as error:
            self.note(f"   could not save the build log: {error}")
