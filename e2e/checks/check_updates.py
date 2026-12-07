"""Does uDeck update itself — and does it look for an update by itself, as it ships?

Two checks, and the second is what makes the first worth trusting: an update
signed with the run's key installs, and one signed with another key does not.

And three more about the question that comes before any of that, which is when
uDeck asks its feed at all. **uDeck ships with automatic checks on**
(`SUEnableAutomaticChecks` is true in Sources/uDeck/Support/Info.plist, the
operator's decision in docs/plugin-repository.md, "What uDeck fetches, and
when"): once an hour it asks its feed whether there is a newer version, the
first time straight after its first launch. One check holds uDeck to that first
look, one to the next an hour later, and the third holds the switch in
Settings' updates to what it says — an operator who turned automatic checks off and
turns them back on gets a uDeck that looks by itself again. All three are
judged on the guest's own access log, which is the traffic and not a sentence
uDeck writes about itself.

And a sixth that none of those can stand in for: a *published* release updating
itself from GitHub (`check_a_published_release`) — the release key, the real
feed and its latest redirect, GitHub's asset host — driven exactly like the
first. Every check here takes a pair, "from → to" (`pairs`): which two copies of
uDeck it runs between, a build of this checkout or a published release on
either side, chosen with `--from` and `--to` and each check's own default
otherwise, refused up front when the check cannot ask its question about it.

Everything is real — a release build of this checkout or a published release,
Sparkle, an appcast served inside the machine or GitHub's own — and nothing is
asked of uDeck that a person could not do:
the settings window is opened from uDeck's own menu, the section is chosen and
the buttons are pressed with the machine's pointer, and what counts as success is
the version on disk afterwards, never what the screen says about itself.

Two rules run through the whole file, both learned from this check:

* A control that proves nothing does not pass. "Nothing installed" is the answer
  to a question nobody asked unless uDeck *tried* the update and refused it, so
  the control ends by showing it tried (Q37).
* Between a measurement and the sentence that judges it, nothing may raise. The
  screenshots and the pane's words there are evidence for a person, and evidence
  that cannot be collected must not turn a failed check into "could not check" —
  the failure the control exists to catch would be the first one lost (Q34).
"""

import re
import shlex
from dataclasses import dataclass

from udeck_e2e import app, ax, builds, config, login, pairs, panel, probes, releases, ui, updates
from udeck_e2e.errors import LabError, NotThere, expect

# The two builds of this checkout an update between checkouts is made of — every
# update check's default "from" and "to" but the one by a published release.
FIRST = pairs.CHECKOUT_FROM
SECOND = pairs.CHECKOUT_TO

# From pressing Install to the new version being on disk: Sparkle unpacks the
# archive, swaps the bundle and relaunches uDeck. The relaunch is waited for
# inside this, not on top of it.
INSTALL_SECONDS = 180

# How long the uDeck that came back after an update has to stay before it counts as
# having come back. An application that crashes on launch is running for a moment,
# and one look catches exactly that moment: the pid is new, the check is green, and
# uDeck is gone a second later. Watched throughout rather than read at the end, so
# the sentence can say when it went. Long enough to outlast a crash on launch; paid
# once a run.
RELAUNCH_SETTLE_SECONDS = 10

# How long the control waits for the button on an update it expects to be
# refused only when it is installed, and how long it then watches nothing happen.
OFFER_SECONDS = 60
REFUSAL_SECONDS = 90

# How long uDeck is given to offer an update it has to fetch the appcast of from
# GitHub, through the latest redirect, rather than from the guest's own loopback.
OFFER_FROM_GITHUB_SECONDS = 60

# What uDeck says about its updates once it has an answer of its own. The guest
# runs in English (Q43), and these are its words: `updatesUpToDate` and
# `updatesFailed` in Sources/UDeckCore/Localization/English.swift.
UP_TO_DATE = "is up to date"
DID_NOT_FINISH = "The check did not finish"

# The switch for automatic checks, by the identifier `UpdatesSection` (General;
# `AboutSection` before the redesign) gives it (Sources/UDeckKit/Views/SettingsView.swift, held against that file by
# the lab's own tests), and what it reads off: the accessibility API gives a
# checkbox's value as "0" or "1" — measured on this switch on 2026-09-26, an
# `AXCheckBox` reading "0" on a machine nobody had configured.
AUTOMATIC = "updates.automatic"
SWITCH_OFF = "0"

# How long the shipped uDeck is listened to after it starts, for the request it
# makes by itself. With automatic checks on in the guest's preferences, six
# launches asked the feed 1.3 to 2.9 s after `open -a` was issued (measured
# 2026-09-26, .build/e2e/20260926-203904Z — rotated out since and not kept, so
# these six cannot be checked again); and a build shipping them on was heard
# within 10 s of starting it (.build/e2e/20260926-210440Z, kept in
# .build/e2e/kept/). Twenty seconds is about seven times the slowest — room for
# a guest sharing the Mac with the next check's machine under --jobs 2. A uDeck
# that would look only later than that is not one this check can tell from a
# uDeck that does not look at all, and it says so as a failure: the promise is a
# look straight after launch.
LOOKS_SECONDS = 20

# How often uDeck as it ships looks by itself: once an hour (`SUScheduledCheckInterval`
# in Sources/uDeck/Support/Info.plist), the least Sparkle allows a release build
# (`-[SPUUpdaterSettings minimumUpdateCheckInterval]`). What README promises, and
# what `updates.it-looks-every-hour` holds uDeck to without reading the plist.
HOUR = 3600
# How long before that hour is up `updates.it-looks-every-hour` starts uDeck: its
# last look is written as an hour less this ago, so that the hour runs out while it
# runs. Writing it and `open -a` take a few seconds, and what is left has to be more
# than a look at launch takes (`LOOKS_SECONDS`, room for one to three seconds measured)
# and `EARLY_SECONDS`, or the two could not be told apart; short enough to wait out.
HOUR_LEFT_SECONDS = 40
# How much before its hour a look may be heard and still be the hour's. Both seconds
# are the guest's — the date the lab wrote by `date +%s`, the feed's stamp on the
# request (`updates.heard_at`) — and Sparkle's timer fires at the hour or after it,
# never before (a leeway only delays it), so an honest look is heard at the hour or
# later. Five seconds is room for the guest's clock being stepped between the two;
# a look at launch is heard at least `LOOKS_SECONDS` plus this before the hour, or
# the check could not check.
EARLY_SECONDS = 5
# Sparkle's leeway on its timer (`-[SPUUpdaterSettings leewayUpdateCheckInterval]`):
# it may fire this much after the hour.
LEEWAY_SECONDS = 15
# How long after its hour a look may still be heard: the leeway, and `LOOKS_SECONDS`
# of room for a busy guest on top.
LATE_SECONDS = LEEWAY_SECONDS + LOOKS_SECONDS
# How long past the latest honest second the feed is still listened to: a line
# written in that second, and one more read of the log.
HEARD_SLACK_SECONDS = 2

# From the click on the switch to the feed hearing uDeck. Sparkle resets its cycle
# one second after the setting changes (`resetUpdateCycleAfterDelay`, SPUUpdaterCycle.m),
# and measured, the guest's clock read 20:45:30.09 just before the click and the
# feed logged uDeck at 20:45:31 (same run). In the seven passing runs kept in
# .build/e2e/kept/ the lab heard it 1 to 4 s after the click. Fifteen seconds is
# that, several times over, with the same room for a busy guest.
SWITCHED_ON_SECONDS = 15

# How long Sparkle's own setting is waited for after the switch has brought a
# request. `SUEnableAutomaticChecks` is what Sparkle reads to decide whether to
# look by itself, and the setter writes it before it posts the notification that
# ends, a second later, in the request (`-[SPUUpdaterSettings
# setAutomaticallyChecksForUpdates:]` at the revision in Package.resolved), so it is
# there by the time the request is — this is room for the preferences daemon,
# never a wait for anything uDeck does.
KEPT_SECONDS = 5

# What `defaults` prints for a boolean Sparkle stored as true, and as false.
KEPT_ON = "1"
KEPT_OFF = "0"

# How often the feed's log is read while listening: the log's own clock counts
# in whole seconds, so reading it more often than that would learn nothing more.
LISTEN_EVERY_SECONDS = 1

# How long a settings window touched last holds a restart into an update: three
# minutes, `SettingsUse.quiet` in Sources/UDeckCore/Updates/UpdateRestart.swift,
# held to that file by the lab's own tests. The release's own, not a shorter one
# baked into a lab build: the check waits it out.
SETTINGS_QUIET_SECONDS = 180

# How long after it starts the uDeck of `updates.settings-left-open` looks by
# itself (`app.first_check_after`, written the moment before it starts): time
# for the lab to open Settings first, which takes a few seconds — up to
# `config.UI_APPEAR_SECONDS` when the status item is late — and short beside the
# quiet above, so that the update is downloaded and waiting long before the
# window stops holding it. Sparkle may look up to 15 seconds later than asked.
FIRST_LOOK_SECONDS = 60

# uDeck asks whether it may restart once a minute while an update waits
# (`restartWhenItMay` in Sources/uDeck/SparkleUpdater.swift).
RESTART_ASKED_EVERY_SECONDS = 60

# How much earlier than the quiet allows uDeck may be seen to go: the pids are
# read every two seconds, over SSH.
RESTART_SLACK_SECONDS = 5

# From uDeck's yes to the uDeck that was running gone: Sparkle's installer asks it
# to quit. Under a second on the operator's Mac on 2026-11-17 — the minute's ask
# at 07:39:28.5 in uDeck's log, the new uDeck started at 07:39:28 — and twenty
# here, for a runner's guest.
GOING_SECONDS = 20

# The General pane, which a settings window opens on when nothing says
# otherwise — by a control only it has. The Plugins pane is told by its tabs, or
# in a release from before them by its catalogue's switch, and nothing on it is
# switched or touched to see it (`ui.wait_for_plugins_pane`).
GENERAL_PANE = "general.openAtLogin"

# The application put in front of Settings, as another was on the night of
# 2026-11-17: brought forward with `open -a`, which moves no pointer and presses
# no key, so it neither touches Settings nor tells uDeck somebody is at the Mac.
IN_FRONT_OF_SETTINGS = "Finder"

# What uDeck's log says about the restart (`RestartHold.reason` in
# Sources/UDeckCore/Updates/UpdateRestart.swift, `holdNow` in
# Sources/uDeck/SparkleUpdater.swift), read in the guest at the default level,
# which macOS keeps on disk.
HELD_BY_SETTINGS = "waits: Settings is in use"
NOTHING_HOLDS = "nothing holds it"
UPDATES_LOG = 'subsystem == "place.unicorns.udeck" AND category == "updates"'

# How long the notification about an update is waited for once uDeck has something
# to say: macOS asks whether uDeck may send notifications, the lab answers Allow, and
# the banner shows. Room for a busy guest; measured values go here once there are any.
NOTICE_SECONDS = 60
# The question's button, in the guest's language.
ALLOW_TITLES = ("Allow", "Разрешить")
# How long a downloaded update is watched for a restart that must not come, in
# "Download it ahead": past the minute uDeck asks again in "install by itself"
# (`RESTART_ASKED_EVERY_SECONDS`), with room.
STAYS_SECONDS = RESTART_ASKED_EVERY_SECONDS + 30


