"""Does a setting the operator changed still hold?

Two checks, and between them they close the one path through uDeck that every
other group of checks leaves untouched: the operator opens the settings window,
changes something, and expects it to matter — now, and the next time uDeck
starts.

**Every other check in the lab drives a uDeck that has never been configured.**
The panel checks install a build and use it as it ships; the login checks flip
one switch and then ask the *system's* database about it, never uDeck's own
file. So a uDeck that wrote nothing to disk, or wrote it and never read it back,
or read it back and never told the running application, would be green
everywhere — and the operator would find his shortcut back to ⌃⌥U every morning.
`panel.the-hotkey-dies-with-udeck` says this in so many words about
`HotKeyMonitor.unregister`, which nothing could observe until a setting changed
in a running uDeck.

**The change is made in the window, with the pointer, and never in the file.**
A check that wrote `~/.udeck/settings.json` itself and restarted uDeck would be
a check about `JSONFileStore` and about nothing the operator does: it would be
green on a settings window whose controls were wired to nothing at all, which is
the failure most worth catching, because it is the half of this feature a person
actually touches. So the lab clicks the control, and the file is something it
*reads* afterwards — one of the two halves of the verdict, never the way in.

**Both halves, because neither is the promise on its own.** The file is what
survives uDeck; the behaviour is what the operator asked for. A uDeck that saved
perfectly and ignored what it loaded would pass the first; a uDeck that applied
the change and saved nothing would pass the second and lose it at the next
launch. So each check says what the file holds *and* what uDeck does about it,
and the second half is read out of uDeck's own log rather than off the screen —
the panel is translucent over whatever is behind it, and "something changed at
the top of the screen" is the evidence that passes for the wrong reason.

**And the file is read whole, not one key deep.** What a settings file does not
say is read back as the shipped default (`AppSettings.init(from:)` decodes every
key with `decodeIfPresent`), so a save that writes the operator's one change and
drops the twelve keys around it resets his density, his theme and his panel
sizes at the next launch and says nothing anywhere. A check that read back only
what it clicked would be green over exactly that, so both of them require the
keys the operator never touched to still be there and still to read what uDeck
ships (`_expect_the_rest_is_still_there`).

**When the file is not there at all, uDeck is asked why.** It answers when the
store refuses it — `could not save the settings: <error>` from `DeckModel.save`
— and that is a different failure from a control that never asked anything to be
saved: one is the machine's, the other is uDeck's. That line is written in the
`plugins` category, so the window these checks read keeps it along with the
panel's and the gesture's (`panel.CATEGORIES`), and the verdict names it when it
is there and says it was not when it is not.

**Which settings, and why only these two.** Most of what the Opening screen
offers can only be photographed: a dwell that is 60 ms rather than 80, a panel a
little wider. Two of them uDeck answers out loud, and those are the two here.
The shortcut is one — uDeck writes the combination it took from the window
server, and both halves of a change are readable, the old chord dead and the new
one live. "Retract when you switch applications" is the other: the same scene,
made twice, gives `open -> collapsed on otherAppActivated` with it on and
`otherAppActivated ignored in open` with it off, both in the log (measured
2026-09-25, .build/e2e/20260925-004441Z). Density is the one that got away:
its segments carry an `AXDescription`, which nothing else on these screens
does, and they sit at y 948 with the window's lower edge at 846 — below it, and
reachable only after a scroll.

**What each check is red for.** `settings.a-switch-survives-a-restart` catches a
setting that is not saved, or is saved and not read at launch:
`collapseOnAppSwitch` is read live from `settings` every time the panel applies
an event, so once the file is right at launch the behaviour follows.
`settings.the-shortcut-changes-at-once-and-survives` catches the same two and a
third that is nobody else's: `PanelController.settingsChanged` handing the new
combination to the window server. A build that saved the shortcut and left
`HotKeyMonitor` alone writes a perfect file, starts perfectly the next morning,
and does nothing at all for the rest of the day the operator changed it —
measured on 2026-09-25, with `hotKeys.apply` taken out of `settingsChanged`: the
file said ⌃⌥⇧U, 1935 bytes, written in the same 0.29 s as ever
(.build/e2e/20260925-003919Z). No check that reads the file can see that, which
is why both checks read what uDeck *did* as well.

**A restart here is uDeck's, not the machine's.** What is being asked is whether
the file uDeck wrote is the file uDeck reads — `DeckModel.init` loads it once, at
launch — and quitting uDeck and starting it again is exactly that question, at a
tenth of the cost of rebooting a guest. The machine restarting is the login
checks' subject, where the system's own database is what has to come through a
boot.

Both checks read uDeck's log in steps (`panel.Story`) and both rest on the rule
every stretch of quiet in this lab rests on: **a uDeck that was running and is
gone is uDeck failing** (`panel.expect_it_was_still_there`). A machine that
cannot be reached, or a window on the log that never started, is the lab's and
says so.

**A third check asks about the window itself, not a setting in it.**
`settings.opened-from-the-panel-in-front` opens Settings the way the operator
does most — the panel's gear — with another application in front before, and
asks whether Settings is then where the keyboard is.
"""

from udeck_e2e import app, ax, config, panel, probes, ui, updates
from udeck_e2e.errors import CheckFailed, LabError, expect

VERSION = ("0.4.1", "6")

