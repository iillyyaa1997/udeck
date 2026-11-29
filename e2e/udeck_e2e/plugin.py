"""The pytest plugin that turns a pytest session into a lab run.

pytest does the collecting, the fixtures and the running. This plugin decides
everything a person reads: which checks were asked for, whether the host is fit
to run them, what each outcome was, and what the run exits with. pytest's own
terminal output is switched off, so there is one voice in the console.
"""

from __future__ import annotations

import shutil
import threading
import subprocess
import sys
import time
import traceback
from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import IO, Any

import pytest

from udeck_e2e import ax, builds, config, golden, here, names, pairs, preflight, releases, smoke, targets
from udeck_e2e.config import Guest
from udeck_e2e.errors import CheckFailed, FailedBeforeTheMachine, LabError, NotOnThisTarget
from udeck_e2e.guest import SSH, make_key
from udeck_e2e.machine import Machine
from udeck_e2e.tart import Tart
from udeck_e2e.ledger import Ledger, RunLock, host_lock_path, mark_started, new_run_dir, prune_runs
from udeck_e2e.outcomes import EXIT_NOT_CHECKED, EXIT_PASSED, Outcome, duration, exit_code, summary

Note = Callable[[str], None]
Preflight = Callable[..., tuple[preflight.Assessment, dict[str, Any]]]


def real_preflight(guest: Guest, note: Note, jobs: int = 1) -> tuple[preflight.Assessment, dict[str, Any]]:
    assessment, facts = preflight.run(guest, note, jobs)
    about = {
        "tart": str(facts.tart) if facts.tart else None,
        "tart_version": facts.tart_version,
        "host_macos": facts.host_macos,
        "free_disk_gb": round(facts.free_disk_gb, 1),
        "memory_gb": round(facts.memory_gb, 1),
        "memory_pressure": facts.memory_pressure,
        "running_machines": [p.args for p in facts.machines],
        "framework_machines": facts.framework_machines,
        "vnc_reachable_from_network": facts.vnc_reachable_from_network,
        "vms": [vm.name for vm in facts.vms],
    }
    return assessment, about


def here_preflight(note: Note, prebuilt: Path | None, repo_root: Path, environ: dict[str, str] | None = None) -> tuple[preflight.Assessment, dict[str, Any]]:
    """What `--target here` asks before it starts: that this is a GitHub-hosted runner, and the builds' binaries are this checkout's.

    The refusal is asked again here although the command line asked it first:
    nothing but this decides whether the machine running the lab is turned into
    a guest.
    """
    import os
    import platform

    problems = []
    refused = here.refusal(os.environ if environ is None else environ)
    if refused:
        problems.append(preflight.Problem(refused, "Run the lab against a Tart guest: leave out --target here."))
    if prebuilt is not None:
        problem = builds.prebuilt_problem(prebuilt, repo_root)
        if problem:
            problems.append(preflight.Problem(problem, "Build them from this checkout, or leave out --prebuilt."))
    about = {"target": targets.HERE, "macos": platform.mac_ver()[0], "prebuilt": str(prebuilt) if prebuilt else None}
    note(f"Checking on this runner, macOS {about['macos']}: the runner is the guest.")
    return preflight.Assessment(problems, []), about


def host_slept_at() -> str:
    """When the Mac last went to sleep, from the kernel; changes if it sleeps."""
    try:
        done = subprocess.run(
            ["/usr/sbin/sysctl", "-n", "kern.sleeptime"], capture_output=True, text=True, timeout=10
        )
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return done.stdout.strip()


# How a --vm mode maps onto pytest's fixture scopes: a machine per check, per
# group (a check file) or per run.
VM_SCOPES = {"per-check": "function", "per-group": "module", "per-run": "session"}

MachineFactory = Callable[..., Machine]


@dataclass
class CheckRecord:
    name: str
    started: float
    outcome: Outcome = Outcome.PASSED
    reason: str = ""
    details: list[str] = field(default_factory=list)
    cleanup_problem: str = ""
    # The check's own body ran to an end — passed, or pronounced a verdict. An
    # interrupt after that point does not take the verdict away.
    called: bool = False
    reported: bool = False
    stopped_in_cleanup: bool = False
    slept_at: str = ""