@pairs.takes(pairs.THE_WHOLE_UPDATE)
def check_sparkle(machine, check_dir, lab, pair):
    """The whole update: uDeck finds "to", installs it, and comes back as it — by default 0.4.1 to 0.4.2, both this checkout's.

    Between any two that can be (`pairs.THE_WHOLE_UPDATE`): a build of this
    checkout to another, to a published release by name or to the latest one —
    built then with that release's public key, and pointed at its feed through
    the guest's preferences — and a release to a release. A release to a build of
    this checkout is refused: nothing the lab can sign is what a release installs.
    """
    _the_whole_update(machine, check_dir, lab, pair)


def _the_whole_update(machine, check_dir, lab, pair):
    """Install "from", ask it for an update in its own window, install what it offers, and read the disk.

    What decides it is the bundle on the guest's disk — its two version keys, the
    ones "to" carries — and a new process that stays: never what the pane says
    about itself, and never uDeck's log. When "to" comes from GitHub, GitHub is
    asked from inside the guest before anything is said against uDeck
    (`_expect_the_guest_still_reaches_github`): a guest without the network is
    "could not check", never red.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        offered = _prepare(machine, check_dir, lab, feed, pair)
        shown = _open_the_about_pane(machine, check_dir)

        one_press = _one_press(shown)
        if one_press:
            # Since 0.9.12 one press looks, downloads and restarts into what it
            # finds: there is no offer to read on the way, and the verdict is
            # what it always was — the disk and the process that came back.
            before = app.running_pids(machine)
            machine.click(*shown.middle, "pressing Check and update")
        else:
            if not _offered_already(shown):
                ui.click(machine, "updates.checkNow", "asking uDeck to look for an update")
            install = _wait_until_it_is_offered(machine, check_dir, lab, offered, feed)
            machine.screenshot(check_dir, "the update is offered")
            said = _what_the_pane_says(machine)
            expect(
                offered.version in said,
                f"uDeck offered an update but does not name {offered.version}; it says: {said}",
            )
            before = app.running_pids(machine)
            machine.click(*install.middle, "installing the update")
        deadline = machine.clock() + INSTALL_SECONDS
        version = _the_version_once_it_is(machine, offered.keys, deadline)
        after = _wait_for_the_relaunch(machine, before, deadline)
        _evidence(machine, check_dir, "after the update", lab)

        if version != offered.keys:
            # First whether GitHub still answers the guest — no answer, or GitHub
            # in trouble, is the lab's and raises — and then what the pane says,
            # which is evidence and never raises: "improperly signed" and a failed
            # download read the same on the disk. Both go into the red line.
            reached = _expect_the_guest_still_reaches_github(machine, offered, lab)
            said = _what_the_pane_says_or_why_not(machine)
            if one_press and offered.release is None:
                # No offer was waited for on the way, so the feed is asked here
                # what `_wait_until_it_is_offered` asks: a dead one is the lab's.
                _expect_the_feed_still_answers(feed, said)
            expect(
                False,
                f"the version on disk is {version}, not {offered.keys}" + (f"; {reached[1]}" if reached else "")
                + f"; the pane says: {said}",
            )
        expect(
            bool(after - before),
            f"uDeck did not come back as a new process after the update: it was "
            f"{sorted(before) or 'not running'} before and is {sorted(after) or 'not running'} now",
        )
        _expect_the_new_uDeck_stayed(machine, before, after)
        lab.note(
            f"   the guest's disk holds {offered.version} ({offered.build}) and uDeck came back as "
            f"{sorted(after - before)}, {offered.where}"
        )
        _the_installed_version_on_screen(machine, check_dir, lab)
    finally:
        feed.collect_log(check_dir)
        feed.stop()


def _expect_the_new_uDeck_stayed(machine, before, after):
    """The uDeck that came back is still there a moment later — and it is the only one.

    `_wait_for_the_relaunch` returns the moment a new pid appears, which is the right
    thing for waiting and the wrong thing for judging: an update that installed a
    uDeck which crashes on launch shows a new pid for as long as the crash takes. So
    the new one is watched for a while, and has to be there every time it is asked.

    And the old one has to be gone. Sparkle replaces the running copy; an old process
    still there beside the new is an update that did not replace what was running,
    whatever the version on disk says.
    """
    fresh = after - before
    now = after
    began = machine.clock()
    while machine.clock() - began < RELAUNCH_SETTLE_SECONDS:
        machine.sleep(1)
        now = app.running_pids(machine, "watching the uDeck that came back after the update")
        expect(
            fresh <= now,
            f"uDeck came back after the update as {sorted(fresh)} and was gone "
            f"{machine.clock() - began:.0f}s later; it is {sorted(now) or 'not running'} now",
        )
    expect(
        not (before & now),
        f"the uDeck that was running before the update is still there as {sorted(before & now)}, "
        f"beside the new {sorted(fresh)} — the update did not replace the copy that was running",
    )


@pairs.takes(pairs.INSTALLS_BY_ITSELF)
def check_installs_by_itself(machine, check_dir, lab, pair):
    """uDeck as it ships puts in place, with nothing pressed, what a check of its own finds — and comes back as it.

    "from" is left as it ships (`_prepare(by_itself=True)`): automatic checks on,
    and since 0.8.1 what they find put in place (`SUAutomaticallyUpdate`). It has
    never looked, so it asks its feed the moment it starts; the feed offers "to".
    Nothing is pressed and nothing of uDeck's is opened — the panel stays away,
    which is when uDeck restarts into an update. What decides it is what decides
    `updates.sparkle`: the bundle on the guest's disk carries "to"'s two version
    keys, and a new process comes and stays, the old one gone.

    **Red for**: a uDeck that only offers what it finds, one that downloads it and
    waits for a quit a menu-bar app hardly ever makes, and one that restarts into
    something other than what was offered.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        # Its processes the moment it started: putting the update in place takes a download, its signature, the
        # installer and a relaunch — 24 s in all on a runner (run 43637955325) — and none of it has begun by then.
        since = login.clock(machine)
        launched = []
        offered = _prepare(machine, check_dir, lab, feed, pair, by_itself=True, launched=launched)
        before = set(launched)
        deadline = machine.clock() + LOOKS_SECONDS + INSTALL_SECONDS
        version = _the_version_once_it_is(machine, offered.keys, deadline)
        after = _wait_for_the_relaunch(machine, before, deadline)
        # The uDeck that came back says so at once (0.8.6): watched straight away, while its banner is on the screen.
        said = None
        if after - before:
            said = _the_notice_sent(machine, check_dir, since, f"restart into {offered.version}",
                                    f"notice updated {offered.version}", NOTICE_SECONDS)
        _evidence(machine, check_dir, "after the update by itself", lab)
        if version != offered.keys:
            _expect_the_feed_still_answers(feed, "nothing of uDeck's was opened")
        expect(version == offered.keys, f"{LOOKS_SECONDS + INSTALL_SECONDS}s after a uDeck as it ships started, with "
                                        f"{offered.version} offered and nothing pressed, the version on disk is "
                                        f"{version}, not {offered.keys}")  # fmt: skip
        expect(bool(after - before), f"uDeck did not come back as a new process after the update by itself: it was "
                                     f"{sorted(before) or 'not running'} before and is {sorted(after) or 'not running'} now")
        _expect_the_new_uDeck_stayed(machine, before, after)
        lab.note(f"   with nothing pressed, the guest's disk holds {offered.version} ({offered.build}) and uDeck came "
                 f"back as {sorted(after - before)}")
        # The uDeck that came back answers: its settings open, and its Installed says the version it is.
        _open_the_about_pane(machine, check_dir, shot="the version it restarted into")
        texts = ui.static_texts(machine, "reading what the pane says")
        # By its identifier since the redesign; by the word before it in a release before that.
        installed = ui.reads(machine, "updates.installedVersion", "reading the installed version")
        if installed is None:
            installed = texts[texts.index("Installed") + 1] if "Installed" in texts[:-1] else None
        expect(installed == offered.version, f"the uDeck that came back says Installed {installed!r} in Settings, "
                                             f"not {offered.version}: {' | '.join(texts)}")  # fmt: skip
        lab.note(f"   the uDeck that came back, in its log: {said}")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.INSTALLS_BY_ITSELF)
def check_settings_left_open(machine, check_dir, lab, pair):
    """Settings left open holds a restart into an update only while it is in use — and opens again where it was.

    What happened on 2026-11-17: a 0.8.1 downloaded 0.8.3 at 04:01 and restarted
    into it at 07:39, a minute after a settings window left open since the day
    before was closed — it held the restart for as long as it was on the screen.
    Now it holds it only while it is in use (`SettingsUse`): touched in the last
    three minutes, or in front of somebody at the Mac.

    "from" is left as it ships, looking by itself `FIRST_LOOK_SECONDS` after it
    starts (`_prepare(first_look=…)`), so that the lab opens Settings first — on
    the Plugins pane, from uDeck's own menu, with the machine's pointer — and then
    touches nothing, and puts the Finder in front of it: the window open, behind,
    uDeck not the active application. The update is downloaded while the window is still in use,
    and uDeck has to wait for it: the uDeck that was running may not go before
    three minutes from the last click — the pointer's, which the window sees —
    and has to have gone a minute after that, when it asks again. The uDeck that
    comes back, within the install's own time after, has to carry "to"'s version
    keys, stay, and show its settings window again, on the Plugins pane — behind,
    the Finder still in front. And uDeck's own log has to say that Settings held
    the restart, and then that nothing did.

    **Red for**: a uDeck that restarts with the window just touched (no hold), one
    that never restarts with it open (0.8.1's hold), one that comes back without
    the window, with it on another pane, or with it taking the Finder's place in
    front, and one whose log does not say what held it.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        launched = []
        offered = _prepare(machine, check_dir, lab, feed, pair, by_itself=True, launched=launched,
                           first_look=FIRST_LOOK_SECONDS)
        before = set(launched)
        started = machine.clock()
        since = login.clock(machine, "reading the guest's clock, for uDeck's log after")

        ui.open_settings_and_wait(machine, "opening uDeck's settings")
        ui.wait_for(machine, "section.plugins", "waiting for the settings window")
        # Before the click, so that the window's own record of it is no earlier than this; and after, for the
        # deadline, which the click's own time must not eat into.
        touched = machine.clock()
        ui.click(machine, "section.plugins", "choosing Plugins, the last thing touched")
        clicked = machine.clock()
        ui.wait_for_plugins_pane(machine, "waiting for the Plugins pane")
        panel.bring_forward(machine, IN_FRONT_OF_SETTINGS, f"putting the {IN_FRONT_OF_SETTINGS} in front of Settings")
        machine.screenshot(check_dir, "Settings left open on Plugins, behind the Finder")
        if not _still_the_same(machine, before, "reading uDeck's pids once Settings is open"):
            raise LabError("opening Settings before uDeck looks", f"uDeck restarted {machine.clock() - started:.0f}s after "
                           f"it started, before Settings was open — its look came early, and the window held nothing")

        latest = clicked + SETTINGS_QUIET_SECONDS + RESTART_ASKED_EVERY_SECONDS + GOING_SECONDS
        fetched, left = _watch_it_go(machine, feed, offered, before, latest)
        _evidence(machine, check_dir, "after the restart with Settings left open", lab)
        if fetched is None and not updates.asked_for_the_appcast(feed.read_log("reading whether uDeck looked at all")):
            # The look is the lab's to set up (`app.first_check_after`): one that never came asks nothing of the window.
            raise LabError("watching uDeck with Settings open", f"uDeck never asked the feed for its update, "
                           f"{FIRST_LOOK_SECONDS}s after it started as the lab had it look, and by the deadline")
        verdict = _judge_the_restart(touched, fetched, left)
        expect(verdict is None, verdict or "")
        after = _wait_for_the_relaunch(machine, before, left + INSTALL_SECONDS)
        expect(bool(after - before), f"uDeck went {left - touched:.0f}s after the last click in Settings, for the update, "
                                     f"and did not come back as a new process in {INSTALL_SECONDS}s: it is "
                                     f"{sorted(after) or 'not running'} now")  # fmt: skip

        version = app.installed_version(machine)
        expect(version == offered.keys, f"uDeck restarted with Settings left open, and the version on disk is "
                                        f"{version}, not {offered.keys}")  # fmt: skip
        _expect_the_new_uDeck_stayed(machine, before, after)
        lab.note(f"   the update waited {left - touched:.0f}s after the last click in Settings "
                 f"(downloaded {fetched - touched:.0f}s after it), and uDeck came back as {sorted(after - before)}, "
                 f"{offered.version} on disk")

        step = "waiting for Settings to open again after the restart"
        # The window first, by its title among uDeck's: asked for a control in a window that is not there, the
        # accessibility helper refuses, and that refusal would read as the lab's.
        windows = _settings_window_once_it_is(machine, step, machine.clock() + config.UI_APPEAR_SECONDS)
        if ui.SETTINGS_WINDOW not in windows:
            _evidence(machine, check_dir, "no Settings after the restart", lab)
            expect(False, f"uDeck came back after restarting with Settings open on Plugins, and has no settings window "
                          f"{config.UI_APPEAR_SECONDS:.0f}s later: its windows {windows or 'none'}")
        try:
            ui.wait_for_plugins_pane(machine, step, seconds=config.UI_APPEAR_SECONDS)
        except NotThere:
            _evidence(machine, check_dir, "no Plugins pane after the restart", lab)
            expect(False, f"uDeck came back after restarting with Settings open on Plugins, and its settings window "
                          f"shows no Plugins pane in {config.UI_APPEAR_SECONDS:.0f}s")
        machine.screenshot(check_dir, "Settings open again after the restart")
        expect(GENERAL_PANE not in ui.identifiers(machine, "reading which pane is open"),
               "Settings opened again after the restart shows the General pane beside Plugins")
        in_front = probes.frontmost(machine, "asking which application is in front of Settings opened again")
        expect(in_front == IN_FRONT_OF_SETTINGS, f"Settings, left behind the {IN_FRONT_OF_SETTINGS}, opened again after "
                                                 f"the restart with {in_front} in front: it took the keyboard")  # fmt: skip
        said = _what_held_it(machine, check_dir, since)
        expect(_held_by_settings_then_nothing(said), "uDeck's log does not say that Settings held the restart and then "
                                                     f"that nothing did; it says: {' | '.join(said) or 'nothing'}")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


def _what_held_it(machine, check_dir, since):
    """What uDeck's log in the guest says about its restart into the update, since `since` — kept as evidence."""
    step = "reading what uDeck's log says held the restart"
    done = machine.ssh.run(
        f"/usr/bin/log show --start {shlex.quote(since)} --style compact --predicate {shlex.quote(UPDATES_LOG)}",
        step, seconds=180, check=False,
    )
    if done.returncode != 0:
        said = (done.stderr or done.stdout or "").strip().splitlines()
        raise LabError(step, f"the guest's log could not be read: {said[-1] if said else f'exit {done.returncode}'}")
    try:
        (check_dir / "updates-log.txt").write_text(done.stdout)
    except OSError:
        pass
    return [line.said for line in login.log_lines(done.stdout)]