# What the switch this check turns off has to read in the file afterwards. It is
# `false` and not merely "different": `collapseOnAppSwitch` ships as true
# (`AppSettings.init`), the control is a `Toggle` bound straight to it
# (`OpeningSettings`), and one press is one change.
SWITCHED_OFF = False


def check_a_switch_survives_a_restart(machine, check_dir, lab):
    """A switch turned off in uDeck's own window is still off after uDeck is restarted.

    The switch is "retract when you switch applications"
    (`config.THE_SWITCH` → `collapseOnAppSwitch`), and it is chosen because uDeck
    answers it in words. With it on, a panel the operator is working in goes
    away when something else comes forward; with it off, it stays. Both are
    lines in uDeck's log, and neither is a screenshot of a translucent panel.

    **The scene is made twice over and the switch is the only thing that
    differs.** Once before the change, which is the control: the same held
    panel, the same application brought forward with no click, and uDeck closing
    it on `otherAppActivated`. Without that, "the panel stayed" would be an
    empty kind of green — a scene that never worked leaves exactly the same
    silence as a setting that was obeyed. Once after the change and after uDeck
    has been restarted, which is the check. And the news of the switch has to
    have reached uDeck both times, or nothing was asked of the setting at all
    (`panel.news_of_another_application`).

    **The quiet after the interruption is uDeck's quiet.** The wait inside
    `panel.interrupt_a_held_panel` gives uDeck the ten seconds an answer would
    have had and then asks whether it could have given one — still running, its
    log still receiving, the guest's clock still ahead of the window's start. A
    uDeck that fell over during the stretch is uDeck failing, not a panel that
    obediently stayed.

    **What it is red for**, and both were measured on 2026-09-25: a uDeck that
    does not save the change (the file never says `false`, and the first half
    fails), and one that saves it and does not read it at launch (the file is
    right, the restarted uDeck retracts the panel anyway, and the second half
    fails). The living half — a uDeck that ignores the change until it is
    restarted — this check does not ask, and does not have to: the panel reads
    `settings.collapseOnAppSwitch` afresh every time it applies an event
    (`PanelController.apply`), so there is nothing between the file and the
    behaviour to break. The shortcut is the setting where there is, and the
    check next door is about exactly that.
    """
    log = _prepare(machine, check_dir, lab)
    story = panel.Story(machine, log, check_dir, lab.note)
    try:
        # The control: the switch as uDeck ships it, and what it does to the scene.
        said = _interrupt_a_held_panel(machine, story, check_dir, lab, " with the switch as it ships")
        panel.expect_it_closed(
            said, "open", "otherAppActivated", "another application coming forward, with the switch on"
        )

        # The change, made where the operator makes it.
        screen = ui.opening(machine, "opening uDeck's settings on Opening")
        _keep(check_dir, "opening-before-the-change.txt", screen.dump, lab)
        story.take("opening uDeck's settings")
        ui.press(machine, screen.switch(config.THE_SWITCH), f"turning '{config.THE_SWITCH}' off")
        machine.screenshot(check_dir, "the switch turned off")

        # The first half: what uDeck wrote down.
        wrote = _what_uDeck_saved(machine, check_dir, lab, lambda saved: _says(saved) is SWITCHED_OFF)
        if wrote is None:
            _nothing_reached_the_file(
                story,
                f"one control was clicked in uDeck's own settings window and {app.SETTINGS_FILE} is still not "
                f"there {config.SETTINGS_SAVE_SECONDS:.0f}s later: the operator's change is nowhere, and the "
                "next uDeck he starts has never heard of it",
            )
        expect(
            _says(wrote) is SWITCHED_OFF,
            f"{app.SETTINGS_FILE} says '{config.THE_SWITCH}' is {_says(wrote)!r} and not {SWITCHED_OFF!r} "
            f"after the switch was turned off in uDeck's own window: what uDeck saved is not what the "
            f"operator chose",
        )
        _expect_the_rest_is_still_there(wrote, f"'{config.THE_SWITCH}' was turned off")
        lab.note(
            f"   uDeck saved '{config.THE_SWITCH}' = {_says(wrote)!r}, and the "
            f"{len(config.SETTINGS_KEYS) - 1} keys the operator never touched with it"
        )

        # And the second: what the uDeck that reads that file does about it.
        _end_uDeck(machine, story, lab)
        app.launch(machine)
        machine.screenshot(check_dir, "uDeck running again")
        story.take("uDeck starting again")
        said = _interrupt_a_held_panel(machine, story, check_dir, lab, " after uDeck was restarted")
        expect(
            panel.closed_on(said) == [],
            f"the held panel closed on {panel.closed_on(said)} when another application came forward, "
            f"after '{config.THE_SWITCH}' had been turned off in uDeck's own window and uDeck restarted: "
            f"the operator turned retracting off and the panel he was working in was taken away anyway — "
            f"{panel.short(said)}",
        )
    finally:
        story.keep()


