"""Does the chat's helper keep agents alive, and keep everyone else out?

The chat's agents run under `udeck-agentd`, a launchd login agent of the uDeck
bundle reached over XPC (spec 66-llm-chat, §4.1 and §10.1–§10.5), so that a
turn goes on while uDeck quits, crashes or updates. There is no chat to drive
yet, so uDeck is asked to look at the helper itself: with `AgentHelperSelfTest`
written into its defaults — a key only the lab writes — each launch registers
the helper, connects, and appends one JSON line to
`~/.udeck/agents/selftest.jsonl` (`Sources/uDeck/SystemAgentHelper.swift`).

What decides the checks is that file and the guest's own process table, never
uDeck's window. Each check leaves the machine as it found it: uDeck is launched
once more with `AgentHelperUnregister`, which takes the helper's registration
away again, and the helper with it.
"""

import json
import os
import shlex

from udeck_e2e import app, updates
from udeck_e2e.errors import LabError, expect

VERSION = ("0.4.1", "6")
NEWER = ("0.4.2", "7")
REPORT = "~/.udeck/agents/selftest.jsonl"
HELPER = f"{app.GUEST_APPLICATIONS}/{app.APP}/Contents/Helpers/udeck-agentd"
LABEL = f"{app.BUNDLE_ID}.agentd"
# Registering, launchd starting the helper on the first message, and the probe:
# a few seconds measured locally; a cold guest is given far more.
REPORT_SECONDS = 90
# A code-signing identity of the lab job's own run (`.github/workflows/lab.yml`,
# «A signing identity of this run's own»): a self-signed certificate in a
# keychain of that job, made on the runner and nowhere else.
SIGN_IDENTITY = "UDECK_E2E_SIGN_IDENTITY"


def check_survives_udeck_being_killed(machine, check_dir, lab):
    """An agent the helper started outlives uDeck killed outright, and the next uDeck finds it, same pid."""
    _prepare(machine, check_dir, lab)
    try:
        app.launch(machine, "starting uDeck with the helper's self-test on")
        first = _wait_for_reports(machine, 1)[-1]
        lab.note(f"   first launch: {_summary(first)}")
        expect("error" not in first, f"the self-test failed: {first.get('error')}")
        expect(first.get("statusAfter") == "enabled",
               f"the helper is not enabled after registering: {first.get('statusAfter')}")
        expect(first.get("sleeperSurvived") is False,
               "a fresh machine already had the self-test's agent running")
        _expect_helper_under_launchd(machine, first)

        # Not a quit: a crash, as far as anyone can tell.
        machine.ssh.run("pkill -9 -x uDeck; exit 0", "killing uDeck", check=False)
        _wait_until_gone(machine)
        sleeper = str(first["sleeperPid"])
        alive = machine.ssh.ask(f"kill -0 {sleeper} && echo alive", "asking whether the agent outlived uDeck")
        expect("alive" in alive.stdout, f"the agent (pid {sleeper}) died with uDeck")
        machine.screenshot(check_dir, "uDeck killed, agent alive")

        app.launch(machine, "starting uDeck again")
        second = _wait_for_reports(machine, 2)[-1]
        lab.note(f"   second launch: {_summary(second)}")
        expect("error" not in second, f"the self-test failed the second time: {second.get('error')}")
        expect(second.get("sleeperSurvived") is True, "the next uDeck did not find the agent running")
        expect(second.get("sleeperPid") == first.get("sleeperPid"),
               f"the agent the next uDeck found is pid {second.get('sleeperPid')}, not {first.get('sleeperPid')}")
        expect(second.get("helperInstance") == first.get("helperInstance"),
               "the helper was restarted between the two launches: its agents could not have survived in it")
        # Full Disk Access is not granted in a lab guest: the probe is expected to
        # be refused, and what matters is that it ran and its refusal reached uDeck.
        lab.note(f"   ~/Documents from an agent: exit {second.get('documentsExit')}, "
                 f"{second.get('documentsError') or 'no error'}")
        expect(isinstance(second.get("documentsExit"), int) and second.get("documentsExit") >= 0,
               f"the ~/Documents probe did not run to an exit: {second.get('documentsExit')}")
    finally:
        _unregister(machine, lab)