def _held_by_settings_then_nothing(said):
    """Settings said as the hold, and after it, nothing holding it."""
    held = [i for i, line in enumerate(said) if HELD_BY_SETTINGS in line]
    return bool(held) and any(NOTHING_HOLDS in line for line in said[held[0] + 1:])


def _settings_window_once_it_is(machine, step, deadline):
    """uDeck's window titles once the settings window is among them, or as they are at the deadline."""
    while True:
        windows = ui.windows(machine, step)
        if ui.SETTINGS_WINDOW in windows or machine.clock() >= deadline:
            return windows
        machine.sleep(1)


def _still_the_same(machine, before, step):
    return app.running_pids(machine, step) == before


def _watch_it_go(machine, feed, offered, before, latest):
    """When the archive was fetched, and when the uDeck that was running went — watched together, until `latest`.

    The archive is what Sparkle downloads once it has found the update: from then
    on, an update is waiting, and only something of uDeck's holds it. Read off
    the guest's access log as it grows, against the lab's clock, so that both
    moments are on one clock. And the moment that matters is the old uDeck going,
    which is the restart cutting short whatever it would: the new one appears
    after the install, which takes its own time. Either is None if it did not
    come by `latest`.
    """
    fetched = left = None
    while machine.clock() < latest:
        if fetched is None and offered.archive in feed.read_log("reading whether uDeck downloaded the update"):
            fetched = machine.clock()
        now = app.running_pids(machine, "watching for uDeck to go into the update")
        if before - now:
            left = machine.clock()
            if fetched is None and offered.archive in feed.read_log("reading whether uDeck downloaded the update"):
                fetched = left
            break
        machine.sleep(2)
    return fetched, left


def _judge_the_restart(touched, fetched, restarted):
    """None when uDeck went into the update after the window's quiet, and no later than it asks again — else the sentence.

    Raises LabError when the question was not asked: an update downloaded so late
    that the window had already gone quiet holds nothing a restart could show.
    """
    if fetched is None:
        if restarted is not None:
            raise LabError("watching uDeck with Settings open", "uDeck restarted without the archive in the feed's log, "
                                                                "so nothing says when it found the update")
        return (f"uDeck never downloaded the update offered to it: {SETTINGS_QUIET_SECONDS + RESTART_ASKED_EVERY_SECONDS}s "
                f"after the last click in Settings, the archive is not in the feed's log")
    if fetched > touched + SETTINGS_QUIET_SECONDS - RESTART_SLACK_SECONDS:
        raise LabError("watching uDeck with Settings open",
                       f"uDeck downloaded the update {fetched - touched:.0f}s after the last click in Settings, when the "
                       f"window was no longer in use, so whether it held the restart cannot be seen")
    if restarted is None:
        return (f"Settings was left open and untouched, and uDeck had not gone into the update "
                f"{SETTINGS_QUIET_SECONDS + RESTART_ASKED_EVERY_SECONDS}s after the last click "
                f"(downloaded {fetched - touched:.0f}s after it): a window left open still holds the restart")
    if restarted < touched + SETTINGS_QUIET_SECONDS - RESTART_SLACK_SECONDS:
        return (f"uDeck went into the update {restarted - touched:.0f}s after the last click in Settings, with the "
                f"window open: a window touched less than {SETTINGS_QUIET_SECONDS}s before did not hold it")
    return None


@pairs.takes(pairs.INSTALLS_BY_ITSELF)
def check_tells_when_found(machine, check_dir, lab, pair):
    """In "Only tell me", what a check of its own finds is said in a notification, nothing is downloaded, and uDeck keeps looking.

    "from" starts with the mode written as the choice in Settings writes
    it (`_prepare(mode=…)`), has never looked, and finds "to" the moment it
    starts. Then three things, each on its own witness:

    * **the notice** — uDeck's log says it found the version by itself and sent
      the notice (`_the_notice_sent`); whether macOS shows it is
      `updates.notice-shows`'s, since a GitHub runner shows no banner at all;
    * **nothing downloaded** — the feed's log has no request for the archive;
    * **the next look still happens** — Check now, pressed afterwards, reaches
      the feed again. Until 0.8.6 a found version held Sparkle's session until
      Install, and Check now asked nothing: on 2026-11-17 the operator's 0.8.3
      had found 0.8.4 at 12:07 and could not find 0.8.5, out at 14:32.

    **Red for**: a uDeck that downloads in this mode, one that says nothing, and
    one whose found version still holds the session.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        since = login.clock(machine)
        offered = _prepare(machine, check_dir, lab, feed, pair, by_itself=True, mode=app.MODE_TELL)
        found = _the_notice_sent(machine, check_dir, since, f"found {offered.version} by itself",
                                 f"notice found {offered.version}", LOOKS_SECONDS + NOTICE_SECONDS)
        _evidence(machine, check_dir, "after the notice", lab)
        log = feed.read_log("reading whether uDeck downloaded anything")
        expect(offered.archive not in log, f"in Only tell me uDeck downloaded {offered.archive}: the feed's log says "
                                           f"{[line for line in log.splitlines() if offered.archive in line][:2]}")
        lab.note(f"   uDeck's log: {found}; nothing was downloaded")
        before = updates.asked_for_the_appcast(log)
        _open_the_about_pane(machine, check_dir, shot="the found version on the pane")
        ui.wait_for(machine, "updates.install", "waiting for the pane to offer the found version", seconds=OFFER_SECONDS)
        if ui.find(machine, ui.CHECK_NOW, "asking for Check now beside the found version") is None:
            # One button since 0.9.12, and on a found version it is Update,
            # which puts it in: no look to press beside it. The next look by
            # itself is `updates.looks-every-hour`'s.
            lab.note("   one button since 0.9.12: Update on the found version, and no Check now beside it to look again")
            return
        ui.click(machine, "updates.checkNow", "pressing Check now after the find")
        asked = _uDeck_asks(machine, feed, before, SWITCHED_ON_SECONDS, "listening for Check now after the find")
        if not asked:
            _expect_the_feed_still_answers(feed, _what_the_pane_says_or_why_not(machine))
        expect(bool(asked), f"after it found {offered.version} and said so, Check now asked the feed nothing in "
                            f"{SWITCHED_ON_SECONDS}s: the found version still holds Sparkle's session, so no look happens "
                            f"until Update")
        lab.note(f"   Check now after the find reached the feed again: {asked[0].strip()}")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.INSTALLS_BY_ITSELF)
def check_downloads_ahead(machine, check_dir, lab, pair):
    """In "Download it ahead", what a check of its own finds is downloaded and waits for Update, which then only restarts.

    "from" starts in that mode and finds "to" the moment it starts. The feed's log
    must show the archive downloaded; uDeck must send its notice
    (`_the_notice_sent`) and must *not* restart into it for `STAYS_SECONDS` with
    nothing holding it — the panel away, Settings never opened — where "install
    by itself" would have; and then Update, in Settings, must put it in:
    the old process gone and "to" on the disk within `INSTALL_SECONDS`.

    **Red for**: a uDeck that does not download ahead, one that restarts by
    itself in this mode, and an Update that does not put the download in.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        since = login.clock(machine)
        launched = []
        offered = _prepare(machine, check_dir, lab, feed, pair, by_itself=True, mode=app.MODE_DOWNLOAD_AHEAD,
                           launched=launched)
        before = set(launched)
        said = _the_notice_sent(machine, check_dir, since, f"notice downloaded {offered.version}",
                                f"notice downloaded {offered.version}", LOOKS_SECONDS + INSTALL_SECONDS + NOTICE_SECONDS)
        log = feed.read_log("reading whether uDeck downloaded the update")
        expect(offered.archive in log, f"in Download it ahead uDeck did not download {offered.archive}, and yet said "
                                       f"it had: {said}")
        lab.note(f"   uDeck's log: {said}; {offered.archive} downloaded")
        deadline = machine.clock() + STAYS_SECONDS
        while machine.clock() < deadline:
            now = app.running_pids(machine, "watching that uDeck does not restart by itself")
            expect(now == before, f"in Download it ahead uDeck restarted by itself: it was {sorted(before)}, and is "
                                  f"{sorted(now) or 'not running'}, with nothing pressed")
            machine.sleep(5)
        expect(app.installed_version(machine) == pair.from_.keys,
               f"in Download it ahead the disk holds {app.installed_version(machine)} with nothing pressed, not "
               f"{pair.from_.keys}")
        lab.note(f"   {STAYS_SECONDS}s later uDeck was still {sorted(before)}, on {pair.from_.keys[0]}")
        _open_the_about_pane(machine, check_dir, shot="the downloaded version on the pane")
        # The feed goes before Update is pressed: what Update puts in has to be what was downloaded ahead, not a
        # download it starts now.
        feed.collect_log(check_dir)
        feed.stop()
        ui.click(machine, "updates.restartAndInstall", "pressing Update on the downloaded version, with the feed gone")
        update_deadline = machine.clock() + INSTALL_SECONDS
        version = _the_version_once_it_is(machine, offered.keys, update_deadline)
        after = _wait_for_the_relaunch(machine, before, update_deadline)
        _evidence(machine, check_dir, "after Update", lab)
        expect(version == offered.keys, f"Update on the downloaded {offered.version}, with the feed gone, left {version} "
                                        f"on the disk {INSTALL_SECONDS}s later")
        expect(bool(after - before), f"uDeck did not come back as a new process after Update: it was "
                                     f"{sorted(before)} and is {sorted(after) or 'not running'}")
        _expect_the_new_uDeck_stayed(machine, before, after)
        lab.note(f"   Update, with the feed gone, put {offered.version} in, and uDeck came back as {sorted(after - before)}")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