def check_the_shortcut_changes_at_once_and_survives(machine, check_dir, lab):
    """A shortcut changed in uDeck's window works at once, and still works after a restart.

    Three sentences about one combination recorded into one field, and each of
    them fails on a different build.

    **The change is the operator's: a click on the shortcut field and the new
    combination pressed into it** (the field replaced four modifier buttons and a
    list of keys with the redesign, stage 2, 2026-11-19). The field records with
    the shortcut let go (`PanelController.holdHotKey`) — a combination the window
    server holds for uDeck never reaches the window as a key press — and takes
    the new one when the press is in, so uDeck says `registered` once, for the
    combination chosen. A field that recorded nothing leaves the file and the log
    as they were, and the halves below say so.

    **At once**, which is the part nothing else in the lab reaches.
    `RegisterEventHotKey` hands a combination to one process until it gives it
    back, so changing the shortcut is two operations and not one: the old
    registration has to go and the new one has to be taken
    (`HotKeyMonitor.apply`, called from `PanelController.settingsChanged`). Both
    halves are read — the old combination moves the panel not at all, the new
    one opens it ready to be typed into — and so is uDeck's own line saying it
    took the new one, because a uDeck that re-registered and a uDeck that cannot
    hear are different failures and only that line tells them apart.

    **The old combination has to be dead**, and that is not a nicety: while a
    registration stands the window server delivers that key to that process and
    to nobody else, so a uDeck still holding ⌃⌥U has taken a key out of every
    other application on the Mac — which is the same thing
    `panel.the-hotkey-dies-with-udeck` is about from the other end, and the only
    thing in the lab that can see `HotKeyMonitor.unregister` work. Measured on
    2026-09-25 with `unregister()` taken out of `apply`: uDeck said it had
    registered ⌃⌥⇧U, the file was perfect, and the old ⌃⌥U went on opening the
    panel (.build/e2e/20260925-004113Z).

    **"Nothing happened" is free**, so the silence of the old combination is
    witnessed by the new one straight after it, on the same machine, in the same
    breath — a uDeck that heard no chords at all, or that had lost the
    registration to another application, would be silent for both. The same
    shape as `panel.a-chord-that-is-not-the-hotkey`, and for the same reason:
    what is being controlled for is the combination and not the way the lab
    presses it, so both chords are made the same way, inside the guest
    (`panel.press_the_chord`).

    **And after a restart**, which is the file's half. uDeck reads its settings
    once, in `DeckModel.init`, so what a restarted uDeck says it holds is what
    the file says — and the check reads both: the file, and then the line the
    new process writes at launch, and then the chord actually opening the panel.
    A build that saves the shortcut and reads the default back is green on
    everything above and loses the operator's choice every time he closes his
    laptop.

    **Two of the three, after the restart, and the old combination is not
    pressed again.** It is pressed once, in the uDeck that was told — where
    there *is* a registration to give back, and where leaving it standing is the
    failure this check exists to catch. The restarted uDeck never held it:
    `HotKeyMonitor.apply` takes one combination, from the file, and says which
    at launch — and both of those are read here before any chord is pressed. So
    a second silence would cost `config.NOTHING_HAPPENS_SECONDS` of deliberate
    waiting plus a chord and a read of the log, on every run, to witness what
    the file and that line have already said. That is the trade, and it is
    written down here rather than left for a reader to infer from the code.

    **uDeck is started inside the window on its own log, and the pointer is
    parked first**, for the reasons all five shortcut checks have them: the line
    that says which combination uDeck holds is written once, at launch, so a
    window opened afterwards begins after the only chance to read it — and a
    pointer left in the strip opens the panel by the gesture in the moment
    between the launch and the mark.
    """
    log = _prepare(machine, check_dir, lab, launch=False)
    panel.park_in_the_middle(machine)
    story = panel.Story(machine, log, check_dir, lab.note)
    try:
        _a_uDeck_holding(machine, story, check_dir, config.THE_HOTKEY, "uDeck starting")

        # The change, made where the operator makes it: the field clicked, which
        # it answers by recording, and a combination pressed into it that differs
        # from uDeck's own by exactly one modifier.
        screen = ui.opening(machine, "opening uDeck's settings on Opening")
        _keep(check_dir, "opening-before-the-change.txt", screen.dump, lab)
        story.take("opening uDeck's settings")
        recording = ui.press(machine, screen.shortcut, "clicking the shortcut field to record a new one")
        lab.note(f"   the field reads {recording.value!r} while it records")
        panel.press_the_chord(
            machine, config.HOTKEY_KEY_CODE,
            f"{config.THE_NEW_HOTKEY} pressed into the field", config.NEW_HOTKEY_MODIFIERS,
        )
        machine.screenshot(check_dir, "the shortcut changed")

        # The field took it, which is said before anything is asked of the log:
        # a press that never reached the field would otherwise fail much later,
        # on the old chord's silence, as something it is not.
        shown = _the_field_after(machine, recording, "reading the shortcut field after the chord")
        expect(
            shown is not None and shown.value == config.THE_NEW_HOTKEY,
            f"the shortcut field still reads {shown.value if shown else None!r} after {config.THE_NEW_HOTKEY} was "
            f"pressed into it, where it reads the combination it recorded: the key press never reached the field, "
            f"or the field did not take it",
        )

        # The running uDeck took the new combination out of the window server.
        # Said before either chord is pressed: a uDeck that never re-registered
        # and one that re-registered and cannot hear are two different failures,
        # and only this line tells them apart.
        said = panel.answer(machine, story, "the shortcut changed", panel.registered_hotkeys)
        panel.expect_it_holds(said, config.THE_NEW_HOTKEY)

        # What uDeck wrote down, which is what the restart below will read.
        wrote = _what_uDeck_saved(machine, check_dir, lab, lambda saved: _hotkey_in(saved) == config.THE_NEW_HOTKEY)
        if wrote is None:
            _nothing_reached_the_file(
                story,
                f"the shortcut was changed in uDeck's own settings window and {app.SETTINGS_FILE} is still not "
                f"there {config.SETTINGS_SAVE_SECONDS:.0f}s later: the combination the operator chose is nowhere, "
                "and the next uDeck he starts will hold the one he replaced",
            )
        expect(
            _hotkey_in(wrote) == config.THE_NEW_HOTKEY,
            f"{app.SETTINGS_FILE} says the shortcut is {_hotkey_in(wrote)} and not {config.THE_NEW_HOTKEY} "
            f"after it was changed in uDeck's own window: what uDeck saved is not what the operator chose",
        )
        _expect_the_rest_is_still_there(wrote, "the shortcut was changed")
        lab.note(
            f"   uDeck saved the shortcut as {_hotkey_in(wrote)}, and the "
            f"{len(config.SETTINGS_KEYS) - 1} keys the operator never touched with it"
        )

        # The old combination, first: a panel the new one had opened would be in
        # the way of asking anything about the old.
        panel.park_in_the_middle(machine)
        panel.press_the_chord(
            machine, config.HOTKEY_KEY_CODE,
            f"{config.THE_HOTKEY}, the combination that was replaced", config.HOTKEY_MODIFIERS,
        )
        machine.sleep(config.NOTHING_HAPPENS_SECONDS)
        old = story.take(f"{config.THE_HOTKEY}, the combination that was replaced")
        machine.screenshot(check_dir, "after the combination that was replaced")
        expect(
            panel.phases(old) == [],
            f"{config.THE_HOTKEY} still moved the panel {panel.phases(old)} after the shortcut was changed "
            f"to {config.THE_NEW_HOTKEY}: the combination the operator gave up is still taken out of every "
            f"other application's keyboard, and he cannot get it back without ending uDeck — {panel.short(old)}",
        )

        # And the new one, which is also what makes that silence worth anything.
        _press_the_new_chord(machine, story, check_dir, "in the uDeck it was chosen in")

        _end_uDeck(machine, story, lab)
        _a_uDeck_holding(machine, story, check_dir, config.THE_NEW_HOTKEY, "uDeck starting again")
        _press_the_new_chord(machine, story, check_dir, "after uDeck was restarted")
    finally:
        story.keep()