class LabPlugin:
    def __init__(
        self,
        *,
        wanted: list[str],
        listing: bool,
        guest: Guest,
        mode: str = "checks",
        vm_mode: str = "per-check",
        jobs: int = 1,
        keep_on_failure: bool = False,
        machine_factory: MachineFactory | None = None,
        state_dir: Path = config.STATE_DIR,
        slept_at: Callable[[], str] = host_slept_at,
        repo_root: Path,
        checks_dir: Path,
        runs_root: Path,
        lock_path: Path | None = None,
        stream: IO[str] | None = None,
        run_preflight: Preflight = real_preflight,
        now: Callable[[], datetime] = lambda: datetime.now(timezone.utc),
        clock: Callable[[], float] = time.monotonic,
        from_side: str | None = None,
        to_side: str | None = None,
        web: releases.Get | None = None,
        target: str = targets.TART,
        shard: tuple[int, int] | None = None,
        prebuilt: Path | None = None,
        pull_request: str | None = None,
        build_helper: Callable[[Path, Note], Path] = ax.build,
        run_here_preflight: Callable[..., tuple[preflight.Assessment, dict[str, Any]]] | None = None,
    ) -> None:
        self.wanted = wanted
        # Where the checks run (`targets`), which part of them this run takes
        # (`--shard`, `names.shard`), and the binaries the builds are assembled
        # from when they were compiled elsewhere (`--prebuilt`, `builds`).
        self.target = target
        self.shard = shard
        self.prebuilt = prebuilt
        # The pull request a check run only when named installs from (`smoke`, `--pull-request`).
        self.pull_request = pull_request
        self.build_helper = build_helper
        self.run_here_preflight = run_here_preflight or here_preflight
        # The accessibility helper (`ax`), built once the pre-flight has passed.
        self.ax_helper: Path | None = None
        # The checks this target does not run, and why (`targets.needs_a_vm`).
        self.not_here: dict[str, str] = {}
        self.listing = listing
        self.guest = guest
        self.mode = mode
        self.vm_mode = vm_mode
        self.jobs = jobs
        self.keep_on_failure = keep_on_failure
        self.machine_factory = machine_factory
        self.state_dir = state_dir
        self.slept_at = slept_at
        self.tart: Tart | None = None
        self.ssh_key: Path | None = None
        self.signing_key: builds.SigningKey | None = None
        self.repo_root = repo_root
        self.checks_dir = checks_dir.resolve()
        self.runs_root = runs_root
        self.stream = stream or sys.stdout
        self.run_preflight = run_preflight
        self.now = now
        self.clock = clock

        self.exit_code = EXIT_NOT_CHECKED
        self.blocked = False
        self.started = clock()
        self.names: dict[str, str] = {}
        # A machine booted ahead of the check that will use it, and the thread
        # doing it. `--jobs 2` means two machines alive, not two checks running:
        # the checks stay in pytest's own serial loop, and what overlaps is one
        # guest booting while the previous one is still being used. Everything
        # here is touched from the warming thread and from the main thread, so
        # every read and write of it goes through the lock.
        self._warm: dict[str, Any] = {}
        self._warm_failure: dict[str, str] = {}
        # How long each machine took to come up in the background. Kept because
        # the saving is not the boot time: a guest booting beside a check slows
        # that check down, and only these two numbers together say whether
        # anything was gained.
        self._warm_seconds: dict[str, float] = {}
        self._warming: threading.Thread | None = None
        self._warming_label: str | None = None
        self._warm_lock = threading.Lock()
        # Which machine label follows which, in the order the checks will run.
        self.next_label: dict[str, str] = {}
        self.records: dict[str, CheckRecord] = {}
        # The update checks' pairs (`pairs`): "from → to" as given with --from and
        # --to, the rule of each check that takes one, the pair each was asked to run
        # with and whether it was given, and — once GitHub has been asked — the pair
        # resolved, or why it could not be.
        self.from_side = from_side
        self.to_side = to_side
        self.web = web or releases.get
        self.rules: dict[str, pairs.Rule] = {}
        self.asked_pairs: dict[str, tuple[pairs.Pair, bool]] = {}
        self.pairs: dict[str, pairs.Resolved] = {}
        self.pair_problems: dict[str, str] = {}
        # Checks whose "to" is a release GitHub publishes wrong — one that does not
        # hold together, or in the lab's own pair a latest not newer than the
        # release before it: their failure, found on this Mac before any machine
        # (`pairs.PairDefect`).
        self.pair_defects: dict[str, pairs.PairDefect] = {}
        # The checks this run will run, in order — kept to plan the warming again
        # once it is known which of them will never want a machine.
        self.chosen_items: list[pytest.Item] = []
        self.collection_errors: list[str] = []
        self.lab_problems: list[str] = []
        self.interrupted = False
        self.run_dir: Path | None = None
        self.ledger: Ledger | None = None
        self.lock = RunLock(lock_path or host_lock_path())

    @property
    def saw_failure(self) -> bool:
        """Whether any check has pronounced a verdict against uDeck so far."""
        return any(
            record.outcome is Outcome.FAILED and record.called for record in self.records.values()
        )

    # --- Output ------------------------------------------------------------

    def say(self, text: str = "") -> None:
        # A message can carry anything a guest printed; escape what the
        # console cannot encode rather than lose the line.
        safe = text.encode("utf-8", "backslashreplace").decode("utf-8")
        try:
            print(safe, file=self.stream, flush=True)
        except (OSError, ValueError):
            pass

    def shown(self, path: Path) -> str:
        try:
            return str(path.relative_to(self.repo_root))
        except ValueError:
            return str(path)

    def stop(self, code: int) -> None:
        self.blocked = True
        self.exit_code = code

    def record_event(self, event: str, **fields: Any) -> None:
        if self.ledger is not None:
            self.ledger.write(event, **fields)

    def note(self, text: str) -> None:
        """Something the lab did or retried, for the console and the ledger."""
        self.say(text)
        self.record_event("lab", text=text)

    # --- Machines ----------------------------------------------------------

    def new_machine(self, label: str, source: str | None = None, display: str | None = None) -> Any:
        """A machine for this run, named so the pre-flight can tell whose it is."""
        if self.run_dir is None:
            raise LabError("making a machine", "there is no run in progress")
        name = f"{config.VM_PREFIX}{self.run_dir.name}-{label}"
        source = source or self.guest.golden_vm
        if self.machine_factory is not None:
            return self.machine_factory(name=name, source=source, display=display, label=label)
        if self.target == targets.HERE:
            if self.ax_helper is None:
                raise LabError("making the machine", "the accessibility helper was not built")
            return here.HereMachine(
                name="this runner", work_dir=self.run_dir / label, note=self.note, helper=self.ax_helper
            )
        if self.tart is None or self.ssh_key is None:
            raise LabError("making a machine", "the pre-flight did not find Tart")
        return Machine(
            name=name,
            source=source,
            tart=self.tart,
            ssh=SSH(self.ssh_key, self.note),
            work_dir=self.run_dir / label,
            note=self.note,
            display=display,
            helper=self.ax_helper,
        )

    # --- Warming the next machine -------------------------------------------

    def _start_warming(self, after: str) -> None:
        """Begin booting the machine the next check will want, in the background.

        This is the whole of `--jobs 2`: two machines alive, never two checks
        running. The checks stay in pytest's own serial loop, so the console,
        the ledger and Ctrl-C keep working exactly as they did — what overlaps
        is a guest booting while the previous guest is still being used.
        """
        if self.jobs < 2:
            return
        following = self.next_label.get(after)
        if following is None:
            return
        with self._warm_lock:
            if following in self._warm or self._warming_label is not None:
                return
            machine = self.new_machine(following)
            machine.slept_at = self.slept_at()
            self._warm[following] = machine
            self._warming_label = following
            self._warming = threading.Thread(
                target=self._warm_one,
                args=(following, machine),
                name=f"warming-{following}",
                daemon=True,
            )
            self._warming.start()

    def _warm_one(self, label: str, machine: Any) -> None:
        """Clone and boot, and clean nothing up.

        `interrupts.deferred` is a no-op off the main thread, so a clone torn
        down here would lose the protection that makes Ctrl-C safe mid-delete.
        Whatever this leaves behind — a half-cloned machine, a booted one nobody
        wanted — is closed by the main thread, either when the check takes it or
        when the run ends.
        """
        started = self.clock()
        try:
            machine.create()
            machine.boot()
        except BaseException as error:  # noqa: BLE001 — reported where it is taken
            with self._warm_lock:
                self._warm_failure[label] = str(error)
        finally:
            with self._warm_lock:
                self._warm_seconds[label] = self.clock() - started
                self._warming_label = None

    def _take_the_warm_one(self, label: str) -> Any | None:
        """The machine booted ahead for this label, or nothing — never a failure.

        A machine that did not come up in the background is not this check's
        verdict: it is put back and the check boots its own, the way it would
        have without `--jobs 2`.
        """
        with self._warm_lock:
            warming = self._warming if self._warming_label == label else None
        waited = 0.0
        if warming is not None:
            before = self.clock()
            warming.join()
            waited = self.clock() - before
        with self._warm_lock:
            machine = self._warm.pop(label, None)
            failure = self._warm_failure.pop(label, None)
            took = self._warm_seconds.pop(label, None)
        if machine is None:
            return None
        if failure is not None:
            self.note(f"   the machine started ahead of this check did not come up ({failure}); making another")
            for problem in machine.close(keep=False):
                self.note(f"   ⚠️ cleaning up after it: {problem}")
            return None
        # Both numbers, because one without the other flatters the option: a
        # machine that took 50s to come up beside a running check and was still
        # waited 20s for has moved work, not removed it.
        up_in = f" in {took:.0f}s" if took is not None else ""
        still_waited = f", waited {waited:.0f}s for it" if waited >= 1 else ""
        self.note(f"   {machine.name} was started ahead (up{up_in}{still_waited})")
        return machine

    def _close_the_warm_ones(self) -> None:
        """Put back whatever was booted ahead and never used — on the main thread."""
        with self._warm_lock:
            warming = self._warming
        if warming is not None:
            warming.join()
        with self._warm_lock:
            left = sorted(self._warm.items())
            self._warm.clear()
            self._warm_failure.clear()
            self._warm_seconds.clear()
            self._warming = None
            self._warming_label = None
        for _, machine in left:
            self.note(f"   putting back {machine.name}, which was started ahead and not used")
            for problem in machine.close(keep=False):
                self.note(f"   ⚠️ cleaning up {machine.name}: {problem}")

    # --- Builds ------------------------------------------------------------

    def builder(self, feed_url: str, for_check: str, release_key: str | None = None,
                real_plugins: bool = False, identity: str | None = None) -> builds.Builder:
        """Lab builds for this run, pointed at `feed_url` and carrying its own key — or a release's.

        A directory per check, because two checks build the same versions: the
        second would otherwise write over the zips and the build log the first
        one's report is made of (Q38, Q39).

        `release_key` is a published release's public key, for a build of this
        checkout that the release is offered to (`pairs`). Whatever the key, the
        build is held to every rule a lab build is (`Builder._verify`).

        `real_plugins` keeps the plugin catalogue's shipped addresses — github.com
        itself — for the one check that asks the real GitHub (`smoke`), and the
        build is held to having them.

        `identity` signs with a code-signing identity instead of ad-hoc
        (`builds.Builder.identity`).
        """
        if self.run_dir is None:
            raise LabError("preparing a build", "there is no run in progress")
        if self.signing_key is None:
            self.signing_key = builds.make_key(self.run_dir / "signing")
        return builds.Builder(
            repo_root=self.repo_root,
            work_dir=self.run_dir / "builds" / for_check,
            feed_url=feed_url,
            key=builds.PublicKey(release_key) if release_key is not None else self.signing_key,
            note=self.note,
            prebuilt=self.prebuilt,
            identity=identity,
            **({"plugins_url": None} if real_plugins else {}),
        )

    def failed_in(self, scope: str, request: pytest.FixtureRequest) -> bool:
        """Whether any check that used this scope's machine did not pass.

        A check that stopped before its machine (`stopped_before_its_machine`)
        never used the one its group or run shares, so it keeps nothing.
        """
        if scope == "function":
            nodeids = [request.node.nodeid]
        elif scope == "module":
            prefix = f"{request.node.nodeid}::"
            nodeids = [n for n in self.records if n.startswith(prefix)]
        else:
            nodeids = list(self.records)
        return any(
            self.records[n].outcome is not Outcome.PASSED
            for n in nodeids
            if n in self.records and not self.stopped_before_its_machine(self.records[n].name)
        )

    # --- Collection --------------------------------------------------------

    def pytest_collectreport(self, report: pytest.CollectReport) -> None:
        where = report.nodeid or "checks"
        if report.failed:
            self.collection_errors.append(f"{where}:\n{report.longreprtext}")
        elif report.skipped:
            # A skip at file level would silently drop a whole group — from the
            # run and from --list — and the run could still exit 0.
            reason = report.longrepr[2] if isinstance(report.longrepr, tuple) else report.longreprtext
            self.collection_errors.append(
                f"{where}: the whole file skipped itself ({reason}). A check file must "
                "not skip; a check that cannot run raises LabError, so it is reported."
            )

    def pytest_collection_modifyitems(
        self, session: pytest.Session, config: pytest.Config, items: list[pytest.Item]
    ) -> None:
        by_name: dict[str, pytest.Item] = {}
        for item in items:
            path = Path(str(item.path)).resolve()
            if path.parent != self.checks_dir:
                self.collection_errors.append(
                    f"{path}: check files live directly in {self.shown(self.checks_dir)}/, "
                    "not in a subdirectory"
                )
                continue
            function = getattr(item, "originalname", item.name)
            try:
                name = names.check_name(path.stem, function)
            except names.CheckNameError as error:
                self.collection_errors.append(str(error))
                continue
            if getattr(item, "callspec", None) is not None:
                self.collection_errors.append(
                    f"{name}: a check is not parametrised — write one check per case, "
                    "so each has its own name on the command line"
                )
                continue
            if name in by_name:
                self.collection_errors.append(f"{name}: defined twice")
                continue
            by_name[name] = item

        # Checks that run only when named (`smoke`) are listed, and run only by their own name.
        named_only = {name for name, item in by_name.items() if smoke.is_named_only(getattr(item, "obj", None))}
        try:
            chosen = names.select(by_name, self.wanted, () if self.listing else named_only)
        except names.CheckNameError as error:
            self.collection_errors.append(str(error))
            chosen = []
        takers = {name for name, item in by_name.items()
                  if smoke.what_it_takes(getattr(item, "obj", None)) == smoke.PULL_REQUEST_OPTION}
        self._ask_for_the_pull_request(chosen, takers)
        if self.shard is not None:
            chosen = names.shard(chosen, *self.shard)
        for name in chosen:
            why = targets.not_here_because(getattr(by_name[name], "obj", None), self.target)
            if why is not None:
                self.not_here[name] = why
        self._ask_for_pairs(chosen, by_name)

        keep = [by_name[name] for name in chosen]
        dropped = [item for item in items if item not in keep]
        if dropped:
            config.hook.pytest_deselected(items=dropped)
        items[:] = keep
        self.names = {by_name[name].nodeid: name for name in chosen}
        self.chosen_items = keep
        self._plan_the_warming(keep)

    def _ask_for_the_pull_request(self, chosen: list[str], takers_of_it: set[str]) -> None:
        """`--pull-request` given to the check that takes it and to nothing else, and naming the official repository's.

        Refused before anything starts, as a pair is: a run that took the option and
        did nothing with it, or ran the smoke without a pull request to ask about,
        would be a run of something nobody asked for.
        """
        if self.listing:
            return
        takers = [name for name in chosen if name in takers_of_it]
        if self.pull_request is None:
            if takers:
                self.collection_errors.append(
                    f"{', '.join(takers)} takes {smoke.PULL_REQUEST_OPTION} <link>: the pull request of "
                    f"github.com/{config.PLUGINS_REPOSITORY} it installs from and waits to see closed"
                )
            return
        if not takers:
            self.collection_errors.append(
                f"{smoke.PULL_REQUEST_OPTION} does nothing without {smoke.REAL_PULL_REQUEST}, the only check that takes it"
            )
            return
        if smoke.pull_request(self.pull_request, config.PLUGINS_REPOSITORY) is None:
            self.collection_errors.append(
                f"{smoke.PULL_REQUEST_OPTION} {self.pull_request!r} is not a link to a pull request of "
                f"github.com/{config.PLUGINS_REPOSITORY}"
            )

    def _ask_for_pairs(self, chosen: list[str], by_name: dict[str, pytest.Item]) -> None:
        """Which pair each chosen update check runs with — and every pair that cannot be run, refused now.

        Before anything starts, and with nothing fetched: what is decided here is
        decided by the pair alone. A --from or --to that is not one end of an
        update, a chosen check that takes no pair at all, or a pair a chosen check
        cannot ask its question about is an error that says so, and the run
        checks nothing — never a run that quietly does something else.
        """
        for name in chosen:
            rule = pairs.rule_of(getattr(by_name[name], "obj", None))
            if rule is not None:
                self.rules[name] = rule
        given = self.from_side is not None or self.to_side is not None
        if given:
            try:
                for text in (self.from_side, self.to_side):
                    if text is not None:
                        pairs.side(text)
            except pairs.PairError as error:
                self.collection_errors.append(f"--from/--to: {error.reason}")
                return
            without = [name for name in chosen if name not in self.rules]
            if without:
                takers = [name for name in by_name if pairs.rule_of(getattr(by_name[name], "obj", None))]
                self.collection_errors.append(
                    f"--from and --to do nothing with {', '.join(without)}: only an update check takes a pair "
                    f"({', '.join(takers) or 'there is none'})"
                )
                return
        for name, rule in self.rules.items():
            pair, was_given = pairs.asked(rule, self.from_side, self.to_side)
            refused = rule.refusal(pair)
            if refused:
                self.collection_errors.append(f"{name} cannot run {pair}: {refused}")
                continue
            self.asked_pairs[name] = (pair, was_given)

    def _resolve_pairs(self) -> list[str]:
        """Every update check's pair, resolved: releases asked of GitHub, fetched and checked, builds numbered.

        Before the pre-flight, so that nothing touches this Mac for a run whose
        pair cannot be run. A pair given on the command line that cannot be
        resolved refuses the run, and what is returned says why. A check's own
        default that cannot be resolved — GitHub not answering, say — does not stop
        the others: that check becomes "could not check" with the reason, without
        a machine being made for it.

        A "to" GitHub publishes broken (`pairs.PairDefect`) is neither: it is that
        check's failure, given or not, and the rest of the run goes on — and so,
        in the lab's own pair, is a latest not newer than the release before it,
        which in a pair someone gave is a refusal like any other. And
        whatever else one check's pair raises is that check's, said with the
        exception's name — never every check's "never started".
        """
        refused: list[str] = []
        if not self.asked_pairs:
            return refused
        catalogue: releases.Catalogue | None = None
        for name, (pair, given) in self.asked_pairs.items():
            if catalogue is None and not (pair.from_.is_checkout and pair.to.is_checkout):
                catalogue = releases.Catalogue(releases.GitHub(get=self.web), self.repo_root, self.note, get=self.web)
            try:
                self.pairs[name] = pairs.resolve(self.rules[name], pair, given, catalogue, self.repo_root)
                continue
            except pairs.PairDefect as defect:
                self.pair_defects[name] = defect
                continue
            except pairs.PairError as error:
                reason = error.reason
            except Exception as error:  # noqa: BLE001 — one check's pair, said, and never the whole run's
                reason = f"the lab itself raised {type(error).__name__} resolving it: {_first_line(error)}"
            if given:
                refused.append(f"{name} cannot run {pair}: {reason}")
            else:
                self.pair_problems[name] = reason
        self.record_event(
            "pairs",
            pairs={
                name: (self.pairs[name].ledger() if name in self.pairs
                       else {"asked": str(pair), "given": given, "problem": self.pair_problems.get(name),
                             "defect": self.pair_defects[name].reason if name in self.pair_defects else None})
                for name, (pair, given) in self.asked_pairs.items()
            },
            refused=refused,
        )  # fmt: skip
        if self.pair_problems or self.pair_defects:
            # A check that stops before its machine must not have one booted for
            # it ahead of time either (`--jobs 2`).
            self._plan_the_warming(
                [item for item in self.chosen_items if not self.stopped_before_its_machine(self.names[item.nodeid])]
            )
        return refused

    def pair_text(self, name: str) -> str | None:
        """The pair a check ran with, as the report says it — or None for a check that takes none."""
        if name not in self.asked_pairs:
            return None
        pair, given = self.asked_pairs[name]
        how = f"{'--from/--to' if given else 'default'}: {pair}"
        if name in self.pairs:
            return f"{self.pairs[name]} ({how})"
        if name in self.pair_defects:
            return f"{pair}, not run: {self.pair_defects[name].headline} ({how})"
        return f"{pair}, not resolved ({how})"

    def _plan_the_warming(self, items: list[pytest.Item]) -> None:
        """Which machine label follows which, so one can be booted ahead of time.

        Labels repeat while a group or the whole run shares a machine, so what
        matters is the sequence of *distinct* machines. A label that comes back
        after another one has been in between is dropped rather than warmed: the
        name would be a machine that has already been deleted once, and a clone
        warmed under it could collide with the one still shutting down.
        """
        order: list[str] = []
        for item in items:
            label = self._label_for(item)
            if not order or order[-1] != label:
                order.append(label)
        seen_twice = {label for label in order if order.count(label) > 1}
        self.next_label = {
            before: after
            for before, after in zip(order, order[1:])
            if after not in seen_twice
        }

    @property
    def vm_scope_mode(self) -> str:
        """How long one machine lives: as --vm says on Tart; on `--target here` the run's whole length.

        There is one machine on a runner — the runner — and nothing between two
        checks on it that `--vm per-group` does not also leave to the checks: each
        prepares what it stands on (an install, `~/.udeck` taken away, uDeck's
        preferences forgotten), as on a guest one check hands to the next.
        """
        return "per-run" if self.target == targets.HERE else self.vm_mode

    def _label_for(self, node: Any) -> str:
        """The machine a check shares — itself, its group, or the whole run."""
        scope = VM_SCOPES[self.vm_scope_mode]
        if scope == "function":
            return self.names[node.nodeid]
        if scope == "module":
            return names.group_of(names.check_name(Path(str(node.path)).stem, "check_x"))
        return "run"

    def pytest_collection_finish(self, session: pytest.Session) -> None:
        if self.collection_errors:
            for error in self.collection_errors:
                self.say(error)
            self.stop(EXIT_NOT_CHECKED)
            return

        if self.listing:
            items = {item.nodeid: item for item in self.chosen_items}
            for nodeid, name in self.names.items():
                rule = self.rules.get(name)
                check = getattr(items.get(nodeid), "obj", None)
                takes = smoke.what_it_takes(check)
                if rule is not None:
                    self.say(f"{name}  {rule.default}")
                elif takes is not None:
                    self.say(f"{name}  only when named, with {takes} <link>")
                elif smoke.is_named_only(check):
                    self.say(f"{name}  only when named")
                else:
                    self.say(name)
            if not self.names:
                self.say("There are no checks yet.")
            self.stop(EXIT_PASSED)
            return

        if not self.names:
            self.say("There are no checks to run" + (f" in part {self.shard[0]} of {self.shard[1]}." if self.shard else "."))
            self.stop(EXIT_NOT_CHECKED)
            return

        try:
            holder = self.lock.acquire()
        except OSError as error:
            self.say(f"The lab could not take its run lock at {self.lock.path}: {error}")
            self.stop(EXIT_NOT_CHECKED)
            return
        if holder is not None:
            self.say(
                "Another lab run is in progress"
                + (f" (pid {holder})" if holder > 0 else "")
                + ". Wait for it to finish; the lab runs one at a time."
            )
            self.stop(EXIT_NOT_CHECKED)
            return

        try:
            self.run_dir = new_run_dir(self.runs_root, self.now())
        except OSError as error:
            self.say(f"The lab could not create its report directory under {self.runs_root}: {error}")
            self.stop(EXIT_NOT_CHECKED)
            return
        self.ledger = Ledger(self.run_dir / "ledger.jsonl")
        self.record_event(
            "run-start",
            argv=sys.argv[1:],
            target=self.target,
            guest=self.guest.key if self.target == targets.TART else None,
            base_image=self.guest.base_image if self.target == targets.TART else None,
            shard=list(self.shard) if self.shard else None,
            checks=list(self.names.values()),
            not_on_this_target=self.not_here,
            repo=_git_state(self.repo_root),
        )

        refused = self._resolve_pairs()
        if refused:
            self.say("The lab cannot start:")
            for reason in refused:
                self.say(f"  • {reason}")
            self.stop(EXIT_NOT_CHECKED)
            return

        def note(text: str) -> None:
            # Written before the thing it describes is done, so a run cut off
            # half-way still says what it did to the host.
            self.say(text)
            self.record_event("host", text=text)

        try:
            if self.target == targets.HERE:
                assessment, about = self.run_here_preflight(note, self.prebuilt, self.repo_root)
            else:
                assessment, about = self.run_preflight(self.guest, note, self.jobs)
        except Exception as error:  # noqa: BLE001 — reported, never swallowed
            assessment = preflight.Assessment(
                [preflight.Problem(f"The pre-flight itself failed: {error!r}.", "This is a bug in the lab.")],
                [],
            )
            about = {}
        self.record_event(
            "preflight",
            host=about,
            problems=[{"what": p.what, "todo": p.todo} for p in assessment.problems],
            notes=assessment.notes,
        )
        for line in assessment.notes:
            self.say(line)
        if self.mode == "bake" and about.get("free_disk_gb", 0) < config.MIN_FREE_DISK_GB_FOR_BAKE:
            assessment.problems.append(
                preflight.Problem(
                    f"Only {about.get('free_disk_gb', 0):.0f} GB is free; a bake wants "
                    f"{config.MIN_FREE_DISK_GB_FOR_BAKE} GB for the base image.",
                    "Free some space. The lab never lets Tart delete cached images to make room.",
                )
            )
        if not assessment.problems and self.mode != "bake" and self.target == targets.TART:
            missing = golden.problem(self.guest, about.get("vms", []), self.state_dir)
            if missing:
                assessment.problems.append(missing)
        if not assessment.problems and self.prebuilt is not None and self.target == targets.TART:
            problem = builds.prebuilt_problem(self.prebuilt, self.repo_root)
            if problem:
                assessment.problems.append(preflight.Problem(problem, "Build them from this checkout, or leave out --prebuilt."))
        if not assessment.problems and self.machine_factory is None:
            # Built on this Mac for Tart's guests, and on the runner for itself.
            try:
                self.ax_helper = self.build_helper(self.runs_root, self.note)
            except LabError as error:
                assessment.problems.append(
                    preflight.Problem(f"The accessibility helper could not be built: {error.reason}.", "This is a bug in the lab, or a toolchain the lab cannot use.")
                )
        if not assessment.problems and self.machine_factory is None and self.target == targets.TART:
            try:
                self.tart = Tart(Path(about["tart"]), self.note)
                self.ssh_key = make_key(self.run_dir / "ssh")
            except (KeyError, TypeError, LabError) as error:
                assessment.problems.append(
                    preflight.Problem(f"Preparing the run failed: {error}.", "This is a bug in the lab.")
                )
        if assessment.problems:
            self.say("The lab cannot start:")
            for problem in assessment.problems:
                self.say(f"  • {problem.render()}")
            self.stop(EXIT_NOT_CHECKED)
            return

        try:
            mark_started(self.run_dir)
            removed, failures = prune_runs(self.runs_root, config.KEEP_RUNS, self.run_dir)
        except OSError as error:
            removed, failures = [], [f"could not look at old runs: {error}"]
        for failure in failures:
            self.say(f"Note: {failure}")
        self.record_event("pruned", removed=[p.name for p in removed], failures=failures)

        count = len(self.names)
        what = {"checks": "check", "selfcheck": "self-check", "bake": "bake"}[self.mode]
        where = (
            f"this runner (macOS {about.get('macos', '?')})" if self.target == targets.HERE
            else f"macOS {self.guest.key}"
            + (f", a machine {self.vm_mode.replace('-', ' ')}" if self.mode == "checks" else "")
        )  # fmt: skip
        part = f", part {self.shard[0]} of {self.shard[1]}" if self.shard else ""
        self.say(f"Running {count} {what}{'' if count == 1 else 's'} on {where}{part} — report in {self.shown(self.run_dir)}/")
        for name, why in self.not_here.items():
            self.say(f"   {name}: not on this target — {why}")
        for name in self.asked_pairs:
            self.say(f"   {name}: {self.pair_text(name)}")

    def pytest_runtestloop(self, session: pytest.Session) -> bool | None:
        return True if self.blocked else None

    # --- Running -----------------------------------------------------------

    @pytest.fixture
    def check_dir(self, request: pytest.FixtureRequest) -> Path:
        """This check's directory in the run's report, for whatever it collects."""
        if self.run_dir is None:
            raise LabError("preparing the check's report directory", "there is no run directory")
        path = self.run_dir / self.names[request.node.nodeid]
        path.mkdir(exist_ok=True)
        return path

    @pytest.hookimpl(tryfirst=True)
    def pytest_runtest_setup(self, item: pytest.Item) -> None:
        """A check whose pair could not be resolved stops here, before any of its fixtures.

        A hook, not a fixture: pytest sets up a wider-scoped fixture before a
        narrower one, so under `--vm per-group` or `per-run` a function-scoped
        fixture would only come after the shared machine had been made and booted
        — and a boot that failed would turn a red into "could not check". Raised
        here, before pytest sets up anything for the check, it costs no machine in
        any --vm mode. Neither does a check whose "to" GitHub publishes wrong —
        broken, or in the lab's own pair not newer than the release before it —
        which has already failed: measured here, from what GitHub serves, and no
        guest would make it less true (`pairs.PairDefect`).
        """
        name = self.names.get(item.nodeid)
        if name is not None and name in self.not_here:
            raise NotOnThisTarget(self.not_here[name])
        if name is not None and name in self.pair_defects:
            raise FailedBeforeTheMachine(self.pair_defects[name].reason)
        if name is not None and name in self.pair_problems:
            pair, _ = self.asked_pairs[name]
            raise LabError(f"resolving the pair {pair}", self.pair_problems[name])

    def stopped_before_its_machine(self, name: str) -> bool:
        """Whether a check ends in `pytest_runtest_setup` above, with no machine of its own or anyone's."""
        return name in self.pair_defects or name in self.pair_problems or name in self.not_here

    @pytest.fixture
    def pair(self, request: pytest.FixtureRequest) -> pairs.Resolved:
        """The pair this check runs with, resolved: both ends down to their build numbers."""
        name = self.names[request.node.nodeid]
        if name not in self.pairs:
            raise LabError("finding the check's pair", f"{name} takes no pair (it is not marked with pairs.takes)")
        return self.pairs[name]

    @pytest.fixture
    def lab(self) -> "LabPlugin":
        """The run itself, for the bake and anything else that makes its own machines."""
        return self

    @pytest.fixture(scope=lambda fixture_name, config: VM_SCOPES[_lab(config).vm_scope_mode])
    def machine(self, request: pytest.FixtureRequest) -> Any:
        """A clone of the golden image, booted to the desktop, removed afterwards.

        One per check, per group or per run, as --vm says. The check that uses it
        does not know which: in the chained modes it must find out what state the
        machine is in, never assume it.
        """
        scope = VM_SCOPES[self.vm_scope_mode]
        label = self._label_for(request.node)
        machine = self._take_the_warm_one(label)
        if machine is None:
            machine = self.new_machine(label)
            machine.slept_at = self.slept_at()
            try:
                machine.create()
                machine.boot()
            except BaseException:
                for problem in machine.close(keep=False):
                    self.note(f"   ⚠️ cleaning up after a machine that did not start: {problem}")
                raise
        # Only once this check has its machine: starting earlier would have two
        # guests booting at once and, with the previous one not yet gone, three
        # alive — one past what macOS allows.
        self._start_warming(after=label)
        yield machine
        keep = self.keep_on_failure and self.failed_in(scope, request)
        problems = machine.close(keep=keep)
        if problems:
            raise LabError(f"cleaning up {machine.name}", "; ".join(problems))

    @pytest.hookimpl(wrapper=True)
    def pytest_runtest_teardown(self, item: pytest.Item, nextitem: pytest.Item | None) -> Any:
        # Before the fixtures are torn down, while the check's machine still runs.
        self._screenshot_at_the_end(item)
        return (yield)

    def _screenshot_at_the_end(self, item: pytest.Item) -> None:
        """The screen as the check left it, whatever the outcome.

        Evidence for the person reading the report, so a screenshot that cannot
        be taken is said, and changes no outcome.
        """
        machine = getattr(item, "funcargs", {}).get("machine")
        record = self.records.get(item.nodeid)
        if machine is None or record is None or self.run_dir is None:
            return
        if smoke.carries_a_secret(getattr(item, "obj", None)):
            self.note(f"   no screenshot at the end of {record.name}: it carries a real secret")
            return
        try:
            machine.screenshot(self.run_dir / record.name, "at the end")
        except Exception as error:  # noqa: BLE001 — said, and the check's outcome stands
            self.note(f"   no screenshot at the end of {record.name}: {error}")

    def pytest_runtest_logstart(self, nodeid: str, location: Any) -> None:
        self.records[nodeid] = CheckRecord(self.names[nodeid], self.clock(), slept_at=self.slept_at())

    @pytest.hookimpl(wrapper=True)
    def pytest_runtest_makereport(self, item: pytest.Item, call: pytest.CallInfo[None]) -> Any:
        report = yield
        record = self.records[item.nodeid]
        if call.when == "setup":
            shared = getattr(item, "funcargs", {}).get("machine")
            if shared is not None and getattr(shared, "slept_at", ""):
                # A machine that outlives one check (per group, per run) may have
                # slept through an earlier check that passed; measure from its birth.
                record.slept_at = shared.slept_at
        if call.when == "call":
            record.called = True
        excinfo = call.excinfo
        if excinfo is None:
            return report

        text = report.longreprtext
        if call.when == "teardown":
            record.cleanup_problem = _first_line(excinfo.value) or excinfo.typename
            record.details.append(f"while cleaning up:\n{text}")
            return report

        if excinfo.errisinstance(NotOnThisTarget) and call.when == "setup" and record.name in self.not_here:
            # Not run, by design, on this target: stopped before anything of it
            # started (`pytest_runtest_setup`), as its `targets.needs_a_vm` says.
            record.outcome = Outcome.NOT_ON_THIS_TARGET
            record.reason = str(excinfo.value.reason)
            return report
        if excinfo.errisinstance(NotOnThisTarget):
            # A machine refused what a check asked of it half-way through
            # (`HereMachine.reboot`): the check has already done part of what it
            # does to the machine, so this is not "did not run" — the lab could
            # not carry it out, until the check says up front what it needs.
            record.details.append(report.longreprtext)
            record.outcome = Outcome.COULD_NOT_CHECK
            record.reason = (
                f"this target refused {excinfo.value.reason} half-way through the check; "
                "a check that needs it is marked targets.needs_a_vm, and this one is not"
            )
            return report

        # Setup and call cannot both fail: a check whose setup failed is not called.
        record.details.append(text)
        found_before = call.when == "setup" and excinfo.errisinstance(FailedBeforeTheMachine)
        if (call.when == "call" and self._is_verdict(excinfo)) or found_before:
            record.outcome = Outcome.FAILED
            record.reason = _first_line(excinfo.value) or excinfo.exconly()
            # A verdict pronounced, so an interrupt afterwards does not take it away.
            record.called = record.called or found_before
        else:
            record.outcome = Outcome.COULD_NOT_CHECK
            record.reason = _lab_reason(call.when, excinfo)
        return report

    def _is_verdict(self, excinfo: pytest.ExceptionInfo[BaseException]) -> bool:
        """A failure is a verdict on uDeck only if a check itself pronounced it.

        That is `CheckFailed` from anywhere, or a plain `assert` whose innermost
        frame is in a check file. An `assert` in the lab's own code, or any other
        exception, is the lab failing to check — never uDeck failing.
        """
        if excinfo.errisinstance(CheckFailed):
            return True
        if not excinfo.errisinstance(AssertionError):
            return False
        innermost = Path(str(excinfo.traceback[-1].path)).resolve()
        return innermost.parent == self.checks_dir and innermost.name.startswith("check_")

    def pytest_runtest_logfinish(self, nodeid: str, location: Any) -> None:
        self._report(self.records[nodeid], finished=True)

    def _report(self, record: CheckRecord, finished: bool) -> None:
        record.reported = True
        if record.outcome in (Outcome.FAILED, Outcome.COULD_NOT_CHECK) and self.slept_at() != record.slept_at:
            # A sleeping Mac freezes the guest mid-step; nothing that went wrong
            # afterwards is evidence about uDeck.
            record.details.append(f"(originally: {record.outcome.words}: {record.reason})")
            record.outcome = Outcome.COULD_NOT_CHECK
            record.reason = "the Mac went to sleep during this check — run it again"
        seconds = self.clock() - record.started
        evidence = self.run_dir / record.name if self.run_dir else None
        if record.details and evidence is not None:
            try:
                evidence.mkdir(exist_ok=True)
                (evidence / "error.txt").write_text(
                    "\n\n".join(record.details), encoding="utf-8", errors="backslashreplace"
                )
            except OSError as error:
                self.lab_problems.append(f"{record.name}: could not save its evidence: {error}")

        line = f"{record.outcome.mark} {record.name}  {duration(seconds)}"
        if record.outcome is Outcome.FAILED:
            line += f" — {record.reason}"
        elif record.outcome is Outcome.COULD_NOT_CHECK:
            line += f" — could not check: {record.reason}"
        elif record.outcome is Outcome.NOT_ON_THIS_TARGET:
            line += f" — not on this target: {record.reason}"
        self.say(line)
        pair = self.pair_text(record.name)
        if pair is not None:
            self.say(f"   pair: {pair}")
        if record.outcome is not Outcome.PASSED and evidence is not None and evidence.exists():
            self.say(f"   evidence: {self.shown(evidence)}/")
        if record.cleanup_problem:
            self.lab_problems.append(f"{record.name}: {record.cleanup_problem}")
            self.say(f"   ⚠️ cleanup failed: {record.cleanup_problem}")
        if record.stopped_in_cleanup:
            self.say("   the run was stopped while this check's machine was being cleaned up")

        self.record_event(
            "check",
            name=record.name,
            outcome=record.outcome.value,
            finished=finished,
            seconds=round(seconds, 1),
            reason=record.reason,
            cleanup_problem=record.cleanup_problem,
            stopped_in_cleanup=record.stopped_in_cleanup,
            evidence=self.shown(evidence) if evidence is not None and evidence.exists() else None,
            pair=pair,
        )

    def pytest_keyboard_interrupt(self, excinfo: pytest.ExceptionInfo[BaseException]) -> None:
        self.interrupted = True

    # --- The end -----------------------------------------------------------

    @pytest.hookimpl(wrapper=True)
    def pytest_sessionfinish(self, session: pytest.Session, exitstatus: int) -> Any:
        # A wrapper, so that everything else finishes first. After Ctrl-C the
        # fixtures of the interrupted check — the clone, its VM — are torn down
        # by pytest's own sessionfinish, and the lock must still be held and the
        # ledger still open while that happens.
        teardown_error: BaseException | None = None
        try:
            return (yield)
        except BaseException as error:  # noqa: BLE001 — recorded as a lab problem below
            teardown_error = error
            return None
        finally:
            self._finish_run(teardown_error)

    def _finish_run(self, teardown_error: BaseException | None) -> None:
        try:
            # First, and whatever else went wrong: a machine booted ahead of a
            # check that never ran is a clone nobody will ever look for again.
            self._close_the_warm_ones()
            if self.run_dir is None:
                return
            if teardown_error is not None:
                problem = (
                    f"cleaning up after the run: {type(teardown_error).__name__}: "
                    f"{_first_line(teardown_error)}"
                )
                self.lab_problems.append(problem)
                self.say(f"⚠️ {problem}")
            if self.interrupted:
                self.say("Interrupted.")

            never_started: list[str] = []
            for nodeid, name in self.names.items():
                record = self.records.get(nodeid)
                if record is None:
                    never_started.append(name)
                    continue
                if record.reported:
                    continue
                # Cut off by Ctrl-C. A verdict already pronounced stands; so does a
                # pass whose cleanup was interrupted, which is a lab problem.
                if record.called and record.outcome is Outcome.PASSED:
                    # The stop waited for the cleanup to finish (see interrupts),
                    # so this is not a failed cleanup — only a run that did not end.
                    record.stopped_in_cleanup = True
                elif not record.called and record.outcome is Outcome.PASSED:
                    record.outcome = Outcome.COULD_NOT_CHECK
                    record.reason = "interrupted before it finished"
                self._report(record, finished=False)

            outcomes = [record.outcome for record in self.records.values()]
            outcomes += [Outcome.COULD_NOT_CHECK] * len(never_started)
            seconds = self.clock() - self.started
            if not self.blocked:
                line = summary(outcomes, seconds)
                if never_started:
                    line += f" ({len(never_started)} never started: {', '.join(never_started)})"
                self.say(line)
            if self.ledger is not None and self.ledger.error:
                self.lab_problems.append(self.ledger.error)
            if not self.blocked:
                self.exit_code = exit_code(outcomes, len(self.lab_problems))
                if self.interrupted and self.exit_code == EXIT_PASSED:
                    # A run somebody stopped is never green, even if every check it
                    # got to had passed.
                    self.exit_code = EXIT_NOT_CHECKED
            self.record_event(
                "run-end",
                exit_code=self.exit_code,
                seconds=round(seconds, 1),
                interrupted=self.interrupted,
                never_started=never_started,
                lab_problems=self.lab_problems,
            )
        finally:
            if self.ssh_key is not None:
                # The key opens only this run's clones, which are gone; it goes too.
                shutil.rmtree(self.ssh_key.parent, ignore_errors=True)
            if self.signing_key is not None:
                # So does the key this run's builds were signed with.
                shutil.rmtree(self.signing_key.private_key_file.parent, ignore_errors=True)
            if self.ledger is not None:
                self.ledger.close()
            self.lock.release()