def _the_notice(machine, check_dir, lab, since, found_words, notice_words, titles, seconds):
    """uDeck's log saying `found_words`, then the notice `notice_words` sent — macOS's question answered Allow on the
    way — and a banner whose text is exactly one of `titles` in NotificationCenter: one sentence for the report, or a
    failure. `titles` are the notice's title in each of uDeck's languages (`_titles`): "uDeck 0.4.2 is out" is not
    "uDeck 0.4.20 is out", nor the notice of another kind about the same version.

    Watched together until `seconds` from now, because they come in that order and quickly: the question appears the
    moment uDeck asks to send its first notification, and a banner goes again after a few seconds. Every walk of
    NotificationCenter is kept (`notification-center-<n>.txt`).
    """
    deadline = machine.clock() + seconds
    found = sent = refused = False
    allowed = banner = None
    walks = 0
    while machine.clock() < deadline:
        said = _what_held_it(machine, check_dir, since)
        found = found or any(found_words in line for line in said)
        sent = sent or any(f"{notice_words}: sent" in line for line in said)
        refused = refused or any(f"{notice_words}: macOS does not allow" in line for line in said)
        shown = ui.notification_center(machine, "reading what NotificationCenter shows")
        if shown:
            walks += 1
            try:
                (check_dir / f"notification-center-{walks}.txt").write_text(
                    "\n\n".join(f"== {title}\n" + ax.dump(elements) for title, elements in shown))
            except OSError:
                pass
        for _, elements in shown:
            texts = [w for e in elements for w in (e.title, e.value, e.description) if w]
            # uDeck's own question, and only once uDeck has something to say: a question from anything else, or one
            # before the find, is not the one this check answers.
            if allowed is None and found and any("uDeck" in w for w in texts):
                button = next((e for e in elements if e.role == "AXButton"
                               and (e.title in ALLOW_TITLES or e.description in ALLOW_TITLES)), None)
                if button is not None and button.frame is not None:
                    x, y, width, height = button.frame
                    machine.click(int(x + width / 2), int(y + height / 2), "answering macOS's question with Allow")
                    allowed = button.title or button.description
            words = [w.strip() for e in elements for w in (e.title, e.value, e.description) if w]
            if banner is None and any(w in titles for w in words):
                banner = next(w for w in words if w in titles)
        if found and sent and banner:
            break
        machine.sleep(2)
    machine.screenshot(check_dir, "NotificationCenter")
    expect(found, f"uDeck's log never said {found_words!r} in {seconds}s (kept as updates-log.txt)")
    expect(not refused, f"uDeck asked to send its notice and macOS said no{'' if allowed else ', and the lab saw no question to answer'}")
    expect(sent, f"uDeck found the version and never sent {notice_words!r} in {seconds}s; macOS's question "
                 f"{'was answered ' + repr(allowed) if allowed else 'was never seen'} (walks kept as notification-center-*.txt)")
    expect(banner is not None, f"uDeck sent {notice_words!r}, and no banner saying {' or '.join(map(repr, titles))} showed "
                               f"in NotificationCenter in {seconds}s (walks kept as notification-center-*.txt)")
    return f"uDeck said {banner!r} in a notification{' after Allow' if allowed else ''}"


def _the_notice_sent(machine, check_dir, since, found_words, notice_words, seconds):
    """uDeck's log saying `found_words`, then `notice_words` sent — the uDeck side of the notice, by either of macOS's
    notification APIs (`UpdateNotifier`): the sentence that says so, or a failure.

    Whether macOS then shows it is `updates.notice-shows`'s question: a GitHub runner shows no banner at all, not even
    osascript's (run 44160964272), so these checks hold uDeck to what it does and leave the screen to that one.
    """
    deadline = machine.clock() + seconds
    said = []
    while machine.clock() < deadline:
        said = _what_held_it(machine, check_dir, since)
        if any(found_words in line for line in said) and any(f"{notice_words}: sent" in line for line in said):
            break
        machine.sleep(2)
    expect(any(found_words in line for line in said), f"uDeck's log never said {found_words!r} in {seconds}s "
                                                       f"(kept as updates-log.txt)")
    sent = next((line for line in said if f"{notice_words}: sent" in line), None)
    tried = [line for line in said if notice_words in line]
    expect(sent is not None, f"uDeck never sent {notice_words!r} in {seconds}s; its log says {tried or 'nothing about it'}")
    return sent[sent.index(notice_words):]


def _a_banner_shows_here(machine, check_dir, lab):
    """The control for every notice check: a banner macOS's own `osascript` posts shows in NotificationCenter.

    Without it, "no banner of uDeck's" could be a runner that shows no banners at all. A run-specific text, so that
    nothing left from before can stand in for it; its walks are kept as control-*.txt.
    """
    step = "showing a notification of macOS's own, as the control"
    lab.note(f"   {app.notification_center_up(machine, step)}")
    text = f"uDeck lab control {machine.clock():.0f}"
    machine.ssh.run(f"/usr/bin/osascript -e {shlex.quote(f'display notification {chr(34)}{text}{chr(34)} with title {chr(34)}Lab{chr(34)}')}", step)
    deadline = machine.clock() + 20
    walks = 0
    allowed = False
    while machine.clock() < deadline:
        shown = ui.notification_center(machine, step)
        walks += 1
        try:
            (check_dir / f"control-{walks}.txt").write_text(
                "\n\n".join(f"== {title}\n" + ax.dump(elements) for title, elements in shown))
        except OSError:
            pass
        if any(text in w for _, elements in shown for e in elements for w in (e.title, e.value, e.description) if w):
            lab.note(f"   the control's banner showed: {text!r}{' after Allow' if allowed else ''}")
            return
        # The control may need macOS's permission itself: answered, and waited for again.
        for _, elements in shown:
            button = next((e for e in elements if e.role == "AXButton"
                           and (e.title in ALLOW_TITLES or e.description in ALLOW_TITLES)), None)
            if not allowed and button is not None and button.frame is not None:
                x, y, width, height = button.frame
                machine.click(int(x + width / 2), int(y + height / 2), "answering the control's question with Allow")
                allowed = True
                deadline = max(deadline, machine.clock() + 10)
        machine.sleep(2)
    machine.screenshot(check_dir, "the control")
    raise LabError(step, f"osascript's own banner {text!r} never showed in NotificationCenter in 20s"
                         f"{', its question answered Allow' if allowed else ', and no question was shown'}: this machine "
                         f"shows no banners, so whether uDeck's shows cannot be told here (walks kept as control-*.txt)")


def _titles(kind, version):
    """A notice's title in English and in Russian, as Sources/UDeckCore/Localization says them."""
    return {
        "found": (f"uDeck {version} is out", f"Вышла uDeck {version}"),
        "downloaded": (f"uDeck {version} is downloaded", f"uDeck {version} скачана"),
        "updated": (f"uDeck updated to {version}", f"uDeck обновилась до {version}"),
    }[kind]


# The menu's item for an update in one press (0.9.12), by its English title: like
# Settings… beside it, it carries no identifier (`ui.open_settings`).
MENU_CHECK_AND_INSTALL = "Check and Update uDeck"