# --- What both do -------------------------------------------------------------------


def _prepare(machine, check_dir, lab, launch=True):
    """A lab build of uDeck installed and running, and its own messages being kept.

    The same preparation the panel checks make, and the same feed nobody serves:
    a lab build must not be able to update itself against anything real (Q41).

    It also settles what every sentence here rests on, which is that the machine
    has never been configured. uDeck writes no settings file until something is
    changed — measured 2026-09-25, missing after the install, after the first
    launch and after all five sections of the settings window had been walked —
    so the file these checks read afterwards holds the operator's own change and
    nothing else.

    **A file a neighbouring check left behind is taken away, not refused.**
    `--vm per-group` and `per-run` share a machine between checks, and the first
    of these two checks leaves a settings file on it, so refusing the machine
    made the second check of the group impossible in the two modes the README
    recommends for a group. It is removed instead, with uDeck already quit by
    the install above, and then read back to be sure it is gone: a machine that
    keeps the file is a machine that cannot answer, and that is still the lab's
    failure. **The lab never writes a value into that file** — the change is
    made by clicking the control in uDeck's own window, and this is the one
    thing done to the file from outside (`app.forget_settings`).
    """
    feed = updates.Feed(machine, lab.note)
    builder = lab.builder(feed.url, check_dir.name)
    build = builder.build(*VERSION)

    app.install(machine, build.zip, lab.note)
    there = app.installed_version(machine)
    if there != VERSION:
        raise LabError(
            "preparing the machine for the settings check",
            f"the lab installed {VERSION}, but the machine has {there}",
        )

    step = "making sure nothing has configured this machine before"
    already = app.settings(machine, step)
    if already is not None:
        lab.note(
            f"   {app.SETTINGS_FILE} was there before this check, holding {sorted(already)}; "
            "taking it away, so that what is read afterwards is this check's own change"
        )
        app.forget_settings(machine, step)
        left = app.settings(machine, step)
        if left is not None:
            raise LabError(
                step,
                f"{app.SETTINGS_FILE} is still there after the lab removed it, holding {sorted(left)} — "
                "what this check reads out of it afterwards would not be its own change",
            )

    # Before uDeck starts, so that it starts with the pointer away from the strip.
    # A machine shared between checks (`--vm per-group`, `--target here`) has the
    # pointer where the last check left it, which for the dwell is in the strip:
    # uDeck started there opens by the dwell before the check has begun, and the
    # check then reads that opening as its own (run 38213314297, panel.push:
    # `fired by dwell` 0.2 s after uDeck started). A fresh guest's pointer is
    # near the top-left corner, outside the strip, so on Tart nothing changes.
    panel.park_in_the_middle(machine)
    log = panel.GestureLog(machine, lab.note)
    log.keep("asking the guest to keep uDeck's own account of the panel")
    if launch:
        app.launch(machine)
        machine.screenshot(check_dir, "uDeck running")
    return log