def check_turns_away_everyone_else(machine, check_dir, lab):
    """A program that is not uDeck, run by the same user in the same session, is turned away by the helper."""
    _prepare(machine, check_dir, lab)
    try:
        app.launch(machine, "starting uDeck with the helper's self-test on")
        first = _wait_for_reports(machine, 1)[-1]
        expect("error" not in first, f"the self-test failed: {first.get('error')}")
        # The helper's own binary as a client: same user, same login session,
        # signed — and not uDeck. Run in the login session's bootstrap, where
        # the helper's Mach service lives, not in the SSH session's.
        user = machine.ssh.run("id -u; id -un", "reading the guest's user").stdout.split()
        said = machine.ssh.run(
            f"sudo -n /bin/launchctl asuser {user[0]} sudo -n -u {shlex.quote(user[1])} "
            f"{shlex.quote(HELPER)} hello",
            "connecting to the helper as a program that is not uDeck",
            seconds=40,
            check=False,
        )
        answer = (said.stdout + said.stderr).strip()
        lab.note(f"   the helper's answer to a stranger: {answer}")
        expect("refused" in answer and "admitted" not in answer,
               f"a program that is not uDeck was not turned away: {answer}")
        # "Closed" alone would also be what a lookup that found no service
        # says. The helper's own log tells them apart: it took the connection
        # from that pid, and then let it go.
        pid = next((line.split()[-1] for line in answer.splitlines() if line.startswith("client pid ")), "")
        if not pid:
            raise LabError("connecting as a stranger", f"udeck-agentd hello did not say its pid: {answer}")
        log = machine.ssh.ask(
            "/usr/bin/log show --style compact --last 5m "
            f"--predicate 'subsystem == \"place.unicorns.udeck.agentd\"' 2>&1 | tail -200",
            "reading the helper's log",
            seconds=90,
        ).stdout
        (check_dir / "helper-log.txt").write_text(log)
        expect(f"connected: pid {pid}" in log,
               f"the helper's log shows no connection from the stranger (pid {pid}): the refusal was not the helper's")
        expect(f"disconnected: pid {pid}" in log,
               f"the helper took the stranger's connection (pid {pid}) and did not drop it")
        # And nothing on disk to connect to instead: no socket in ~/.udeck.
        sockets = machine.ssh.ask("find ~/.udeck -type s 2>/dev/null", "looking for sockets in ~/.udeck")
        expect(not sockets.stdout.strip(), f"sockets in ~/.udeck: {sockets.stdout.strip()}")
    finally:
        _unregister(machine, lab)


def check_keeps_the_helper_through_an_update(machine, check_dir, lab):
    """An update leaves the helper running, and every agent under it: the next uDeck reaches the same helper.

    An update replaces the bundle, the helper's file with it. Until 0.9.38 the
    helper ran from that file, and a program whose file was replaced no longer
    passes a check of its signature: the updated uDeck cut every connection to
    it and started it again — on the operator's Mac (11-29) six cuts in three
    seconds, then every session under it gone, monitors and shells with them.
    Since 0.9.38 launchd's job runs a copy of the helper kept per build outside
    the bundle (`HelperCopy`). 0.4.1 starts the helper and an agent in it; 0.4.2
    is put in its place, as Sparkle puts an update; the uDeck that starts then
    has to reach the helper left running — same instance — and find the agent
    alive, same pid.

    Both builds are signed with the run's own identity (`SIGN_IDENTITY`), not
    ad-hoc: an ad-hoc helper lets in only the uDeck it started with, by that
    build's code hash, so it turns any next build away whatever it runs from
    (run 46202857158). A certificate gives both builds one requirement —
    identifier and certificate — as a Developer ID gives them identifier and
    team.

    **Red for**: a helper started again by an update, and an agent lost with it.
    """
    builder = _prepare(machine, check_dir, lab, identity=_run_identity())
    try:
        app.launch(machine, f"starting {VERSION[0]} with the helper's self-test on")
        first = _wait_for_reports(machine, 1)[-1]
        lab.note(f"   {VERSION[0]}: {_summary(first)}, helper {first.get('helperVersion')}")
        expect("error" not in first, f"the self-test failed before the update: {first.get('error')}")
        _expect_helper_under_launchd(machine, first)
        newer = builder.build(*NEWER)
        app.quit_app(machine, f"ending {VERSION[0]}, its helper left running")
        helper = str(first.get("helperPid", ""))
        alive = machine.ssh.ask(f"kill -0 {shlex.quote(helper)} && echo alive", "asking whether the helper outlived uDeck")
        if "alive" not in alive.stdout:
            raise LabError("leaving the helper running", f"the helper (pid {helper}) ended with uDeck: the update "
                                                         "would find none to keep")
        app.install(machine, newer.zip, lab.note)
        app.launch(machine, f"starting {NEWER[0]} over the helper {VERSION[0]} left")
        second = _wait_for_reports(machine, 2)[-1]
        lab.note(f"   {NEWER[0]}: {_summary(second)}, helper {second.get('helperVersion')} pid {second.get('helperPid')}")
        expect("error" not in second, f"after the update uDeck could not reach a helper: {second.get('error')}")
        expect(second.get("helperInstance") == first.get("helperInstance"),
               f"the update started the helper again (pid {first.get('helperPid')} → {second.get('helperPid')}): "
               "every agent under it went with it")
        expect(second.get("sleeperSurvived") is True and second.get("sleeperPid") == first.get("sleeperPid"),
               f"the agent did not outlive the update: pid {first.get('sleeperPid')} before, "
               f"{second.get('sleeperPid')} after, survived {second.get('sleeperSurvived')}")
        _expect_helper_under_launchd(machine, second)
    finally:
        _unregister(machine, lab)