@pairs.takes(pairs.FROM_THE_MENU)
def check_from_the_menu(machine, check_dir, lab, pair):
    """**Check and Update uDeck** in uDeck's menu, pressed once with no window open, puts "to" in and says so after.

    The update in one press the operator asked for (0.9.12). "from" is this
    checkout's, its settings never opened, and the item is pressed through the
    accessibility API as Settings… is. Then what decides `updates.sparkle`
    decides it here — the disk holds "to", a new process comes and stays, the
    old one gone — and the uDeck that came back says "uDeck updated"
    (`_the_notice_sent`): pressed from the menu there is no pane to watch it on.

    **Red for**: an item that does nothing, one that only looks, and a restart
    after a press that says nothing.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        since = login.clock(machine)
        offered = _prepare(machine, check_dir, lab, feed, pair)
        before = app.running_pids(machine, "reading uDeck's pids before the menu item is pressed")
        ui.press_menu_item(machine, MENU_CHECK_AND_INSTALL, "pressing Check and Update uDeck in uDeck's menu")
        deadline = machine.clock() + INSTALL_SECONDS
        version = _the_version_once_it_is(machine, offered.keys, deadline)
        after = _wait_for_the_relaunch(machine, before, deadline)
        said = None
        if after - before:
            said = _the_notice_sent(machine, check_dir, since, f"restart into {offered.version}: pressed",
                                    f"notice updated {offered.version}", NOTICE_SECONDS)
        _evidence(machine, check_dir, "after the update from the menu", lab)
        if version != offered.keys:
            _expect_the_feed_still_answers(feed, "pressed from the menu, nothing of uDeck's open")
        expect(version == offered.keys, f"{INSTALL_SECONDS}s after Check and Update uDeck was pressed in the menu, with "
                                        f"{offered.version} offered, the version on disk is {version}, not "
                                        f"{offered.keys}")  # fmt: skip
        expect(bool(after - before), f"uDeck did not come back as a new process after the update from the menu: it "
                                     f"was {sorted(before) or 'not running'} before and is "
                                     f"{sorted(after) or 'not running'} now")  # fmt: skip
        _expect_the_new_uDeck_stayed(machine, before, after)
        lab.note(f"   one press in the menu: the guest's disk holds {offered.version} ({offered.build}), uDeck came "
                 f"back as {sorted(after - before)}, and said so: {said}")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.FROM_THE_MENU)
def check_panel_out(machine, check_dir, lab, pair):
    """uDeck restarts into an update with the panel out: the one that came back has it out again, as it was left.

    The update is pressed in uDeck's menu, as `check_from_the_menu` presses it:
    one put in by itself goes ahead with the panel out only when nobody has
    touched the Mac for a quarter of an hour (`PanelUse`), and the restart is
    the same. A start as any other leaves the panel away.
    """

    def out(step):
        return any(control.identifier.startswith("panel.") for control in ui.walk(machine, step, ui.PANEL))

    feed = updates.Feed(machine, lab.note)
    try:
        offered = _prepare(machine, check_dir, lab, feed, pair)
        panel.park_in_the_middle(machine)
        panel.press_the_chord(machine, config.HOTKEY_KEY_CODE, "bringing the panel out")
        machine.sleep(3)
        if not out("the panel before the update"):
            raise LabError("bringing the panel out", "the shortcut did not bring it out")
        before = app.running_pids(machine, "reading uDeck's pids before the menu item is pressed")
        ui.press_menu_item(machine, MENU_CHECK_AND_INSTALL, "pressing Check and Update uDeck with the panel out")
        deadline = machine.clock() + INSTALL_SECONDS
        version = _the_version_once_it_is(machine, offered.keys, deadline)
        after = _wait_for_the_relaunch(machine, before, deadline)
        machine.sleep(6)
        _evidence(machine, check_dir, "after the update with the panel out", lab)
        expect(version == offered.keys and bool(after - before),
               f"the update pressed with the panel out is not in: {version} on the disk, {offered.keys} offered")
        expect(out("the panel after the update"), "the panel was out when uDeck restarted into the update, and is not after it")
        app.quit_app(machine, "ending uDeck")
        app.launch(machine)
        machine.sleep(6)
        expect(not out("the panel after a start as any other"), "the panel came out at a start nobody asked it at")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.INSTALLS_BY_ITSELF)
def check_notice_shows(machine, check_dir, lab, pair):
    """uDeck's notice about a found version shows as a banner, with macOS's question answered Allow on the way.

    The control comes first (`_a_banner_shows_here`): a banner of macOS's own `osascript`. A machine that shows none —
    a GitHub runner, run 44160964272 — cannot tell whether uDeck's shows, and this check says "could not check" there.
    Then "from" starts in "Only tell me", finds "to", and the banner must say exactly its title (`_titles`), in either
    of uDeck's languages (`_the_notice`).
    """
    feed = updates.Feed(machine, lab.note)
    try:
        _a_banner_shows_here(machine, check_dir, lab)
        since = login.clock(machine)
        offered = _prepare(machine, check_dir, lab, feed, pair, by_itself=True, mode=app.MODE_TELL)
        said = _the_notice(machine, check_dir, lab, since, f"found {offered.version} by itself",
                           f"notice found {offered.version}", _titles("found", offered.version),
                           LOOKS_SECONDS + NOTICE_SECONDS)
        lab.note(f"   {said}")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.THE_WRONG_KEY)
def check_wrong_key(machine, check_dir, lab, pair):
    """An update signed with a key "from" does not trust is refused — the control for the checks above.

    By default a build of this checkout, which carries the run's own key, offered
    one signed with another key made for this check. With a published release as
    "from" (`--from 0.5.0`), which trusts only the release key, the offer is a
    build of this checkout signed with the run's own key, and the release is
    pointed at the lab's feed through the guest's preferences.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        # The key "from" does not trust. None is the run's own, which no release trusts.
        another = builds.make_key(check_dir / "another-key") if pairs.signs_with_another_key(pair.from_) else None
        offered = _prepare(machine, check_dir, lab, feed, pair, signed_by=another)
        shown = _open_the_about_pane(machine, check_dir)

        if _one_press(shown):
            # One press since 0.9.12 looks and downloads, and the signature is
            # checked on the download: whether it got that far is the feed's
            # log, below (`_prove_it_fetched_and_refused`).
            before = app.running_pids(machine, "reading uDeck's pids before Check and update is pressed")
            machine.click(*shown.middle, "pressing Check and update, the update signed with another key")
        else:
            if not _offered_already(shown):
                ui.click(machine, "updates.checkNow", "asking uDeck to look for an update")
            # The signature is checked when the update is installed, not when it is
            # offered, so the control has to press Install — and an update it was
            # never offered is one whose signature was never reached. That is the lab
            # failing to set the question up, not uDeck answering it.
            step = "waiting for what uDeck does with an update signed by another key"
            try:
                install = ui.wait_for(machine, "updates.install", step, seconds=OFFER_SECONDS)
            except NotThere:
                raise LabError(
                    step,
                    "uDeck never offered the update, so nothing ever reached its signature. The "
                    "appcast is served unsigned and Sparkle checks the key when it downloads, so "
                    "the offer not appearing is about the feed, the window or the click — never "
                    "about the key this control is named after",
                ) from None
            # The pids before the press. uDeck refusing an update carries on running as
            # itself; a uDeck that installed one comes back as a new process, and a
            # uDeck that died leaves none.
            before = app.running_pids(machine, "reading uDeck's pids before Install is pressed")
            machine.click(*install.middle, "pressing Install on an update signed with another key")

        version = _the_version_after(machine, REFUSAL_SECONDS)
        _evidence(machine, check_dir, "after the refusal", lab)
        said = _what_the_pane_says_or_why_not(machine)
        log = feed.collect_log(check_dir)

        expect(
            version == pair.from_.keys,
            f"uDeck installed {version}, which was signed with a key it does not trust; the pane says: {said}",
        )
        _nothing_is_still_installing(machine)
        _expect_it_is_the_same_uDeck(machine, before, said)
        _prove_it_fetched_and_refused(offered, log, said)
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.ONLY_THIS_CHECKOUT)
def check_it_looks_by_itself(machine, check_dir, lab):
    """uDeck as it ships asks its feed for an update by itself, straight after it starts, with nothing pressed.

    **The oracle is the feed, not uDeck.** The guest's own server writes a line
    for every request it answers, and the lab marks its own (`updates.LAB_PROBE`),
    so a request for the appcast that is not the lab's is uDeck's — the address is
    baked into the one application on the machine and served on the guest's
    loopback. What uDeck says on its pane is a sentence about itself; this is the
    traffic. And because that address is the lab's feed and not the real one
    (`builds.Builder._verify` refuses a build whose `SUFeedURL` is anything
    else), a request heard here is one that did not go to github.com.

    **Nothing is pressed and nothing is opened.** uDeck is started, and the feed
    is listened to; the settings window stays shut, so the request cannot be the
    one "Check now" makes, or one a window caused. Sparkle looks by itself when
    automatic checks are on and the last check is more than
    `SUScheduledCheckInterval` ago — and a uDeck that has never looked has no last
    check, so it is overdue the moment it starts (`scheduleNextUpdateCheck…`
    counts from `distantPast`, SPUUpdater.m at the revision in Package.resolved).
    `LOOKS_SECONDS` is that delay, measured, with room.

    **The machine forgets what it remembered first** (`app.forget_preferences`):
    Sparkle reads whether to look, and when it last did, out of the preferences
    before it reads the plist. A neighbouring check that pressed "Check now" on a
    shared machine leaves a last-check date a minute old, and a uDeck started
    after it would rightly wait an hour; one that left the switch off would make
    this a check of that switch. Either would be about the machine, not about
    what uDeck ships.

    **Silence is uDeck's only when the feed still answers**
    (`_expect_the_feed_still_answers`): a feed that died hears nobody, and "uDeck
    did not look" would be a sentence about the lab.

    **What it is red for**: a build that ships with automatic checks off —
    `SUEnableAutomaticChecks` false in the plist, which is how uDeck shipped until
    the plugin catalogue came, and which this check was, until then, the
    opposite of (`updates.it-does-not-look-by-itself`): measured on 2026-09-28,
    red after 22 s of listening (.build/e2e/20260928-212410Z), where the plist as
    it ships was heard 2 and 9 s after launch (-205437Z, -211113Z). And a feed
    address that is not the one uDeck asks: a build left pointing at the real
    feed is quiet here.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        _a_uDeck_that_never_looked(machine, check_dir, lab, feed)
        began = machine.clock()
        app.launch(machine)
        asked = _uDeck_asks(machine, feed, [], LOOKS_SECONDS, "listening to the feed while uDeck runs as it ships")
        took = machine.clock() - began
        _evidence(machine, check_dir, "uDeck running", lab)
        if not asked:
            _expect_the_feed_still_answers(feed, "nothing of uDeck's was opened")
        expect(
            bool(asked),
            f"uDeck ran {took:.0f}s as it ships, on a machine that remembered nothing about updates, and its "
            f"feed heard nothing from it. It ships with automatic checks on, and a uDeck that has never looked "
            f"is overdue the moment it starts, so it did not look by itself: automatic checks are off in what "
            f"it ships, or it asks some other feed",
        )
        lab.note(f"   uDeck asked its feed by itself {took:.0f}s after it started, with nothing pressed: {asked[0].strip()}")
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.ONLY_THIS_CHECKOUT)
def check_it_looks_every_hour(machine, check_dir, lab):
    """uDeck as it ships asks its feed again an hour after it last did, with nothing pressed.

    README says uDeck looks once an hour while it runs. On 2026-11-17 0.8.4 was
    published at 11:06 UTC, and the operator's 0.8.3, whose last look was at 03:01
    UTC, would have looked again only at 03:01 the next day — the operator pressed
    Check now instead. uDeck looked once a day until 0.8.5.

    **The hour is the lab's, not read from the plist.** `HOUR` is what README
    says; a check that read `SUScheduledCheckInterval` out of the bundle would
    hold uDeck to whatever it ships, a day included.

    **The date is moved back rather than the hour waited out.** Sparkle counts
    its interval from `SULastCheckTime` when it starts, so the lab writes a last
    look an hour less `HOUR_LEFT_SECONDS` ago by the guest's clock
    (`app.last_checked`), on a machine that remembered nothing else
    (`_a_uDeck_that_never_looked`), and starts uDeck. Its feed must hear it when
    that hour is up: at most `EARLY_SECONDS` before, and at most `LATE_SECONDS`
    after — Sparkle's timer leeway and a busy guest. The oracle is the feed's own
    log, as for `updates.it-looks-by-itself`, and nothing is pressed or opened.

    **Judged on the guest's clock.** The hour is up at the second the lab wrote
    plus `HOUR`, and the request is when the feed stamped it (`updates.heard_at`),
    both read off the guest's clock: how long the lab took to write the date, to
    start uDeck or to read the log counts for nothing. And a uDeck that took so
    long to start that a look at launch would land near the hour is the lab
    unable to tell the two apart, not a failure.

    **What it does not reach** is the look after a look. Sparkle schedules it an
    interval after each look ends (`scheduleNextUpdateCheckFiringImmediately:NO
    usingCurrentDate:NO`, SPUUpdater.m at the revision in Package.resolved) — read
    there, not measured, because a running timer's start cannot be moved back.
    Nor, by design, a look while an update uDeck found is waiting, for Install or
    for its restart: Sparkle's session is still open, and it looks again once it
    ends.

    **What it is red for**: a uDeck that waits longer than an hour between looks —
    the plist as 0.8.4 shipped it, 86400, measured silent for the whole wait (lab
    run 44082800224) — or does not look by itself at all; and one that looks at
    every launch, heard a second after it started (44082806321). A silence is
    uDeck's only when the feed still answers.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        _a_uDeck_that_never_looked(machine, check_dir, lab, feed)
        up = app.last_checked(machine, HOUR - HOUR_LEFT_SECONDS, "making uDeck's last look an hour ago, less a little") + HOUR
        app.launch(machine)
        step = "reading the guest's clock once uDeck has started"
        started = app.guest_epoch(machine, step)
        # A look at launch is stamped at most LOOKS_SECONDS after the second uDeck was
        # running by: at that bound and `EARLY_SECONDS` before the hour, it would pass.
        if up - started <= LOOKS_SECONDS + EARLY_SECONDS:
            raise LabError(
                step,
                f"uDeck was running only {up - started}s before the hour since its last look was up, and a look at "
                f"launch may take {LOOKS_SECONDS}s: the two could not be told apart",
            )
        asked = _uDeck_asks(machine, feed, [], up + LATE_SECONDS - started + HEARD_SLACK_SECONDS,
                            "listening to the feed while the hour since uDeck's last look runs out")
        _evidence(machine, check_dir, "uDeck running", lab)
        if not asked:
            _expect_the_feed_still_answers(feed, "nothing of uDeck's was opened")
        expect(
            bool(asked),
            f"uDeck started {up - started}s before an hour had passed since its last look, and its feed heard nothing "
            f"from it until {LATE_SECONDS}s after the hour was up: it does not look again within an hour — it waits "
            f"longer between looks (`SUScheduledCheckInterval` in what it ships) or does not look by itself",
        )
        step = "reading when the feed heard uDeck"
        heard = updates.heard_at(asked[0])
        if heard is None:
            raise LabError(step, f"the feed's line carries no time the lab can read: {asked[0].strip()}")
        late = heard - up
        expect(
            late >= -EARLY_SECONDS,
            f"uDeck asked its feed {heard - started}s after it started, {-late}s before an hour had passed since its "
            f"last look: it looks at launch whatever its last look, not once an hour",
        )
        expect(
            late <= LATE_SECONDS,
            f"uDeck asked its feed {late}s after the hour since its last look was up, more than Sparkle's "
            f"{LEEWAY_SECONDS}s leeway and a busy guest's {LOOKS_SECONDS}s: it waits longer than an hour between looks",
        )
        lab.note(
            f"   uDeck asked its feed by itself {late:+d}s from the hour after its last look ({heard - started}s after "
            f"it started), with nothing pressed: {asked[0].strip()}"
        )
    finally:
        feed.collect_log(check_dir)
        feed.stop()