def _a_uDeck_holding(machine, story, check_dir, wanted, label):
    """uDeck started inside the window on its log, and saying which shortcut it holds.

    The premise every check about the shortcut rests on, here on both sides of a
    restart: the combination uDeck says it took at launch is the one the file
    gave it, and `panel.expect_it_holds` is where that sentence lives.
    """
    app.launch(machine)
    machine.screenshot(check_dir, f"uDeck running: {label}")
    said = panel.answer(machine, story, label, panel.registered_hotkeys)
    panel.expect_it_holds(said, wanted)
    return said


def _end_uDeck(machine, story, lab):
    """uDeck ended, and the pointer parked before the next one starts.

    Half of the question these checks ask of the file, and the caller makes the
    other half by starting uDeck again — differently, because one of them has a
    line to read at that launch and the other has not.

    uDeck reads its settings once, in `DeckModel.init`, so a new process is what
    turns "the file says this" into "uDeck believes this". The machine is not
    restarted: what would be asked of a boot is the *system's* memory of uDeck,
    which is the login checks' subject, and it costs four minutes to ask.

    The pointer is parked before the new uDeck starts, for the reason every
    shortcut check parks it: one left in the strip opens the panel by the
    gesture within a fraction of a second of the launch.
    """
    app.quit_app(machine, "ending uDeck, so that the next one starts from the file")
    story.take("uDeck ending")
    panel.park_in_the_middle(machine)
    lab.note("   uDeck ended; what the next one starts with is what it saved")


def _interrupt_a_held_panel(machine, story, check_dir, lab, label):
    """The scene the retract switch decides, with the application it is interrupted by.

    Another application is put in front *before* the panel, and its window out of
    the way, so that the Finder this scene brings forward is really coming
    forward: `open -a` for the application that is already frontmost brings
    nothing forward at all, the workspace posts nothing, and uDeck would be read
    as ignoring a switch it was never told about (the trap
    `panel.a-switch-with-no-click` names).

    And uDeck having been told is checked here rather than assumed, both times
    this scene is made. Otherwise the half of this check that watches a panel
    stay would be satisfied by a machine where nothing happened at all.
    """
    panel.bring_forward_before_the_panel(machine, lab.note)
    said = panel.interrupt_a_held_panel(machine, story, check_dir, label)
    news = panel.news_of_another_application(said)
    lab.note(f"   uDeck's news of the switch{label}: {news or 'nothing'}")
    if not news:
        raise LabError(
            f"interrupting a held panel{label}",
            "the workspace never told uDeck that another application came forward, so nothing was asked "
            f"of '{config.THE_SWITCH}' either way: {panel.short(said)}",
        )
    return said


def _press_the_new_chord(machine, story, check_dir, label):
    """The combination the operator chose, pressed, and the panel it has to open.

    Ready to be typed into and not merely shown, which is what every check about
    the shortcut asks of it (`panel.OPENED_READY_TO_TYPE`): the hand that
    reached for a key is not going to reach for the mouse to promote a glance.
    """
    what = f"{config.THE_NEW_HOTKEY} {label}"
    panel.park_in_the_middle(machine)
    panel.press_the_chord(machine, config.HOTKEY_KEY_CODE, what, config.NEW_HOTKEY_MODIFIERS)
    said = panel.answer(machine, story, what, panel.opened_ready_to_type)
    machine.screenshot(check_dir, f"after {config.THE_NEW_HOTKEY} {label}")
    panel.expect_it_opened_ready_to_type(said, what)
    return said


def _what_uDeck_saved(machine, check_dir, lab, until):
    """uDeck's settings file once it says what was asked of it, and kept beside the report.

    Kept whatever it says: a check that failed on what uDeck wrote leaves the
    next person the file it wrote, and a check that passed leaves the evidence
    that it did.
    """
    step = f"waiting for uDeck to save the change to {app.SETTINGS_FILE}"
    app.wait_for_settings(machine, step, until)
    # Read once, kept and judged: a second read is a second answer, and the file
    # quoted in the report would not be the one the verdict was reached on.
    text = app.settings_text(machine, step)
    _keep(check_dir, "settings.json", text, lab)
    return app.read_settings(text, step)


def _nothing_reached_the_file(story, what):
    """Fail on a change that never reached the file, saying whether uDeck could not.

    Always raises. The absence of the file is the verdict — the operator's
    change is gone either way — but "uDeck did not save it" and "uDeck could not
    save it" send a person to two different places, and uDeck itself says which
    one it was: `could not save the settings: <error>` from `DeckModel.save`,
    written through `DeckLog.plugins` (`panel.could_not_save`). A home directory
    that is not writable and a control wired to nothing leave the same empty
    place where the file should be, so the line is quoted when it is there and
    its absence is said out loud when it is not.

    That line is in the `plugins` category rather than the panel's, which is why
    the window both checks read keeps all three (`panel.CATEGORIES`).
    """
    refused = "\n".join(panel.could_not_save(story.take("what uDeck said while it was supposed to be saving")))
    said = (
        f" — and uDeck said it could not: {panel.short(refused)}"
        if refused
        else " — and uDeck never said it could not save, so nothing even tried to write it"
    )
    raise CheckFailed(what + said)


