"""`Scripts/make-app.sh`, run for real against a toy checkout.

The expensive half of that script is `swift build`; everything the lab depends
on is the other half — where the bundle goes, which version it carries, and that
a lab build is left only as a zip. So the build is stubbed and the rest runs as
it does in earnest: PlistBuddy, ditto, codesign and all.
"""

import os
import plistlib
import signal
import shutil
import subprocess
import time
import zipfile
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
FEED = "http://127.0.0.1:8765/appcast.xml"
KEY = "WdWK0Ud4EIQS36TpiZy9POU3i8IY3R7vpo0qwkGEKa4="

# How long a build gets to go after it is signalled. Not a guess about the
# machine: the wait exists so that a build which refuses to stop is a failure
# rather than a hang, and the signal deliberately lands in whatever step the
# script is in — including codesign, which on a busy runner is not quick. Two
# minutes is long enough that only a build genuinely refusing to die reaches it.
STOPPING_SECONDS = 120


@pytest.fixture
def checkout(tmp_path):
    """A directory shaped like the repository, with the build already 'done'."""
    (tmp_path / "Scripts").mkdir()
    for name in ("make-app.sh", "adhoc.entitlements"):
        shutil.copy(REPO / "Scripts" / name, tmp_path / "Scripts" / name)
    support = tmp_path / "Sources" / "uDeck" / "Support"
    support.mkdir(parents=True)
    shutil.copy(REPO / "Sources" / "uDeck" / "Support" / "Info.plist", support / "Info.plist")
    built = tmp_path / ".build" / "release"
    built.mkdir(parents=True)
    # Real Mach-Os, so that codesign has something it can actually sign: the
    # application, the udeck-plugin command and the chat's helper that travel
    # inside it.
    shutil.copy("/bin/echo", built / "uDeck")
    shutil.copy("/bin/echo", built / "udeck-plugin")
    shutil.copy("/bin/echo", built / "udeck-agentd")
    stubs = tmp_path / "stubs"
    stubs.mkdir()
    (stubs / "swift").write_text("#!/bin/sh\nexit 0\n")
    (stubs / "swift").chmod(0o755)
    return tmp_path


def make_app(checkout, *args):
    assert "<<" not in (checkout / "Scripts" / "make-app.sh").read_text(), "make-app.sh writes a here-document"
    return subprocess.run(
        [str(checkout / "Scripts" / "make-app.sh"), *args],
        capture_output=True,
        text=True,
        timeout=180,
        cwd=str(checkout),
        env={**os.environ, "PATH": f"{checkout / 'stubs'}:{os.environ['PATH']}"},
    )


def plist_in(zip_path):
    with zipfile.ZipFile(zip_path) as archive:
        return plistlib.loads(archive.read("uDeck.app/Contents/Info.plist"))


def test_a_lab_build_lands_where_it_was_told_carries_both_versions_and_leaves_only_a_zip(checkout):
    done = make_app(
        checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99",
        "--zip", "--test-feed", FEED, "--test-key", KEY,
    )  # fmt: skip
    assert done.returncode == 0, done.stdout + done.stderr

    out = checkout / "lab-builds"
    assert [p.name for p in out.iterdir()] == ["uDeck-9.9.9.zip"]
    assert not (checkout / "dist").exists()

    plist = plist_in(out / "uDeck-9.9.9.zip")
    assert plist["CFBundleShortVersionString"] == "9.9.9"
    # What Sparkle compares when it decides whether an update is newer.
    assert plist["CFBundleVersion"] == "99"
    assert plist["SUFeedURL"] == FEED and plist["SUPublicEDKey"] == KEY
    assert plist["NSAppTransportSecurity"] == {"NSAllowsLocalNetworking": True}
    # A lab build is the released application, identifier and all.
    assert plist["CFBundleIdentifier"] == "place.unicorns.udeck"