@pairs.takes(pairs.ONLY_THIS_CHECKOUT)
def check_switched_on_it_looks_by_itself(machine, check_dir, lab):
    """Once the operator turns automatic checks back on, uDeck asks its feed without being asked again.

    **The machine is one whose operator turned them off.** uDeck ships with
    automatic checks on (`updates.it-looks-by-itself`), so a switch to turn on
    has to have been turned off first — and turning it off in the window would
    cost a check the last-check date that stops the switch from causing another
    for an hour (see "Why it answers in seconds" below). So the lab writes what that
    operator's click writes, `SUEnableAutomaticChecks` false in uDeck's
    preferences, into a machine that remembers nothing else, and reads it back
    before uDeck starts (`app.switch_automatic_checks_off`). It is the one
    preference the lab writes, and it is the operator's answer, not the one the
    check is after.

    **Off is held to as well.** A uDeck that asks its feed before the switch is
    touched, with Sparkle keeping automatic checks off, did what the operator
    switched off — a failure, and this check's own now, where it used to belong
    to the check that uDeck as it ships stays quiet.

    The switch is the one in Settings' updates (`AUTOMATIC`; General since the redesign, About before it), turned on with the
    machine's pointer, and nothing else is pressed afterwards: "Check now" is
    exactly what this check must not touch, because a request it caused would be
    indistinguishable in the log.

    **The feed is listened to first and the switch read back after**, the other
    way round from `ui.press`. Reading a control back is a walk of the whole
    window: measured on 2026-09-26 (.build/e2e/20260926-203904Z, since rotated
    out and not kept), `ui.press` on this switch returned 38 s after the guest's
    clock read 20:45:30.09 just before the click, and the guest's server had
    logged the request at 20:45:31 — so a
    wait counted from the read-back would be counting the walk. The walk is made
    only when the feed heard nothing, and then it decides whose that silence is:
    a switch still reading off is a click that did not land, which is the lab's;
    a switch reading on is uDeck's.

    **Why it answers in seconds and not in an hour.** Sparkle looks by itself when
    `SUScheduledCheckInterval` (3600 in the plist, which is Sparkle's own floor;
    86400 until 0.8.5) has passed since `SULastCheckTime` — and a uDeck that
    has never looked has no such date, so the moment it may look it is overdue,
    and Sparkle looks at once (`scheduleNextUpdateCheckFiringImmediately:` with no
    last check falls back to `distantPast`). Turning the switch on is that moment:
    the setter posts `SUUpdateAutomaticCheckSettingChangedNotification`, and the
    updater resets its cycle one second later (`resetUpdateCycleAfterDelay`). So
    the check starts from a machine that has forgotten any previous check
    (`app.forget_preferences`), and `SWITCHED_ON_SECONDS` is the measured delay
    with room for a slow machine.

    **A request is not the whole answer.** A switch that asks for one check
    instead of turning checking on brings the same request, so once the feed has
    heard uDeck, Sparkle's own setting is read in the guest and has to say on
    (`_what_sparkle_keeps_once_on`). And a silence is uDeck's only when the feed
    still answers (`_expect_the_feed_still_answers`) and the switch reads on.

    **What it is red for**: a switch that is not wired to the updater — a toggle
    that moves and tells Sparkle nothing, or a `checksAutomatically` that does not
    set `automaticallyChecksForUpdates`. Both measured red on 2026-09-26, with the
    switch reading on and the feed silent for the whole wait
    (.build/e2e/20260926-211106Z and 20260926-210840Z, kept in
    .build/e2e/kept/). And a switch whose setter asks for one check instead —
    `updater.checkNow()` in the updates' binding — red on 2026-09-27: the feed
    heard uDeck within the second, and Sparkle kept no `SUEnableAutomaticChecks`
    at all (.build/e2e/20260927-135358Z, kept), where this check as it was before
    was green (-141823Z, kept). On the build as it shipped then, with automatic
    checks off in its plist, the same read says `1` at once, and a restart then asks the feed nothing for 30 s,
    because the last check is a second old (-132223Z, probe.switch-then-restart,
    kept). What it does not reach is the next check an hour later; that is
    `updates.it-looks-every-hour`'s, which moves the last look back rather than
    waiting for Sparkle's timer.

    **A request before the switch is touched** is uDeck looking with automatic
    checks off, and fails the check with the line — it also set the last-check
    date that would stop the switch from causing another, so nothing after it
    could be asked anyway.
    """
    feed = updates.Feed(machine, lab.note)
    try:
        _a_uDeck_that_never_looked(machine, check_dir, lab, feed, switched_off=True)
        app.launch(machine)
        _open_the_about_pane(machine, check_dir)

        step = "reading the feed's log before the switch is turned on"
        before = updates.asked_for_the_appcast(feed.read_log(step))
        expect(
            not before,
            f"uDeck asked its feed for an update by itself with automatic checks switched off — Sparkle keeps "
            f"{app.AUTOMATIC_CHECKS} as {KEPT_OFF}, as the operator's switch writes it — before anything was "
            f"pressed: {before[:1]}",
        )
        switch = _the_switch_as_the_operator_left_it(machine, check_dir, lab)
        began = machine.clock()
        machine.click(*switch.middle, f"turning automatic checks on: {switch}")
        asked = _uDeck_asks(machine, feed, before, SWITCHED_ON_SECONDS, "listening to the feed after the switch")
        took = machine.clock() - began
        _evidence(machine, check_dir, "automatic checks turned on", lab)
        said = _what_the_pane_says_or_why_not(machine)
        if not asked:
            _expect_the_click_landed(machine, switch)
            _expect_the_feed_still_answers(feed, said)

        expect(
            bool(asked),
            f"automatic checks were turned on in uDeck's own window and its feed heard nothing from uDeck "
            f"in {SWITCHED_ON_SECONDS:.0f}s. A uDeck that has never looked is overdue the moment it may "
            f"look, so the switch did not reach the updater; the pane says: {said}",
        )
        kept = _what_sparkle_keeps_once_on(machine)
        expect(
            kept == KEPT_ON,
            f"uDeck asked its feed {took:.0f}s after automatic checks were turned on, and Sparkle does not "
            f"have them on: it keeps {app.AUTOMATIC_CHECKS} as {kept if kept is not None else 'nothing at all'}, "
            f"where the switch turning them on writes {KEPT_ON}. The switch made one check instead of turning "
            f"checking on, and uDeck will not look by itself again; the pane says: {said}",
        )
        lab.note(
            f"   uDeck asked its feed {took:.0f}s after automatic checks were turned on, and Sparkle keeps "
            f"{app.AUTOMATIC_CHECKS} = {kept}: {asked[0].strip()}"
        )
    finally:
        feed.collect_log(check_dir)
        feed.stop()


# --- The update by a published release ------------------------------------------


@pairs.takes(pairs.A_PUBLISHED_RELEASE)
def check_a_published_release(machine, check_dir, lab, pair):
    """A published release updates itself to another, the way it does on a person's Mac — by default the one before latest to latest.

    Everything `updates.sparkle` cannot reach, because it serves its own feed and
    signs with its own key: the release key's private half — only in GitHub's
    secrets — signing what the `SUPublicEDKey` baked into a released bundle
    accepts, the real feed and its latest redirect, and the download from GitHub's
    asset host, the install and the relaunch. Driven exactly like
    `updates.sparkle`: the release's zip, fetched and checked on this Mac
    (`releases`), unpacked in the guest; started; Settings → its updates → "Check now"
    pressed with the machine's pointer, because a release before 0.6.0 does not
    look by itself; the offer installed. The verdict is the bundle on the guest's
    disk — the two version keys "to"'s own zip carries — and a new process that
    stays, with screenshots of the offer and of the version installed.

    "to" = `latest` is the real feed, untouched: the release asks it as it
    ships. "to" = a release by name (`--to 0.5.0`) is that release's own appcast
    asset, written into the guest's preferences as `SUFeedURL`, which Sparkle reads
    before the plist. "from" may be a build of this checkout too, built with
    "to"'s public key. "to" can never be a build of this checkout
    (`pairs.APublishedRelease`).

    **On the default pairs, the one check that talks to github.com**, from inside
    the guest — that is what it checks: the appcast and the archive, and — once it
    is installed — 0.6.1 and later read the real plugin catalogue at launch, as
    they ship. `updates.sparkle` given a published release as "to" talks to GitHub
    the same way. Before it starts and again before it says anything against
    uDeck, the guest asks GitHub for the feed and the archive itself
    (`updates.github_answers`): no answer, or GitHub answering with trouble of its
    own (403, 429, a 5xx), is "could not check", with what was said, never red.

    **What it is red for** — the README's "What it is red for" under "The update by
    a published release" in full. Found on this Mac before any machine, from what
    GitHub serves (`pairs.PairDefect`): a "to" whose appcast's signature does not
    hold over its zip under the `SUPublicEDKey` that zip carries — the release
    key's private half no longer the key released bundles trust; a zip and an
    appcast that disagree on length, version or bundle; an appcast that is not
    XML, has no item for the zip, or whose item lacks a version, a length or an
    edSignature; an item that sends uDeck anywhere but the zip GitHub's API lists
    for that release (scheme and host in any case, https's port written or not,
    the rest exactly); a zip whose Info.plist cannot be read; a latest without its
    appcast or its zip; GitHub answering 404 or 410 for an asset its own API
    lists; and, in the lab's own pair, a latest not newer than the release before
    it by CFBundleVersion — every uDeck on the release before latest would say it
    is up to date — whatever else is broken in latest (a release before latest
    that does not hold together is never compared: it is "could not check"). The same "not newer" in a pair given
    on the command line is refused before anything starts. Found in the guest:
    "from" not taking "to" — the disk keeps "from", the report saying what the pane
    said and what GitHub answered the guest — uDeck saying it is up to date or that
    the check did not finish while its feed declares "to", and everything
    `updates.sparkle` is red for.

    **Which releases can be "from"** is read from each release's own source:
    only a settings window whose controls carry the identifiers the lab presses by
    (`releases.CHECK_NOW_PATH`) can be driven, and that is 0.5.0 onwards; 0.4.0
    and older are refused before anything starts. A release offered latest has to
    ship the latest feed itself, or the pair is refused: it would not prove the
    latest redirect.
    """
    _the_whole_update(machine, check_dir, lab, pair)