def _expect_the_rest_is_still_there(wrote, after):
    """Everything the operator did not touch, still in the file he changed one thing in.

    A check that read back only the key it changed is green over a uDeck that
    saves that key and drops the rest, and dropping the rest is the quietest
    failure this file has: what a settings file does not say is read back as the
    shipped default (`AppSettings.init(from:)` decodes every key with
    `decodeIfPresent`), so the operator's density, his theme and his panel sizes
    would come back as uDeck's own at the next launch with nothing anywhere
    saying they had gone. `config.SETTINGS_KEYS` is every key uDeck's encoder
    writes and `config.SETTINGS_AT_REST` a few of them read back, because a key
    that is there holding something else is the same loss as a key that is gone.
    """
    missing = [key for key in config.SETTINGS_KEYS if key not in wrote]
    expect(
        not missing,
        f"{app.SETTINGS_FILE} has no {', '.join(missing)} in it after {after} in uDeck's own window: "
        f"uDeck wrote the one setting the operator changed and lost {len(missing)} of the keys he never "
        "touched — and a key this file does not hold is read back at the next launch as whatever uDeck "
        f"ships, so each one is a setting silently reset. What it does hold: {sorted(wrote)}",
    )
    changed = {
        key: wrote.get(key) for key, value in config.SETTINGS_AT_REST.items() if wrote.get(key) != value
    }
    expect(
        not changed,
        f"{app.SETTINGS_FILE} says {changed} after {after} in uDeck's own window, where uDeck ships "
        f"{ {key: config.SETTINGS_AT_REST[key] for key in changed} }: one control was clicked and a "
        "setting nobody touched moved with it",
    )


def _says(saved):
    """What the settings file says about the switch, or None when it says nothing.

    None is its own answer: every key in that file is written by the encoder
    whenever uDeck saves at all (measured 2026-09-25, thirteen keys and 1935
    bytes after one click), so a file with no `collapseOnAppSwitch` in it is not
    a file uDeck wrote for this change.
    """
    return None if saved is None else saved.get(config.THE_SWITCH)


def _the_field_after(machine, recording, step):
    """The shortcut field once it has stopped reading what it read while recording,
    or as it still reads after `config.UI_CHANGE_SECONDS` — `None` if it is gone."""
    deadline = machine.clock() + config.UI_CHANGE_SECONDS
    while True:
        _, field = ui.opening_controls(ui.tree(machine, step), step)
        if field is None or field.value != recording.value or machine.clock() >= deadline:
            return field
        machine.sleep(1)


def _hotkey_in(saved):
    """What the settings file says the shortcut is, spelled as uDeck spells it.

    `HotKeyBinding.displayName` reads the modifiers in macOS's order and then
    the key, and the file keeps them as an unordered set — so the order is put
    back from `config.HOTKEY_MODIFIER_ORDER`, which is that same order, rather
    than from however the encoder happened to write them out.
    """
    binding = (saved or {}).get("hotkey")
    if not isinstance(binding, dict):
        return "(no shortcut in the file)"
    symbols = dict(zip(config.HOTKEY_MODIFIER_ORDER, ("⌃", "⌥", "⇧", "⌘")))
    named = sorted(
        (name for name in binding.get("modifiers", []) if name in symbols),
        key=config.HOTKEY_MODIFIER_ORDER.index,
    )
    return "".join(symbols[name] for name in named) + str(binding.get("key", "")).upper()


def _keep(check_dir, name, text, lab):
    """Evidence beside the report, which nothing here may fail on."""
    try:
        (check_dir / name).write_text(text)
    except OSError as error:
        lab.note(f"   {name} could not be written to {check_dir}: {error}")


# The sections of the settings window, in the sidebar's order (`SettingsView.Section`).
SECTIONS = ("general", "opening", "look", "sounds", "plugins", "about")

# How far the sidebar's first row may move between two sections before the
# window's content is said to have moved: a point of rounding either way.
SAME_PLACE_POINTS = 2