def test_a_lab_build_reads_each_gitlab_the_fake_answers_as_on_its_own_port(checkout):
    """--test-plugins: GitHub at the fake's /api and /raw, and UDeckPluginsHostMap with each GitLab on its own port of the
    fake's host, as config.GITLAB_PORTS and builds.host_map name them; a build without it carries no map."""
    from udeck_e2e import builds, config

    done = make_app(checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99", "--zip",
                    "--test-plugins", "http://127.0.0.1:8766")
    assert done.returncode == 0, done.stdout + done.stderr
    plist = plist_in(checkout / "lab-builds" / "uDeck-9.9.9.zip")
    assert plist["UDeckPluginsAPIBase"] == "http://127.0.0.1:8766/api"
    assert plist["UDeckPluginsHostMap"] == builds.host_map("http://127.0.0.1:8766") == {
        host: f"http://127.0.0.1:{port}" for host, port in config.HOST_MAP_PORTS.items()}
    # Sign in (stage 4, R6): the lab's applications over the shipped ones.
    assert {key: plist.get(key) for key in config.LAB_SIGN_IN} == config.LAB_SIGN_IN
    shutil.rmtree(checkout / "lab-builds")
    done = make_app(checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99", "--zip")
    assert done.returncode == 0, done.stdout + done.stderr
    shipped = plist_in(checkout / "lab-builds" / "uDeck-9.9.9.zip")
    assert "UDeckPluginsHostMap" not in shipped
    assert {key: shipped.get(key) for key in config.SHIPPED_SIGN_IN} == config.SHIPPED_SIGN_IN


def test_the_command_travels_inside_the_bundle_signed_with_it(checkout):
    """Settings' Install command links ~/.local/bin/udeck-plugin to Contents/Helpers/udeck-plugin.

    So the bundle has to carry it there, executable, and signed before the
    bundle that seals it — the script's own `codesign --verify --deep --strict`
    is what says the seals hold, and the log says it ran.
    """
    done = make_app(checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99", "--zip")
    assert done.returncode == 0, done.stdout + done.stderr
    with zipfile.ZipFile(checkout / "lab-builds" / "uDeck-9.9.9.zip") as archive:
        info = archive.getinfo("uDeck.app/Contents/Helpers/udeck-plugin")
        mode = info.external_attr >> 16
        assert mode & 0o111, oct(mode)
        assert "uDeck.app/Contents/MacOS/udeck-plugin" not in archive.namelist()
    script = (checkout / "Scripts" / "make-app.sh").read_text()
    signed = script.index('codesign "${SIGN_FLAGS[@]}" "$APP/Contents/Helpers/udeck-plugin"')
    assert signed < script.index('codesign "${SIGN_FLAGS[@]}" "$APP"\n'), "the command is signed before the bundle"
    assert 'codesign --verify --deep --strict --verbose=2 "$APP"' in script
    assert "satisfies its Designated Requirement" in done.stderr or "valid on disk" in done.stderr, done.stderr


def test_the_helper_travels_inside_the_bundle_with_its_launch_agent(checkout):
    """The chat's helper: Contents/Helpers/udeck-agentd, signed under the label its launch agent names, and the
    launch agent itself — started on demand through its Mach service, never kept alive or run at load."""
    done = make_app(checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99", "--zip")
    assert done.returncode == 0, done.stdout + done.stderr
    label = "place.unicorns.udeck.agentd"
    with zipfile.ZipFile(checkout / "lab-builds" / "uDeck-9.9.9.zip") as archive:
        info = archive.getinfo("uDeck.app/Contents/Helpers/udeck-agentd")
        assert (info.external_attr >> 16) & 0o111
        agent = plistlib.loads(archive.read(f"uDeck.app/Contents/Library/LaunchAgents/{label}.plist"))
    assert agent["Label"] == label
    assert agent["BundleProgram"] == "Contents/Helpers/udeck-agentd"
    assert agent["MachServices"] == {label: True}
    assert agent["AssociatedBundleIdentifiers"] == ["place.unicorns.udeck"]
    assert "KeepAlive" not in agent and "RunAtLoad" not in agent
    assert agent["ExitTimeOut"] >= 30
    script = (checkout / "Scripts" / "make-app.sh").read_text()
    signed = script.index('codesign "${AGENTD_FLAGS[@]}" "$APP/Contents/Helpers/udeck-agentd"')
    assert signed < script.index('codesign "${SIGN_FLAGS[@]}" "$APP"\n'), "the helper is signed before the bundle"
    assert '--identifier "$AGENT_LABEL"' in script


def test_only_a_developer_id_signs_for_distribution():
    """A timestamp and the full hardened runtime for a Developer ID; anything else — ad-hoc, the lab's own identity — has no team and signs as ad-hoc does."""
    script = (Path(__file__).resolve().parents[2] / "Scripts" / "make-app.sh").read_text()
    assert '"Developer ID Application:"*) DISTRIBUTION=1 ;;' in script
    assert '*) DISTRIBUTION=0 ;;' in script
    assert 'if [ "$DISTRIBUTION" = 0 ]; then\n    SIGN_FLAGS+=(--entitlements Scripts/adhoc.entitlements)' in script
    assert '[ "$DISTRIBUTION" = 0 ] || AGENTD_FLAGS+=(--timestamp)' in script
    assert '[ "$IDENTITY" = "-" ] ||' not in script, "a self-signed identity would ask Apple for a timestamp"


def test_no_provisioning_profile_ever_reaches_the_bundle(checkout, tmp_path):
    """No device slot of the Apple account may go to uDeck: a profile is what ties a build to registered devices.

    A build as made carries none, and one that would — here a profile riding in with the prebuilt Sparkle — is
    refused before it is signed, leaving no bundle behind."""
    done = make_app(checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99", "--zip")
    assert done.returncode == 0, done.stdout + done.stderr
    with zipfile.ZipFile(checkout / "lab-builds" / "uDeck-9.9.9.zip") as archive:
        assert not [name for name in archive.namelist() if name.endswith(".provisionprofile")]

    (checkout / "stubs" / "swift").write_text("#!/bin/sh\necho 'swift was run' >&2\nexit 1\n")
    prebuilt = tmp_path / "prebuilt-with-a-profile"
    prebuilt.mkdir()
    for name in ("uDeck", "udeck-plugin", "udeck-agentd"):
        shutil.copy("/bin/echo", prebuilt / name)
    resources = prebuilt / "uDeck_UDeckKit.bundle"
    resources.mkdir()
    (resources / "embedded.provisionprofile").write_bytes(b"not really a profile")
    done = make_app(
        checkout, "--out", "lab-builds-2", "--version", "9.9.9", "--build", "99", "--zip", "--prebuilt", str(prebuilt),
    )  # fmt: skip
    assert done.returncode != 0
    assert "must not use any device slot" in done.stderr, done.stderr
    assert not (checkout / "lab-builds-2" / "uDeck-9.9.9.zip").exists()


def test_a_build_without_the_command_is_refused_and_leaves_no_bundle(checkout):
    (checkout / ".build" / "release" / "udeck-plugin").unlink()
    done = make_app(checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99", "--zip")
    assert done.returncode != 0
    assert not (checkout / "lab-builds" / "uDeck.app").exists()
    assert not (checkout / "lab-builds" / "uDeck-9.9.9.zip").exists()


def test_a_lab_build_looks_for_updates_by_itself_exactly_as_the_release_does(checkout):
    """`updates.it-looks-by-itself` judges what uDeck *ships* on a lab build.

    That is only true while the build pointed at a test feed carries the release's
    own answer to "may Sparkle look by itself, and how often" — so a script that
    changed automatic checks for the lab, to make a check quicker or quieter, would
    turn that check into one about the lab's build and leave the release unchecked.
    """
    done = make_app(
        checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99",
        "--zip", "--test-feed", FEED, "--test-key", KEY,
    )  # fmt: skip
    assert done.returncode == 0, done.stdout + done.stderr
    plist = plist_in(checkout / "lab-builds" / "uDeck-9.9.9.zip")
    original = plistlib.loads((checkout / "Sources/uDeck/Support/Info.plist").read_bytes())
    for key in ("SUEnableAutomaticChecks", "SUScheduledCheckInterval", "SUAutomaticallyUpdate"):
        assert plist.get(key) == original.get(key), key


def test_a_build_with_no_options_still_goes_to_dist_and_keeps_the_plists_versions(checkout):
    done = make_app(checkout)
    assert done.returncode == 0, done.stdout + done.stderr
    app = checkout / "dist" / "uDeck.app"
    assert app.is_dir()
    plist = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
    original = plistlib.loads((checkout / "Sources/uDeck/Support/Info.plist").read_bytes())
    assert plist["CFBundleShortVersionString"] == original["CFBundleShortVersionString"]
    assert plist["CFBundleVersion"] == original["CFBundleVersion"]
    assert plist["SUFeedURL"] == original["SUFeedURL"]


def test_a_debug_build_is_its_own_application_wherever_it_is_built(checkout):
    shutil.copytree(checkout / ".build" / "release", checkout / ".build" / "debug")
    done = make_app(checkout, "--debug", "--out", "elsewhere")
    assert done.returncode == 0, done.stdout + done.stderr
    plist = plistlib.loads((checkout / "elsewhere" / "uDeck-debug.app" / "Contents" / "Info.plist").read_bytes())
    assert plist["CFBundleIdentifier"] == "place.unicorns.udeck.debug"
    assert "SUFeedURL" not in plist


def test_a_build_that_dies_after_assembly_leaves_no_bundle_behind(checkout):
    """The bundle carries the release's identifier: it must not outlive a failed build."""
    (checkout / "stubs" / "codesign").write_text("#!/bin/sh\necho 'codesign: the disk is full' >&2\nexit 1\n")
    (checkout / "stubs" / "codesign").chmod(0o755)
    done = make_app(
        checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99",
        "--zip", "--test-feed", FEED, "--test-key", KEY,
    )  # fmt: skip
    assert done.returncode != 0
    assert not (checkout / "lab-builds" / "uDeck.app").exists(), sorted(p.name for p in (checkout / "lab-builds").iterdir())


def start_a_build_that_waits(checkout, seconds=60):
    """A build stopped at ditto, with the bundle already assembled."""
    (checkout / "stubs" / "ditto").write_text(f"#!/bin/sh\nsleep {seconds}\n")
    (checkout / "stubs" / "ditto").chmod(0o755)
    process = subprocess.Popen(
        [str(checkout / "Scripts" / "make-app.sh"), "--out", "lab-builds", "--version", "9.9.9",
         "--build", "99", "--zip", "--test-feed", FEED, "--test-key", KEY],
        cwd=str(checkout), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        env={**os.environ, "PATH": f"{checkout / 'stubs'}:{os.environ['PATH']}"},
        start_new_session=True,
    )  # fmt: skip
    deadline = time.monotonic() + 30
    while not (checkout / "lab-builds" / "uDeck.app").exists() and time.monotonic() < deadline:
        time.sleep(0.05)
    assert (checkout / "lab-builds" / "uDeck.app").exists(), "the bundle was never assembled"
    return process


def stop(process, seconds=STOPPING_SECONDS):
    """Wait for a signalled build to go, and say what held it if it does not.

    The wait used to be thirty seconds and that is what failed in CI once
    (2026-09-23, run 35926979701, green on a re-run): the signal lands wherever
    the script happens to be, which is the point of the test, and on a loaded
    runner one of those places took longer to leave than the wait allowed. A
    longer wait is not a weaker assertion — the build still has to stop — but an
    expiry now says which processes were still there, because "timed out after 30
    seconds" on its own said nothing about what to fix.
    """
    try:
        process.wait(timeout=seconds)
    except subprocess.TimeoutExpired:
        group = subprocess.run(
            ["ps", "-o", "pid=,stat=,etime=,command=", "-g", str(os.getpgid(process.pid))],
            capture_output=True, text=True,
        )  # fmt: skip
        process.kill()
        process.wait(timeout=seconds)
        raise AssertionError(
            f"the build did not stop within {seconds}s of SIGTERM; its process group held:\n"
            f"{group.stdout.strip() or 'nothing ps could see'}"
        ) from None


def test_a_build_stopped_by_a_signal_leaves_no_bundle_behind(checkout):
    """How the lab ends a build that overran: SIGTERM to the whole process group.

    Ten times over, because the hole this closes was a race — with only an EXIT
    trap the bundle survived twice in twenty tries, bash having died from the
    signal without running it.
    """
    for _ in range(10):
        process = start_a_build_that_waits(checkout)
        os.killpg(os.getpgid(process.pid), signal.SIGTERM)
        stop(process)
        assert not (checkout / "lab-builds" / "uDeck.app").exists()


def test_the_bundle_is_armed_for_removal_against_signals_as_well_as_failures(checkout):
    """The invariant behind the test above, where a race could otherwise hide it."""
    script = (checkout / "Scripts" / "make-app.sh").read_text()
    assert """trap 'rm -rf "$APP"' EXIT""" in script
    assert """trap 'rm -rf "$APP"; exit 130' INT""" in script
    assert """trap 'rm -rf "$APP"; exit 143' TERM""" in script


def test_a_build_killed_while_it_waits_takes_its_bundle_once_the_step_it_ran_returns(checkout):
    """`kill` on the script alone: bash acts on the signal when the running step ends."""
    process = start_a_build_that_waits(checkout, seconds=2)
    process.terminate()  # the shell alone, not its process group
    assert process.wait(timeout=30) == 143
    assert not (checkout / "lab-builds" / "uDeck.app").exists()


def test_a_zip_without_an_out_directory_is_refused_so_dist_is_never_emptied(checkout):
    done = make_app(checkout, "--zip")
    assert done.returncode == 2 and "--zip needs --out" in done.stderr
    assert not (checkout / "dist").exists()




def test_the_options_that_would_leave_a_lab_build_lying_about_are_refused(checkout):
    """Refusals, checked against a toy checkout — never the repository's own dist/."""
    for args in (["--zip", "--install"], ["--zip", "--dmg"], ["--out", ""], ["--what"]):
        done = make_app(checkout, *args)
        assert done.returncode == 2, (args, done.stdout, done.stderr)
    assert "cannot be combined" in make_app(checkout, "--zip", "--install").stderr
    assert "needs a directory" in make_app(checkout, "--out", "").stderr
    assert not (checkout / "dist").exists()


# The other files allowed to reach the checkout, and what they may do there:
# read uDeck's own gesture defaults, so the lab's push can be checked against
# the numbers it has to clear (test_panel.py), and read the settings view, so the
# identifier the update checks click is the one uDeck gives the switch
# (test_check_updates.py), and read the sentences the plugin checks and the smoke
# wait for, in the localisations, the Swift tests and the specification
# (test_check_plugins.py, test_check_smoke.py). Reading a source file cannot build
# anything.
MAY_READ_THE_CHECKOUT = {"test_panel.py", "test_check_updates.py", "test_check_plugins.py", "test_check_smoke.py"}


# The files that run a script of the repository's, each only against a toy
# checkout in a temporary directory it copied the script into: this one, and
# test_make_cli.py for Scripts/make-cli.sh.
RUN_A_SCRIPT_IN_A_TOY_CHECKOUT = {"test_make_app.py", "test_make_cli.py"}


def test_this_is_the_only_file_that_runs_anything_in_the_repository():
    """Running the real script from a test can build in the checkout and empty dist/.

    It happened: a mutation that disabled one of the script's refusals let a test
    in tests/test_builds.py build for real and take dist/uDeck.app with it
    (2026-09-17). Here the script only ever runs against a toy checkout in a
    temporary directory — and so does Scripts/make-cli.sh in test_make_cli.py,
    the one other file allowed to run a script of the repository's.

    So: no other test file may reach the repository — `parents[2]` from tests/ is
    its root — except the few that only *read* a file there, and those may not
    start a process at all. That is the line the incident drew; a test that both
    knows where the checkout is and can run something in it is the thing to keep
    from existing.
    """
    for path in sorted(Path(__file__).parent.glob("test_*.py")):
        if path.name in RUN_A_SCRIPT_IN_A_TOY_CHECKOUT:
            continue
        text = path.read_text()
        if "parents[2]" not in text:
            continue
        assert path.name in MAY_READ_THE_CHECKOUT, f"{path.name} reaches the checkout"
        for running in ("subprocess", "Popen", "os.system", "pytester"):
            assert running not in text, f"{path.name} reaches the checkout and can run {running}"


def test_prebuilt_binaries_are_assembled_without_compiling_anything(checkout, tmp_path):
    """`--prebuilt DIR`: GitHub's builds job compiles once, the jobs that run checks only assemble."""
    (checkout / "stubs" / "swift").write_text("#!/bin/sh\necho 'swift was run' >&2\nexit 1\n")
    shutil.rmtree(checkout / ".build")
    prebuilt = tmp_path / "prebuilt"
    prebuilt.mkdir()
    shutil.copy("/bin/echo", prebuilt / "uDeck")
    shutil.copy("/bin/echo", prebuilt / "udeck-plugin")
    shutil.copy("/bin/echo", prebuilt / "udeck-agentd")
    done = make_app(
        checkout, "--out", "lab-builds", "--version", "9.9.9", "--build", "99", "--zip", "--prebuilt", str(prebuilt),
    )  # fmt: skip
    assert done.returncode == 0, done.stdout + done.stderr
    assert "swift was run" not in done.stderr and "Taking the binaries compiled in" in done.stdout
    with zipfile.ZipFile(checkout / "lab-builds" / "uDeck-9.9.9.zip") as archive:
        # Re-signed in the bundle, so not byte for byte: but these, and nothing compiled.
        assert {"uDeck.app/Contents/MacOS/uDeck", "uDeck.app/Contents/Helpers/udeck-plugin"} <= set(archive.namelist())
    assert plist_in(checkout / "lab-builds" / "uDeck-9.9.9.zip")["CFBundleVersion"] == "99"


def test_prebuilt_binaries_that_are_not_there_or_are_debug_are_refused(checkout, tmp_path):
    empty = tmp_path / "empty"
    empty.mkdir()
    done = make_app(checkout, "--out", "lab-builds", "--zip", "--prebuilt", str(empty))
    assert done.returncode == 2 and "has no uDeck" in done.stderr
    done = make_app(checkout, "--debug", "--prebuilt", str(empty))
    assert done.returncode == 2 and "takes release binaries" in done.stderr