# --- What the two about looking by itself do ---------------------------------------


def _a_uDeck_that_never_looked(machine, check_dir, lab, feed, switched_off=False):
    """One lab build installed, nothing remembered about updates, and a feed that offers nothing.

    One build and not two: both checks end at the request, and what the feed
    would have offered is not part of either question (`updates.empty_appcast`).

    The preferences are read before they are forgotten, and said when there were
    any — a machine another check used is not a fault, but what it remembered is
    worth a line in the report. `switched_off` then writes the one thing an
    operator who turned automatic checks off would have left behind.
    """
    builder = lab.builder(feed.url, check_dir.name)
    installed = builder.build(*FIRST)
    app.install(machine, installed.zip, lab.note)
    step = "preparing the machine for a check about looking by itself"
    there = app.installed_version(machine)
    if there != FIRST:
        raise LabError(step, f"the lab installed {FIRST}, but the machine has {there}")

    _a_machine_that_remembers_nothing(machine, lab, step)
    if switched_off:
        app.switch_automatic_checks_off(machine, step)
        lab.note(f"   automatic checks switched off, as an operator's click leaves them: {app.AUTOMATIC_CHECKS} = {KEPT_OFF}")

    appcast = check_dir / updates.APPCAST
    appcast.write_text(updates.empty_appcast())
    feed.serve(appcast)


def _a_machine_that_remembers_nothing(machine, lab, step):
    """Whatever macOS kept for uDeck from before this check, taken away — and said when there was any.

    The preferences are read before they are forgotten: a machine another check
    used is not a fault, but what it remembered is worth a line in the report.
    Sparkle reads all of it before the plist — whether and when to look, and
    `SUFeedURL`, which a neighbouring check with a pair may have written — so a
    check that starts from it is about the machine, not about what it installed.
    """
    kept = app.preferences(machine, step)
    if kept is not None:
        lab.note(
            f"   macOS kept preferences for uDeck from before this check, taking them away: "
            f"{' '.join(kept.split())[:200]}"
        )
        app.forget_preferences(machine, step)


def _uDeck_asks(machine, feed, before, seconds, step):
    """uDeck's requests for the appcast beyond `before` — as soon as there is one, or none after `seconds`.

    Read as it goes rather than once at the end: the check that expects silence
    can say when the silence broke, and the one that expects a request stops
    waiting when it comes. The log only grows, so what is new is what follows the
    requests already seen.

    Silence is said only after a read that *started* once the time was up: a read
    that began before and came back after it carries the log as it was when it
    began, and a request written since would be missing from it.
    """
    deadline = machine.clock() + seconds
    while True:
        reading = machine.clock()
        asked = updates.asked_for_the_appcast(feed.read_log(step))[len(before):]
        if asked or reading >= deadline:
            return asked
        if machine.clock() < deadline:
            machine.sleep(LISTEN_EVERY_SECONDS)


def _the_switch_as_the_operator_left_it(machine, check_dir, lab):
    """The switch for automatic checks in Settings' updates, reading off — or why not.

    Found by its identifier in a walk of the window, because `ui.find` answers
    where a control is and not what it reads, and what it reads is the precondition:
    a switch already on would be turned *off* by the press.

    Sparkle keeps automatic checks off on this machine — the lab wrote it and read
    it back before uDeck started — so a switch reading on is the pane not
    showing what uDeck does, and a failure. A pane without the switch, or with two,
    is the lab unable to find it.
    """
    step = "finding the switch for automatic checks"
    dump = ui.tree(machine, step)
    try:
        (check_dir / "updates-before-the-switch.txt").write_text(dump)
    except OSError as error:
        lab.note(f"   the updates pane's walk could not be kept: {error}")
    found = [control for control in ui.controls(dump, step) if control.identifier == AUTOMATIC]
    if len(found) != 1:
        raise LabError(step, f"{len(found)} controls in Settings' updates carry '{AUTOMATIC}', where there is one")
    switch = found[0]
    expect(
        switch.value == SWITCH_OFF,
        f"the switch for automatic checks reads {switch.value!r}, where Sparkle keeps them off "
        f"({app.AUTOMATIC_CHECKS} = {KEPT_OFF}) and an unchecked box reads {SWITCH_OFF!r}: the pane does "
        f"not show what uDeck does, and pressing it would turn automatic checks off, not on",
    )
    return switch


def _expect_the_feed_still_answers(feed, said):
    """The guest's server still answering — or the silence after the switch is the lab's.

    The same question `_wait_until_it_is_offered` asks before it says uDeck did not
    find an update, and for the same reason: the server is a process the lab left
    running in a machine it is also driving, and a feed that has since died hears
    nothing from anybody. "The switch did not reach the updater" would then be a
    sentence about the lab, wearing uDeck's name.
    """
    step = "asking whether the feed uDeck was given is still answering"
    if not feed.answers_now(step):
        raise LabError(
            step,
            "the guest's own server stopped answering, so its silence after the switch says nothing "
            f"about uDeck; the pane says: {said}",
        )


def _what_sparkle_keeps_once_on(machine):
    """Sparkle's own setting for looking by itself, once it reads on — or as it stands when the wait is up.

    **A request after the switch is not yet automatic checks being on.** A switch
    whose setter asks for one check — `checkNow`, or Sparkle's
    `checkForUpdatesInBackground` — brings exactly the same request, and leaves
    uDeck as quiet afterwards as the operator left it. What makes Sparkle look by itself from
    then on is `SUEnableAutomaticChecks` in uDeck's preferences, which it reads
    before the plist, and which its setter writes before it posts the change that
    ends in the request (`-[SPUUpdaterSettings setAutomaticallyChecksForUpdates:]`).
    The machine started with it off (`app.switch_automatic_checks_off`), so `1`
    there now is the switch's. Measured on the build as it shipped then, with
    automatic checks off in its plist: not there before the click, `1` in the
    first read after the request (.build/e2e/20260927-132223Z,
    probe.switch-then-restart, kept in .build/e2e/kept/).

    Read rather than proved by a restart. After the request Sparkle has a last-check
    date a second old, and the next check it would make by itself is an hour away:
    measured in the same run, uDeck quit and started again asked the feed nothing
    in 30 s, with the setting still `1`. A restart proves nothing unless the lab
    moves that date back, which is writing into Sparkle's memory to get the answer
    it wants.

    Giving up quietly, the way `app.wait_for_settings` does: what a value that never
    came means is the check's to say.
    """
    step = "reading whether Sparkle now looks by itself"
    deadline = machine.clock() + KEPT_SECONDS
    while True:
        kept = app.automatic_checks(machine, step)
        if kept == KEPT_ON or machine.clock() >= deadline:
            return kept
        machine.sleep(1)


def _expect_the_click_landed(machine, switch):
    """The switch reads on after the click — or the silence that followed is the lab's.

    Asked only when the feed heard nothing, because only then does it decide
    anything: a click that missed leaves the switch off and uDeck with nothing to
    do, and "uDeck did not look" would be a sentence about a pointer.
    """
    step = "reading the switch back after the click"
    after = ui.where_it_was(ui.tree(machine, step), switch, step)
    if after is None or after.value == switch.value:
        raise LabError(
            step,
            f"the lab clicked {switch.middle} for {switch} and it "
            + (f"still reads {after.value!r}: the click did not land on it" if after is not None
               else "is no longer there: the pane moved under the click"),
        )


# --- What the update and its control do --------------------------------------------


@dataclass(frozen=True)
class Offered:
    """What uDeck is offered, as the check holds the disk to it: both version keys, the archive's name, and where it comes from.

    `release` is the published release when "to" comes from GitHub, and None when
    the lab serves it from the guest's own loopback. `asked_at` is the feed uDeck
    asks, and `where` says both in words for the report.
    """

    version: str
    build: str
    archive: str
    release: releases.Release | None
    asked_at: str

    @property
    def keys(self):
        return self.version, self.build

    @property
    def where(self):
        if self.release is None:
            return f"from the lab's feed in the guest ({self.asked_at})"
        return f"from GitHub ({self.asked_at})"


def _prepare(machine, check_dir, lab, feed, pair, signed_by=None, by_itself=False, launched=None, first_look=None,
             mode=None):
    """The pair's "from" installed and running, and its "to" offered to it.

    `by_itself` leaves "from" as it ships, putting in place what a check of its
    own finds; otherwise it is made to leave it for **Install**
    (`app.no_installs_by_itself`), since the checks that press for the update
    judge that press. `launched`, a list, gets the processes of "from" the
    moment it is started — before anything it found could have replaced it.
    `first_look`, seconds, makes it look by itself that long after it starts
    rather than the moment it does (`app.first_check_after`). `mode` is what it
    does with what it finds (`app.choose_update_mode`, 0.8.6), written as the
    choice in Settings writes it.

    "from" is a build of this checkout, made here — with "to"'s public key when
    "to" is a release — or a published release's zip, which the lab has already
    fetched and checked against its appcast (`pairs.resolve`). Either way it is
    unpacked inside the guest only (`app.install`).

    "to" is a build of this checkout, signed (`signed_by`, or the run's own key)
    and served from the guest's own loopback, or a published release, which the
    guest fetches from GitHub itself. "from" is pointed at it through the guest's
    preferences whenever its own Info.plist points elsewhere (`_the_feed_from_asks`).

    The machine may not be fresh: with --vm per-group or per-run the previous
    check left its own uDeck installed and running, and what macOS remembered for
    it, so this establishes the state rather than assuming it (Q17).
    """
    builders = {}

    def build(end):
        key = end.public_key
        if key not in builders:
            builders[key] = (lab.builder(feed.url, check_dir.name) if key is None
                             else lab.builder(feed.url, check_dir.name, release_key=key))
        return builders[key].build(*end.keys)

    archive = pair.from_.zip if isinstance(pair.from_, releases.Release) else build(pair.from_).zip
    asked_at, written = _the_feed_from_asks(pair, feed)
    if isinstance(pair.to, pairs.Checkout):
        offered_build = build(pair.to)
        offered = Offered(*pair.to.keys, offered_build.zip.name, None, asked_at)
    else:
        offered_build = None
        offered = Offered(*pair.to.keys, pair.to.zip.name, pair.to, asked_at)

    app.install(machine, archive, lab.note)
    step = "preparing the machine for the update check"
    there = app.installed_version(machine)
    if there != pair.from_.keys:
        # The lab installed it a moment ago: this is the lab, not uDeck.
        raise LabError(step, f"the lab installed {pair.from_.keys}, but the machine has {there}")
    _a_machine_that_remembers_nothing(machine, lab, step)
    if not by_itself:
        app.no_installs_by_itself(machine, step)
    if mode is not None:
        app.choose_update_mode(machine, mode, step)
        lab.note(f"   uDeck starts with {app.UPDATE_MODE} = {mode}")
    if written:
        app.point_the_feed_at(machine, asked_at, step)
        lab.note(f"   uDeck in the guest asks {asked_at} for its updates ({app.FEED_URL} in its preferences)")

    if offered_build is not None:
        key = signed_by or lab.signing_key
        signature = updates.sign(offered_build.zip, key, updates.find_sign_update(lab.repo_root))
        appcast = check_dir / "appcast.xml"
        appcast.write_text(updates.appcast(updates.Offer(offered_build, signature, offered_build.zip.stat().st_size), feed.base_url))
        feed.serve(appcast, offered_build.zip)
    else:
        fine, said = updates.github_answers(machine, offered.release, asked_at, "asking GitHub from inside the guest")
        lab.note(f"   {said}" + ("" if fine else " — uDeck is asked anyway, and what it does with that is the verdict"))

    # The moment before it starts: Sparkle counts from the date written, not from the launch, so the signing, copying
    # and serving above would otherwise come out of the delay.
    if first_look is not None:
        app.first_check_after(machine, first_look, step)
    app.launch(machine)
    if launched is not None:
        launched.extend(app.running_pids(machine))
    machine.screenshot(check_dir, "uDeck running")
    return offered