def check_every_pane_starts_under_the_title_bar(machine, check_dir, lab):
    """At the window's own size, every section's pane — and the sidebar beside it — starts under the title bar.

    The operator's screenshot of 0.8.12 (2026-11-19, Settings reopened on Plugins after the update): the whole window's
    content sat 68 pt too high — the sidebar's General row and the pane's title under the title bar, the Plugins tabs
    cut by it. The lab measured the same at the window's own size (labx/s4-v0: the General row 56 pt below the window's
    top on General, -12 on Plugins), and its gallery never showed it, because it made the window larger first and a
    larger window laid the pane out right. So the window is left as uDeck opens it, and each section is chosen from the
    sidebar in turn: the sidebar's General row has to be where it was on General, within `SAME_PLACE_POINTS`, and under
    the top of the window's content — its hosting view, under the title bar — and as far from its left; on Plugins, its
    first tab under that top too. Then Look's Fine tuning and By panel state, the same; then the window is made larger
    and smaller again, and Plugins read once more.

    **Red for**: a pane whose layout pushes the window's content under the title bar (0.8.12's Plugins), at the size
    the window opens at or after a resize.
    """
    step = "opening Settings at its own size"
    _prepare(machine, check_dir, lab)
    ui.open_settings_and_wait(machine, step)
    ui.wait_for(machine, "section.general", f"{step}: the sidebar")

    def where(label):
        """The window's content top, the General row's top and, on Plugins, the first tab's: each from the window's top, in points."""
        machine.sleep(config.SETTLE_SECONDS)
        found = ui.walk(machine, f"reading Settings on {label}")
        window = found[0].frame if found and found[0].frame else None
        hosting = next((e for e in found if e.subrole == "AXHostingView" and e.frame), None)
        general = ax.first_with(found, "section.general")
        tab = ax.first_with(found, "plugins.tab.installed")
        if window is None or hosting is None or general is None or general.frame is None:
            raise LabError(f"reading Settings on {label}", "the walk has no window frame, hosting view or General row: "
                                                            f"{', '.join(ax.identifiers(found)) or 'nothing'}")
        top = lambda element: None if element is None or element.frame is None else round(element.frame[1] - window[1])
        at = {"content": top(hosting), "general": top(general), "tab": top(tab), "left": round(general.frame[0] - window[0])}
        lab.note(f"   {label}: window {window}, from its top: content {at['content']}, General row {at['general']}, "
                 f"first tab {at['tab']}; General row {at['left']} pt from its left")
        (check_dir / f"walk-{label.replace(' ', '-')}.txt").write_text(ax.dump(found))
        return at

    first = where("general")
    machine.screenshot(check_dir, "Settings on General at its own size")
    expect(first["general"] >= first["content"],
           f"on General, at the window's own size, the sidebar's General row is {first['general']} pt from the window's "
           f"top, above its content's top at {first['content']}: under the title bar")
    for section in SECTIONS[1:]:
        ui.click(machine, f"section.{section}", f"choosing {section}")
        if section == "plugins":
            ui.wait_for_plugins_pane(machine, "waiting for the Plugins pane", seconds=config.UI_CHANGE_SECONDS)
        at = where(section)
        machine.screenshot(check_dir, f"Settings on {section} at its own size")
        expect(abs(at["general"] - first["general"]) <= SAME_PLACE_POINTS
               and abs(at["left"] - first["left"]) <= SAME_PLACE_POINTS,
               f"on {section}, at the window's own size, the sidebar's General row is {at['general']} pt from the "
               f"window's top and {at['left']} from its left, and {first['general']} and {first['left']} on General: "
               "the window's content moved with the pane")
        if section == "plugins":
            expect(at["tab"] is not None and at["tab"] >= at["content"],
                   f"on Plugins, at the window's own size, its first tab is {at['tab']} pt from the window's top, "
                   f"above the content's top at {at['content']}: cut by the title bar")

    # Look's two pages behind its rows: By panel state set the variant tabs, the style menu and Save style… in one
    # line wider than its column, and the window's content moved 25 pt left with them (the lab's gallery,
    # 2026-11-20).
    ui.click(machine, "section.look", "choosing Look again")
    for page in ("look.fineTuning", "look.byState"):
        ui.click(machine, page, f"opening {page}")
        at = where(page)
        machine.screenshot(check_dir, f"Settings on {page} at its own size")
        expect(abs(at["general"] - first["general"]) <= SAME_PLACE_POINTS
               and abs(at["left"] - first["left"]) <= SAME_PLACE_POINTS,
               f"on {page}, at the window's own size, the sidebar's General row is {at['general']} pt from the "
               f"window's top and {at['left']} from its left, and {first['general']} and {first['left']} on General: "
               "the window's content moved with the page")
        ui.click(machine, "look.back", f"back from {page}")

    # Plugins again, larger and back to its own size: a layout a resize puts right is not a layout that is right.
    ui.click(machine, "section.plugins", "choosing Plugins again")
    ui.wait_for_plugins_pane(machine, "waiting for the Plugins pane again", seconds=config.UI_CHANGE_SECONDS)
    frame = ui.place_settings(machine, "making Settings larger", frame=(60, 40, 1300, 900))
    ui.place_settings(machine, "making Settings its own size again", frame=(frame.x, frame.y, 980, 652))
    again = where("plugins after a resize")
    expect(abs(again["general"] - first["general"]) <= SAME_PLACE_POINTS
           and again["tab"] is not None and again["tab"] >= again["content"],
           f"on Plugins, after the window was made larger and its own size again, the General row is {again['general']} "
           f"pt from its top (on General {first['general']}) and the first tab {again['tab']} (content {again['content']})")
    lab.note(f"   every section starts under the title bar, the General row {first['general']} pt from the window's top")