def _first_line(value: BaseException) -> str:
    text = str(value).strip()
    return text.splitlines()[0] if text else ""


def _lab_reason(when: str, excinfo: pytest.ExceptionInfo[BaseException]) -> str:
    value = excinfo.value
    if isinstance(value, LabError):
        return str(value)
    if excinfo.errisinstance(pytest.skip.Exception):
        return f"skipped: {_first_line(value) or 'no reason given'}"
    where = "preparing the check" if when == "setup" else "the lab itself"
    frame = traceback.extract_tb(value.__traceback__)[-1] if value.__traceback__ else None
    at = f" at {Path(frame.filename).name}:{frame.lineno}" if frame else ""
    return f"{where} raised {excinfo.typename}{at}: {_first_line(value)}"


def _git_state(root: Path) -> dict[str, Any]:
    def git(*args: str) -> str | None:
        try:
            done = subprocess.run(
                # --no-optional-locks: a plain `git status` refreshes the index and
                # takes index.lock, which would break a commit the operator is
                # making at that moment.
                ["git", "--no-optional-locks", "-C", str(root), *args],
                capture_output=True,
                text=True,
                errors="replace",
                timeout=10,
            )
        except (OSError, subprocess.TimeoutExpired):
            return None
        return done.stdout.strip() if done.returncode == 0 else None

    status = git("status", "--porcelain")
    return {"commit": git("rev-parse", "HEAD"), "dirty": bool(status) if status is not None else None}


def _lab(config: pytest.Config) -> LabPlugin:
    for plugin in config.pluginmanager.get_plugins():
        if isinstance(plugin, LabPlugin):
            return plugin
    raise LabError("finding the lab", "the lab's plugin is not loaded")