def _the_feed_from_asks(pair, feed):
    """The feed "from" asks for its updates, and whether the lab has to write it into the guest's preferences.

    A build of this checkout carries the lab's feed in its Info.plist and a
    release carries the real one, so a pair needs the write only when "to" is
    elsewhere: a release offered a build of this checkout (the lab's feed); a
    build of this checkout offered the latest release (the real feed); anything
    offered a release by name (that release's own appcast). A release offered the
    latest one asks the feed it ships with, untouched — that is the point of it.
    """
    from_a_release = isinstance(pair.from_, releases.Release)
    if isinstance(pair.to, pairs.Checkout):
        return feed.url, from_a_release
    if pair.to_by_the_latest_feed:
        if from_a_release:
            if pair.from_.shipped_feed not in config.LATEST_FEEDS:
                # `pairs.resolve` refuses this pair; reaching here is the lab's mistake.
                raise LabError(
                    "choosing the feed uDeck asks",
                    f"{pair.from_.version} ships {pair.from_.shipped_feed!r}, not the latest feed, and was offered latest",
                )
            return pair.from_.shipped_feed, False
        return config.LATEST_FEED, True
    return pair.to.own_appcast, True


def _one_press(shown):
    """Whether the uDeck in front looks and installs in one press (0.9.12 on): what `_open_the_about_pane` found."""
    return getattr(shown, "identifier", None) == ui.CHECK_AND_INSTALL


def _offered_already(shown):
    """Whether the pane opened on **Update** — a version found or downloaded before anything was pressed."""
    return getattr(shown, "identifier", None) in ("updates.install", "updates.restartAndInstall")


def _open_the_about_pane(machine, check_dir, shot="the updates in Settings"):
    """Settings open on uDeck's own updates: General since the redesign, About before it (`ui.open_updates_pane`)."""
    ui.open_settings_and_wait(machine, "opening uDeck's settings")
    # About is in every release's sidebar; General is not.
    ui.wait_for(machine, "section.about", "waiting for the settings window")
    element = ui.open_updates_pane(machine, "choosing uDeck's updates")
    machine.screenshot(check_dir, shot)
    return element


def _the_installed_version_on_screen(machine, check_dir, lab):
    """The uDeck that came back, its updates open in Settings — a picture of the version installed, for a person.

    After the verdict, and evidence only: the verdict is the disk. A window that
    cannot be opened is said and changes nothing.
    """
    try:
        _open_the_about_pane(machine, check_dir, shot="the installed version")
    except LabError as error:
        lab.note(f"   no screenshot of the installed version: {error.reason}")


def _expect_the_guest_still_reaches_github(machine, offered, lab):
    """Before anything is said against uDeck about an update from GitHub: the guest still reaches it.

    The same two questions `_prepare` asked before uDeck was started
    (`updates.github_answers`), asked again at the moment of judging: a guest that
    has lost the network since gives uDeck nothing to find or download, and "uDeck
    did not update" would be a sentence about the network. That raises — "could
    not check", with curl's words — and so does GitHub answering with trouble of
    its own (403, 429, a 5xx). Only an asset GitHub says is not there is left for
    the verdict: every uDeck that looks meets that too.

    Returns whether everything answered, and GitHub's answer in words — or None
    when the update does not come from GitHub at all.
    """
    if offered.release is None:
        return None
    fine, said = updates.github_answers(
        machine, offered.release, offered.asked_at, "asking GitHub from inside the guest before judging"
    )
    lab.note(f"   before judging, {said}")
    return fine, said


def _wait_until_it_is_offered(machine, check_dir, lab, offered, feed):
    """Until uDeck offers the update — or says something that means it will not.

    The button never appearing is not by itself uDeck being wrong: the press may
    not have landed, or uDeck may still be looking. What the pane says decides
    which it is. A finished answer — "up to date", "the check did not finish" —
    against a feed that answers and an appcast that declares a newer build is
    uDeck getting it wrong, and a failure. Anything else is the lab's own, and
    stays "could not check".

    "A feed that answers" is asked again here, and not taken from the fact that it
    answered when it was started. The guest's server is a process the lab left
    running in a machine it is also driving, and a feed that has since died gives
    uDeck nothing whatever to find — so the sentence "uDeck did not offer the
    update" would be about the lab, wearing uDeck's name.
    """
    seconds = OFFER_FROM_GITHUB_SECONDS if offered.release is not None else config.UI_APPEAR_SECONDS
    try:
        return ui.wait_for(machine, "updates.install", "waiting for uDeck to offer the update", seconds=seconds)
    except NotThere:
        _evidence(machine, check_dir, "no update offered", lab)
        said = _what_the_pane_says_or_why_not(machine)
        if offered.release is not None:
            fine, reached = _expect_the_guest_still_reaches_github(machine, offered, lab)
            # "Still answers" only when it does: a feed GitHub says is not there
            # is the release's own trouble, and the sentence names it.
            feed_said = (
                f"although the feed it was given declares it and still answers the guest ({reached})" if fine
                else f"and GitHub answers the guest: {reached}"
            )
        else:
            step = "asking whether the feed uDeck was given is still answering"
            if not feed.answers_now(step):
                raise LabError(
                    step,
                    "the guest's own server stopped answering, so there was nothing for uDeck to "
                    f"find and nothing to say about it; the pane says: {said}",
                ) from None
            feed_said = "although the feed it was given declares it and still answers"
        expect(
            UP_TO_DATE not in said and DID_NOT_FINISH not in said,
            f"uDeck did not offer {offered.version}, {feed_said}; the pane says: {said}",
        )
        raise


def _expect_it_is_the_same_uDeck(machine, before, said):
    """The application that refused the update is the one that was asked to install it.

    "The version on disk did not change" is also true of a uDeck that died on the
    press, and of one that was never running to begin with. Refusing is something
    an application does while carrying on being itself.
    """
    step = "looking for uDeck after the refusal"
    after = app.running_pids(machine, step)
    expect(
        after == before,
        f"uDeck was running as {sorted(before)} when Install was pressed and is "
        f"{('running as ' + str(sorted(after))) if after else 'not running'} now — it did not "
        f"refuse the update and carry on; the pane says: {said}",
    )


# The guest's server is `python3 -m http.server`, whose log line reads
# `"GET /uDeck-0.4.2.zip HTTP/1.1" 200 -`. The status is there; the byte count is
# not — that trailing `-` is what it always writes — so what can be required is
# that the archive was asked for and answered, never how much of it arrived. The
# protocol version sits inside the quoted request and is not part of the question.
def _served(log, name):
    """The lines where the guest's server answered 200 for `name`."""
    asked_for = re.compile(rf'"[^"]*/{re.escape(name)}[^"]*"\s+200\b')
    return [line for line in log.splitlines() if asked_for.search(line)]


def _prove_it_fetched_and_refused(offered, log, said):
    """The control has to show uDeck reached the signature, not merely that nothing happened.

    One witness, and it is the guest's own access log answering for the archive:
    Sparkle checks the signature *after* downloading, so an archive served is a
    signature that was checked and rejected. It is language-independent, and it is
    about the update rather than about uDeck's mood.

    What used to be accepted beside it was the pane saying "The check did not
    finish" — which uDeck prints for any trouble the updater runs into, including
    never having got as far as the archive. With that as a witness the control
    could pass having pressed nothing and downloaded nothing, which is the shape
    of a control that proves nothing (Q34, Q37). The pane's words stay in the
    report, as evidence for a person, and decide nothing.
    """
    if _served(log, offered.archive):
        return
    raise LabError(
        "proving the update was refused",
        f"the guest's server never answered for {offered.archive}, so nothing reached the "
        f"signature this control is about; it saw: {log.strip()[-300:] or 'nothing'}; "
        f"the pane says: {said}",
    )


def _nothing_is_still_installing(machine):
    """Nothing may be mid-install when the control says nothing installed.

    The verdict is the version on disk after a fixed wait, which on its own is
    only true of the moment it was read. Sparkle installs through a helper of its
    own, so one still running means the wait was simply too short and the control
    has not measured what it claims to measure.
    """
    step = "looking for an install still in flight"
    # The pattern is broken up so that this command's own shell in the guest,
    # whose arguments `pgrep -f` also reads, cannot match it.
    running = machine.ssh.ask("pgrep -fl '[A]utoupdate|[o]rg.sparkle-project' || true", step).stdout.strip()
    if running:
        raise LabError(step, f"something was still installing after {REFUSAL_SECONDS:.0f}s: {running}")


def _evidence(machine, check_dir, step, lab):
    """A screenshot as evidence: collected, never raised.

    Anything that can raise between a measurement and the sentence that judges it
    turns a failed check into "could not check" (Q34) — and takes the artefact
    with it, which is the one Q38 wants most.
    """
    try:
        machine.screenshot(check_dir, step)
    except LabError as error:
        lab.note(f"   no screenshot '{step}': {error.reason}")


def _what_the_pane_says(machine):
    """Every sentence the settings window shows — when the verdict turns on them."""
    return " | ".join(ui.static_texts(machine, "reading what the pane says"))


def _what_the_pane_says_or_why_not(machine):
    """The same, where they are only evidence: a window that cannot be read is not a verdict."""
    try:
        return _what_the_pane_says(machine)
    except LabError as error:
        return f"(the settings window could not be read: {error.reason})"


def _wait_for_the_relaunch(machine, before, deadline):
    """The pids uDeck has once one of them is new: Sparkle relaunches after the swap.

    Read once, the moment the version changes, this catches uDeck mid-relaunch
    and pronounces "it did not come back" against an update that worked. The
    deadline is the install's own — what the check gives the whole install is
    what it gives the relaunch inside it, never a second budget on top.
    """
    while True:
        now = app.running_pids(machine)
        if now - before or machine.clock() >= deadline:
            return now
        machine.sleep(2)


def _the_version_once_it_is(machine, wanted, deadline):
    """The version on disk once it is `wanted`, or what it still is at the deadline."""
    while True:
        version = app.installed_version(machine)
        if version == wanted or machine.clock() >= deadline:
            return version
        machine.sleep(5)


def _the_version_after(machine, seconds):
    """What is installed after `seconds` of watching.

    The negative control waits the whole time on purpose: "nothing happened" is
    worth something only after long enough for something to have happened.
    """
    deadline = machine.clock() + seconds
    while machine.clock() < deadline:
        machine.sleep(5)
    return app.installed_version(machine)