def check_opened_from_the_panel_in_front(machine, check_dir, lab):
    """The panel's gear opens Settings in front: uDeck the active application, its window on top and focused.

    The operator, 2026-11-18, on 0.8.7: «Когда я нажимаю на настройки, то настройки не становятся активным окном».
    The Finder is brought forward first (`panel.bring_forward`), so that there is an application to take the front
    from; the panel is opened with the hotkey and its gear pressed with the pointer. Then three answers, which have
    to agree within five seconds, since activation is not instant, and still agree two seconds later, since an
    application handed the keyboard back can come forward after Settings did:

    * System Events names uDeck in front — the application whose menus are in the menu bar;
    * the window server's top ordinary window is uDeck's, and has the settings window's frame (`ax.stack`);
    * the accessibility helper's uDeck is frontmost, with "uDeck Settings" its focused window.

    Any one alone was measured green on a uDeck the operator would call wrong (2026-11-18, a runner): with the gear
    closing the panel as an Escape does, uDeck was frontmost, focused and in the menu bar while the Finder's window
    lay over Settings (runs 44288279351, 44291798885); with the panel letting go of nothing, Settings was on top and
    focused while the menu bar was the Finder's (runs 44288772109, 44291812357).

    Then Settings is closed with its close button, and the Finder — where the keyboard was before the panel — has to
    be named in front within three seconds: uDeck hands the front to the Dock for a moment to take the menu bar, and
    the next in the system's own order could otherwise be the Dock, with the keyboard reaching nobody.

    **Red for**: Settings opened behind another application's window, or in front of it without uDeck becoming the
    active application; the panel left open over it; and the keyboard not back with the Finder once it closes.
    Not asked: whether a key typed reaches Settings — nothing in the General pane takes typing.
    """
    step = "opening Settings from the panel's gear"
    log = _prepare(machine, check_dir, lab)
    story = panel.Story(machine, log, check_dir, lab.note)
    try:
        panel.bring_forward(machine, config.THE_DESKTOP, f"putting the {config.THE_DESKTOP} in front")
        panel.park_in_the_middle(machine)
        panel.press_the_chord(machine, config.HOTKEY_KEY_CODE, "opening the panel")
        gear = ui.wait_for(machine, "panel.settings", "waiting for the panel's gear", ui.PANEL)
        story.take("opening the panel")
        pid = sorted(app.running_pids(machine, "asking for uDeck's pid"))
        machine.click(*gear.middle, "pressing the panel's gear")
        deadline = machine.clock() + 5
        seen = _in_front(machine, pid, step)
        while not _all_in_front(seen) and machine.clock() < deadline:
            machine.sleep(0.5)
            seen = _in_front(machine, pid, step)
        first = seen
        machine.sleep(2)
        later = _in_front(machine, pid, step)
        gear_story = story.take("pressing the panel's gear")
        machine.screenshot(check_dir, "Settings opened from the gear")
        lab.note(f"   within five seconds {_said(first)}; two seconds later {_said(later)}")
        expect("-> collapsed on closeRequested" in gear_story,
               f"the panel did not close when its gear was pressed: {panel.short(gear_story)}")
        expect(first["settings"] is not None, f"the gear opened no settings window: {_said(first)}")
        expect(_all_in_front(first), f"Settings opened from the panel's gear is not in front within five seconds: "
                                     f"{_said(first)}")
        expect(_all_in_front(later), f"Settings opened from the panel's gear was in front and is not two seconds "
                                     f"later: {_said(later)}")

        close = next((w for w in ui.walk(machine, "finding Settings' close button", depth=1)
                      if w.subrole == "AXCloseButton" and w.frame), None)
        expect(close is not None, "Settings has no close button to press")
        x, y, width, height = close.frame
        machine.click(int(x + width / 2), int(y + height / 2), "closing Settings with its close button")
        deadline = machine.clock() + 3
        front = probes.frontmost(machine, "asking who is in front once Settings closed")
        while front != config.THE_DESKTOP and machine.clock() < deadline:
            machine.sleep(0.5)
            front = probes.frontmost(machine, "asking who is in front once Settings closed")
        story.take("closing Settings")
        machine.screenshot(check_dir, "Settings closed")
        expect(front == config.THE_DESKTOP,
               f"Settings closed and System Events names {front!r} in front, not the {config.THE_DESKTOP} the panel "
               "took the keyboard from")
        lab.note(f"   Settings opened from the gear in front, and closed back to the {config.THE_DESKTOP}")
    finally:
        story.keep()


def _in_front(machine, pid, step):
    """The three answers about who is in front, and the settings window's frame if it is open."""
    windows = ax.ask(machine, ["windows", ui.PROCESS], step).get("windows") or []
    settings = next((w.get("frame") for w in windows if w.get("title") == ui.SETTINGS_WINDOW), None)
    focused = ax.ask(machine, ["focused", ui.PROCESS], step) if settings is not None else {}
    return {
        "settings": settings,
        "pid": pid,
        "system": probes.frontmost(machine, step),
        "stack": ax.stack(machine, step)[:4],
        "frontmost": focused.get("frontmost"),
        "focused": focused.get("focused"),
    }


def _all_in_front(seen):
    top = seen["stack"][0] if seen["stack"] else {}
    return (
        seen["settings"] is not None
        and seen["system"] == ui.PROCESS
        and [str(top.get("pid"))] == seen["pid"]
        and _same_frame(top.get("frame"), seen["settings"])
        and seen["frontmost"] == "true"
        and seen["focused"] == ui.SETTINGS_WINDOW
    )


def _same_frame(one, other, slack=2):
    return (isinstance(one, list) and isinstance(other, list) and len(one) == len(other) == 4
            and all(abs(a - b) <= slack for a, b in zip(one, other)))


def _said(seen):
    stack = [f"{w.get('owner')} {w.get('frame')}" for w in seen["stack"]]
    return (
        f"System Events names {seen['system']!r} in front, the window stack from the top is {stack}, "
        f"Settings at {seen['settings']}, uDeck says frontmost {seen['frontmost']!r} with {seen['focused']!r} focused"
    )