def _run_identity():
    """The run's own code-signing identity — or the check cannot be made."""
    identity = os.environ.get(SIGN_IDENTITY, "").strip()
    if not identity:
        raise LabError("signing two builds alike", f"this run has no signing identity of its own ({SIGN_IDENTITY}, "
                                                   "made by lab.yml on a runner); two ad-hoc builds cannot show it: an "
                                                   "ad-hoc helper lets in only the uDeck it started with")
    return identity


def _prepare(machine, check_dir, lab, identity=None):
    """A lab build installed, not running, with the self-test switched on and no old reports — and the builder."""
    feed = updates.Feed(machine, lab.note)
    builder = lab.builder(feed.url, check_dir.name, identity=identity)
    build = builder.build(*VERSION)
    app.quit_app(machine, "ending any uDeck already running")
    app.install(machine, build.zip, lab.note)
    there = app.installed_version(machine)
    if there != VERSION:
        raise LabError("preparing the machine", f"the lab installed {VERSION}, but the machine has {there}")
    app.no_installs_by_itself(machine, "leaving what uDeck finds for Install")
    machine.ssh.run(
        f"rm -f {REPORT}; defaults write {app.BUNDLE_ID} AgentHelperSelfTest -bool true; "
        f"defaults delete {app.BUNDLE_ID} AgentHelperUnregister >/dev/null 2>&1; exit 0",
        "switching the helper's self-test on",
    )
    return builder


def _reports(machine, step):
    done = machine.ssh.ask(f"cat {REPORT} 2>/dev/null", step)
    reports = []
    for line in done.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            reports.append(json.loads(line))
        except json.JSONDecodeError as error:
            raise LabError(step, f"a line of {REPORT} is not JSON ({error}): {line[:200]}") from None
    return reports


def _wait_for_reports(machine, count, seconds=REPORT_SECONDS):
    deadline = machine.clock() + seconds
    while True:
        reports = _reports(machine, "reading the helper's self-test")
        if len(reports) >= count:
            return reports
        if machine.clock() >= deadline:
            raise LabError("waiting for the helper's self-test",
                           f"{len(reports)} report(s) in {seconds}s, wanted {count}")
        machine.sleep(2)


def _wait_until_gone(machine, seconds=20):
    deadline = machine.clock() + seconds
    while app.running_pids(machine, "waiting for the killed uDeck to be gone"):
        if machine.clock() >= deadline:
            raise LabError("killing uDeck", f"uDeck was still running {seconds}s after SIGKILL")
        machine.sleep(1)


def _expect_helper_under_launchd(machine, report):
    pid = str(report.get("helperPid", ""))
    parent = machine.ssh.ask(f"ps -o ppid= -p {shlex.quote(pid)}", "asking who started the helper").stdout.strip()
    expect(parent == "1", f"the helper (pid {pid}) was not started by launchd: parent {parent or 'none'}")
    # Since 0.9.38 it runs from its copy outside the bundle, which an update does not replace (HelperCopy).
    command = machine.ssh.ask(f"ps -o command= -p {shlex.quote(pid)}", "asking what the helper runs from").stdout.strip()
    expect(f"/Library/Application Support/{app.BUNDLE_ID}/agentd/" in command,
           f"the helper (pid {pid}) runs from {command!r}, not from its copy outside the bundle")
    job = machine.ssh.ask(f"/bin/launchctl print gui/$(id -u)/{LABEL} 2>&1 | head -40", "reading the helper's job")
    expect("state = running" in job.stdout, f"launchd does not show the helper running:\n{job.stdout}")


def _unregister(machine, lab):
    """Take the helper's registration away again, through uDeck, as the lab found the machine."""
    try:
        app.quit_app(machine, "ending uDeck before unregistering the helper")
        before = len(_reports(machine, "counting the self-test's reports"))
        machine.ssh.run(
            f"defaults write {app.BUNDLE_ID} AgentHelperUnregister -bool true; "
            f"defaults delete {app.BUNDLE_ID} AgentHelperSelfTest >/dev/null 2>&1; exit 0",
            "asking uDeck to unregister the helper",
        )
        app.launch(machine, "starting uDeck to unregister the helper")
        last = _wait_for_reports(machine, before + 1)[-1]
        lab.note(f"   unregistered: {last.get('unregistered')}, now {last.get('statusAfter')}")
        app.quit_app(machine, "ending uDeck after unregistering the helper")
        machine.ssh.run(f"defaults delete {app.BUNDLE_ID} AgentHelperUnregister >/dev/null 2>&1; exit 0",
                        "switching the unregistering off")
    except LabError as error:
        lab.note(f"   could not unregister the helper: {error}")


def _summary(report):
    keys = ("statusBefore", "statusAfter", "helperPid", "sleeperPid", "sleeperSurvived", "documentsExit")
    return ", ".join(f"{key}={report.get(key)}" for key in keys)
