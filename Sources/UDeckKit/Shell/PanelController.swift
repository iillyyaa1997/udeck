import AppKit
import CoreGraphics
import SwiftUI
import OSLog
import UDeckCore

/// Owns the window, and everything about when it is and is not on screen.
///
/// This is the part of uDeck with no reference implementation to lean on, and
/// the part a macOS release is most likely to disturb. Everything it decides is
/// delegated to `UDeckCore` — the geometry, the gesture, the state machine —
/// so that what lives here is only the plumbing between AppKit and those
/// decisions, and the decisions themselves stay testable.
@MainActor
public final class PanelController {
    public private(set) var state = PanelState()

    /// What the content is allowed to see and ask for.
    public let shell = ShellState()

    private let panel: DeckPanel
    private let screens: ScreenObserver
    private let pointer: PointerMonitor
    private var recognizer = HoverGestureRecognizer()

    /// Builds the content for a shell. Kept because there is one of these per
    /// screen now, and the ones for the other screens are made as displays come
    /// and go rather than once at startup.
    private let makeContent: (ShellState) -> AnyView

    /// The island on every screen the panel is not currently on, by screen id.
    ///
    /// The panel is one window and lives where the gesture last fired. Without
    /// these, opening it on the laptop took the island off the game on the
    /// other display — which is the one place it was actually wanted.
    private var islands: [String: IslandWindow] = [:]


    /// The keyboard way in. Owned here rather than by the app delegate so that
    /// it is re-registered by the same `settingsChanged()` that everything else
    /// goes through — a shortcut you have to remember to re-apply is a shortcut
    /// that stops matching the settings screen.
    private let hotKeys = HotKeyMonitor()

    /// Settings' shortcut field is recording, and the shortcut is let go
    /// meanwhile: a combination registered with the window server never reaches
    /// the window as a key press, so the field could not record the one it
    /// already is — pressing it would open the panel instead.
    private var hotKeyHeld = false

    /// Told whether the system refused the shortcut, each time one is handed to
    /// it, so Settings can say so beside the field.
    public var onHotKeyRefused: ((Bool) -> Void)?

    /// Set by `stop`: nothing hands the shortcut back to the system after it,
    /// not even Settings letting go of a recording as its window goes.
    private var stopped = false

    /// The operator's settings, read live rather than copied.
    ///
    /// This used to be a copy taken at initialisation, refreshed by an
    /// `update(settings:)` method that nothing ever called — so the whole
    /// "Opening" pane was written to disk, shown as changed, and had no effect
    /// until the next launch, while two controls in the same window did work.
    /// A wiring that is easy to forget is a wiring that will be forgotten;
    /// reading through a closure removes the thing to forget. Only the poll
    /// timer's own interval still needs to be told, and forgetting *that*
    /// degrades to one stale timer rather than to half a settings screen.
    private let readSettings: () -> AppSettings

    private var settings: AppSettings { readSettings() }

    /// The screen the panel is currently attached to.
    private var attachedScreenID: String?

    /// The screen the window was last placed on.
    private var placedScreenID: String?

    /// The phase the panel's rectangle currently describes, so that a window
    /// change can restate it in the new window's coordinates before anything
    /// animates.
    private var lastAppliedPhase: PanelPhase = .collapsed
    /// The last of `.open` and `.fullscreen` the panel was in: the size the
    /// workspace is kept laid out at while the panel is away
    /// (`ShellState.workspaceSize`).
    private var workspacePhase: PanelPhase = .open


    /// Identifies the most recent transition, so a settle scheduled for one is
    /// dropped when another starts before it fires.
    private var settleToken = 0

    /// Whether the cursor has left the peek, and for how long. The rule itself
    /// lives in `UDeckCore`; what is left here is the timer that asks it again
    /// when the cursor has stopped moving and no further sample will arrive.
    private var peekExit = PeekExitTracker()

    private var tokens: [NotificationToken] = []
    private var keyMonitor: Any?
    private var outsideClickMonitor: Any?
    private var insideClickMonitor: Any?
    /// What the panel was as the button last went down on it: a peek's click
    /// opens it there, and is no click on the open panel once let go.
    private var phasePressedIn: PanelPhase?
    private var exitTimer: Timer?

    /// When the panel last came out of `collapsed`, on the uptime clock.
    ///
    /// A click from before it is about something else, and
    /// `ApplicationSwitch` asks whether the last click came after this.
    private var shownAt: TimeInterval?
    /// Whether the cursor has been on the panel since it last showed: a held
    /// panel the shortcut opened with the cursor elsewhere does not go for a
    /// cursor that never came.
    private var pointerHasBeenOnThePanel = false

    /// The youngest click uDeck has heard itself — by its local monitor, its
    /// global one, or one of its own menus letting go — dated by when the
    /// button went down.
    ///
    /// What `ApplicationSwitch` compares the system's last click against: a
    /// click uDeck has heard has been answered already, and the news of another
    /// application coming forward is the news of a click only when that click
    /// is younger than this.
    private var lastHeard = ApplicationSwitch.LastHeard()

    /// Keeps the dwell alive while the cursor is not moving.
    private var armingTimer: Timer?

    /// When the gesture last fired, until the panel came to rest.
    private var revealStarted: TimeInterval?
    /// How long the main thread was held between two ticks, while revealing.
    private let mainThreadStalls = StallMeter()

    /// The slow look at where the cursor actually is; see
    /// `GestureTuning.pointerPollInterval`.
    private var pointerPollTimer: Timer?

    /// The last idle reason logged, so a gate that blocks thousands of samples
    /// is recorded once rather than thousands of times.
    private var lastIdleReason: GestureOutcome.IdleReason?

    /// First-responder types already logged, so the record is written once per
    /// kind rather than once per keystroke. See `isEditingText()` for why this
    /// is worth knowing at all.
    private var loggedResponderTypes: Set<String> = []

    /// How finely the dwell is measured while the pointer is not moving.
    ///
    /// Not a setting: it is the resolution of a measurement, not a preference.
    /// It only has to be small enough that the granularity is invisible against
    /// the shortest dwell anyone would configure — 30 ms against a dwell of
    /// 80 ms and up is under half a frame.
    private static let armingTickInterval: TimeInterval = 0.03

    /// A timer that keeps running while a modal loop is up.
    ///
    /// `Timer.scheduledTimer` schedules in the default run-loop mode only, so
    /// every timer here stopped the moment a confirmation alert appeared — the
    /// pointer poll, the dwell tick and the peek-exit grace all froze until the
    /// operator answered it, and the panel simply stopped responding to the
    /// cursor.
    private static func commonModeTimer(
        every interval: TimeInterval,
        repeats: Bool,
        _ block: @escaping @Sendable (Timer) -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats, block: block)
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    /// The application that was in front when uDeck took focus, so it can be
    /// put back afterwards.
    private var applicationToRestore: NSRunningApplication?

    /// True when uDeck had to activate itself for the panel to receive
    /// keystrokes. Recorded so the panel only ever gives focus back when it
    /// actually took it.
    private(set) var didActivateForKeyboard = false

    /// The application from before, waiting to come back after a click past the
    /// panel that uDeck heard before any news of where it went — unless another
    /// application comes forward first, and not while something the click opened
    /// is still on screen (`KeyboardHandback.afterTheClick`).
    private var pendingHandback: PendingHandback?
    /// What `releaseKeyboard` found when the panel closed for a window of
    /// uDeck's own: read once by `closeForAWindowOfUDeck`.
    private var handover: SettingsHandover?

    /// The windows on screen when uDeck last took the keyboard, by number: what
    /// was there before any click that closes the panel
    /// (`KeyboardHandback.HeardClick.before`).
    private var windowsBeforeAnyClick: Set<UInt32>?

    private struct PendingHandback {
        let application: NSRunningApplication
        let click: KeyboardHandback.HeardClick
        /// When uDeck let go, on the uptime clock.
        let since: TimeInterval
        /// The next reading of the windows on screen.
        var timer: Timer
        /// What the click opened at the last reading, by number — so that the
        /// log says when that changes, not at every reading.
        var opened: [UInt32] = []
        /// Whether any reading has found something the click opened.
        var openedBefore = false
    }

    /// Where the windows on screen are read from (`WindowsOnScreen`).
    var readWindowsOnScreen: () -> [KeyboardHandback.Window] = WindowsOnScreen.read

    /// How far the notch's ears reach now (`DeckModel.notchEars`).
    public var notchEars: () -> CGFloat = { 0 }

    /// Told to whoever needs to react — the model stops polling when nobody is
    /// looking, and refreshes everything when somebody is.
    public var onPhaseChange: ((PanelPhase) -> Void)?

    public init(
        settings: @escaping () -> AppSettings,
        screens: ScreenObserver,
        content: @escaping (ShellState) -> AnyView
    ) {
        self.readSettings = settings
        self.screens = screens
        self.pointer = PointerMonitor(screens: screens)
        self.makeContent = content

        panel = DeckPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200))
        let hosting = PanelHostingView(rootView: content(shell))
        hosting.autoresizingMask = [.width, .height]
        // The controller sets the window's frame itself. Left to its default,
        // the hosting view also worked out the window's smallest and largest
        // size from the content on every update and set the frame for it —
        // a tenth of the main thread's work while the panel opened, in a
        // sample of eight reveals in the lab (11-28).
        hosting.sizingOptions = []
        panel.contentView = hosting

        shell.onInteract = { [weak self] in self?.noteInteraction() }
        shell.onEmptySpace = { [weak self] in self?.clickedEmptySpace() }
        shell.onToggleFullscreen = { [weak self] in self?.toggleFullscreen() }
        shell.onCollapse = { [weak self] in self?.close() }
        shell.onResize = { [weak self] handle, translation, ended in self?.resize(handle, by: translation, ended: ended) }
        shell.onResetSize = { [weak self] in self?.resetOpenSize() }
        shell.onTabShown = { [weak self] in self?.tabShown() }
        shell.onPeekMeasured = { [weak self] height in
            guard let self, abs(height - peekNeeds) > 1 else { return }
            peekNeeds = height
            if state.phase == .peek { applyPhase(animated: true) }
        }
    }

    public func start() {
        stopped = false
        hotKeys.onFire = { [weak self] in self?.toggleFromKeyboard() }
        applyHotKey()

        pointer.fullscreenCheckInterval = settings.gesture.fullscreenCheckInterval
        pointer.onMove = { [weak self] sample, environment in
            self?.handlePointer(sample, environment: environment)
        }
        pointer.start()

        screens.onChange = { [weak self] in self?.handleScreenChange() }

        tokens.append(NotificationToken(
            center: NSWorkspace.shared.notificationCenter,
            name: NSWorkspace.didActivateApplicationNotification
        ) { [weak self] notification in
            // Only the process id crosses the boundary: a `Notification` carries
            // a `userInfo` dictionary that is not `Sendable`, and the id is the
            // only thing this needs.
            let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { self?.handleApplicationActivated(pid: pid) }
        })

        for name in [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
        ] {
            tokens.append(NotificationToken(center: .default, name: name) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.shell.applicationIsActive = NSApp.isActive
                }
            })
        }

        // Escape and ⌘W reach the panel only while it holds the keyboard, which
        // is exactly when they should mean "close this".
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let carried = MainThreadKeyEvent(event)
            let handled = MainActor.assumeIsolated { self?.handleKeyDown(carried.event) ?? false }
            return handled ? nil : event
        }

        // A click anywhere outside the panel dismisses it. Global monitors see
        // only other applications' events, which is precisely the set wanted
        // here — a click inside uDeck must never count as a click outside.
        //
        // Where the click was and when its button went down are taken from the
        // event, not from the moment the monitor is handed it: this monitor is
        // the messenger that arrives late — 11 to 321 ms after the button in the
        // lab on 2026-09-27 — and by then the pointer can be somewhere else.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            // A global monitor's event has no window, and its location is on
            // the screen, in the coordinates `NSEvent.mouseLocation` uses: the
            // two were the same in all six clicks past uDeck logged on
            // 2026-09-27, with the pointer standing still.
            let wentDown = event.timestamp
            let location = event.locationInWindow
            MainActor.assumeIsolated { self?.handleClickOutside(wentDown: wentDown, at: location) }
        }

        // And the clicks that are uDeck's own, which the global monitor never
        // sees. Nothing is done with them here but noting that they were heard:
        // the one that holds a peek open is an interaction the content reports
        // itself, and what matters about it here is that it is *not* news when
        // another application comes forward afterwards (`ApplicationSwitch`).
        // Measured on 2026-09-27 with this monitor noting nothing: that click
        // was taken for a click past the panel, and `panel.a-switch-with-no-click`
        // went red 2 times of 2 (.build/e2e/kept/20260927-184219Z). The same
        // buttons as the monitor outside, and the event goes on as it came.
        insideClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            let wentDown = event.timestamp
            let carried = MainThreadKeyEvent(event)
            MainActor.assumeIsolated {
                self?.noteClickHeard(wentDown: wentDown)
                self?.phasePressedIn = self?.state.phase
                self?.promoteOnAClick(carried.event)
            }
            return event
        }

        // And the clicks neither monitor sees: the ones made inside uDeck's own
        // menus — the context menu of a card or a tab, a picker in the settings
        // window. A menu tracks the pointer in a loop of its own, so a choice in
        // it reaches no monitor while the system counts it like any other
        // click, and a switch with no click afterwards took that choice for a
        // click past the panel: 3 times of 3 on 2026-09-27, a held panel thrown
        // away after "Rename" in its tab's menu (.build/e2e/kept/20260927-193950Z
        // and -194310Z, probe.tab-menu-1 to -3).
        //
        // Heard when the menu lets go, and dated by the click it let go on,
        // which is AppKit's current event at that moment: the choosing click
        // itself, carrying the very timestamp the system gave its last click,
        // in all four choices logged that day. It cannot be dated by the moment
        // the menu lets go — that came 345 to 448 ms after the click, in six
        // choices — for the reason `ApplicationSwitch.LastHeard` gives. Delivered on the posting thread, which is the main one, so
        // that the current event is still the menu's.
        tokens.append(NotificationToken(
            center: .default,
            name: NSMenu.didEndTrackingNotification,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteMenuLetGo() }
        })

        attachedScreenID = screens.screenUnderCursor?.id ?? screens.screens.first?.id
        // The content renders from `shell.phase`; without this it would start
        // out disagreeing with the window about which state it is in.
        shell.phase = state.phase
        pointer.panelVisible = state.phase.isVisible
        onPhaseChange?(state.phase)
        applyPhase(animated: false)
        panel.orderFrontRegardless()
        startPointerPoll()
    }

    private func startPointerPoll() {
        pointerPollTimer?.invalidate()
        pointerPollTimer = nil
        let interval = settings.gesture.pointerPollInterval
        guard interval > 0 else { return }
        pointerPollTimer = Self.commonModeTimer(every: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }

                // Whether the window should be taking clicks is asked on every
                // tick, whatever state the panel is in. Movement events answer
                // it too, and faster — but they are not the only way a cursor
                // arrives somewhere: another application can warp it, and then
                // the first thing to happen at the new position would be a
                // click against a stale answer.

                // The gesture itself is only worth evaluating while there is
                // something for it to do. A peek is watched because the cursor
                // can be moved away without producing any event this process
                // sees, and a peek that only noticed on the next movement would
                // sit there indefinitely.
                guard self.state.phase == .collapsed || self.state.phase == .peek else { return }
                self.handlePointer(
                    PointerSample(
                        location: NSEvent.mouseLocation,
                        delta: .zero,
                        timestamp: ProcessInfo.processInfo.systemUptime
                    ),
                    environment: self.pointer.currentEnvironment()
                )
            }
        }
    }

    public func stop() {
        stopped = true
        hotKeyHeld = false
        hotKeys.stop()
        pointer.stop()
        tokens.removeAll()
        exitTimer?.invalidate()
        armingTimer?.invalidate()
        pointerPollTimer?.invalidate()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let insideClickMonitor { NSEvent.removeMonitor(insideClickMonitor) }
        keyMonitor = nil
        outsideClickMonitor = nil
        insideClickMonitor = nil
        for island in islands.values { island.close() }
        islands.removeAll()
        panel.orderOut(nil)
    }

    /// Told when the operator changes something, so the timers that were
    /// created with an interval can be recreated with the new one. Everything
    /// else is already read live.
    public func settingsChanged() {
        applyHotKey()
        pointer.fullscreenCheckInterval = settings.gesture.fullscreenCheckInterval
        startPointerPoll()
        applyPhase(animated: false)
    }

    /// Lets the shortcut go while Settings records a new one, and takes the
    /// settings' shortcut back when it is done — the new one if a combination
    /// was recorded, which `settingsChanged` did not hand over while held, so
    /// the log says `registered` once, for the combination that was chosen.
    public func holdHotKey(_ held: Bool) {
        guard held != hotKeyHeld, !stopped else { return }
        hotKeyHeld = held
        if held {
            hotKeys.stop()
            DeckLog.panel.debug("hotkey let go while Settings records a new one")
        } else {
            applyHotKey()
        }
    }

    private func applyHotKey() {
        guard !hotKeyHeld, !stopped else { return }
        hotKeys.apply(settings.hotkey)
        onHotKeyRefused?(hotKeys.refusedBySystem)
    }

    /// Reveals the panel from anywhere — the menu-bar item, for instance.
    public func reveal() {
        apply(.revealRequested)
    }

    /// What the keyboard shortcut does: opens the panel ready to work in, and
    /// closes it again if it is already showing.
    ///
    /// Not the same as `reveal()`, which gives a peek — the glance the pointer
    /// gesture earns by the cursor being right there. Someone who reached for a
    /// shortcut has their hands on the keys and is not going to move the mouse
    /// over to promote a peek into a panel, so the reveal is promoted for them.
    /// The panel takes the keyboard as part of becoming held, so it is ready to
    /// be typed into.
    public func toggleFromKeyboard() {
        guard state.phase == .collapsed else {
            apply(.closeRequested)
            return
        }
        // Timed like the gesture's (`settleWindow`): the whole panel, cards and
        // all, is what the shortcut brings, and what is slow to arrive.
        revealStarted = ProcessInfo.processInfo.systemUptime
        mainThreadStalls.reset()
        mainThreadStalls.start()
        apply(.revealRequested)
        apply(.interacted)
    }

    /// The panel out and held, whatever it was: uDeck was started again by
    /// somebody who wants to see it, the pointer wherever it is.
    public func open() {
        if state.phase == .collapsed { toggleFromKeyboard() } else { apply(.interacted) }
    }

    /// What a restart into an update leaves of the panel: nothing unless it is
    /// out and held.
    public var place: PanelPlace? { PanelPlace(state.phase) }

    /// The panel out again as it was before a restart into an update.
    public func reopen(at place: PanelPlace) {
        open()
        if place.fullscreen, state.phase == .open { toggleFullscreen() }
    }

    public func toggleFullscreen() {
        apply(.toggleFullscreen)
    }

    public func close() {
        apply(.closeRequested)
    }

    /// Closes the panel for a window of uDeck's own that opens in its place —
    /// Settings: uDeck keeps the front and the keyboard for it, and the
    /// application from before is not brought back over it
    /// (`KeyboardHandback.Closing.forAWindowOfUDeck`). What it says is for
    /// that window: whether uDeck held the front, and where the keyboard was.
    ///
    /// A click past the panel may have closed it a moment ago — on the status
    /// item, or on a notification — and left the application from before
    /// waiting to come back once the click has answered: it would come back
    /// over Settings, so it waits no more, and Settings is where it is
    /// remembered instead.
    @discardableResult
    public func closeForAWindowOfUDeck() -> SettingsHandover {
        let waiting = pendingHandback?.application
        cancelPendingHandback()
        handover = nil
        apply(.closeRequested, closing: .forAWindowOfUDeck)
        defer { handover = nil }
        return handover ?? SettingsHandover(heldTheFront: false, cameFrom: waiting)
    }

    /// Called by the content when the operator interacts with it, which is what
    /// turns a glance into a working panel.
    public func noteInteraction() {
        apply(.interacted)
    }

    /// A click on the panel where it has neither a card nor a button: past the
    /// cards, as a click past the panel — or nothing, as the operator chose.
    /// One that put away an open menu, or beside a name being typed, is theirs.
    private func clickedEmptySpace() {
        guard state.phase == .open, phasePressedIn == .open, (settings.emptySpaceClick ?? .standard) == .closes, shell.tabRename == nil,
              !PopoverPresence.holds(at: ProcessInfo.processInfo.systemUptime), !SuggestionsPresence.isOpen
        else { return noteInteraction() }
        close()
    }

    /// A click on a peek is the first interaction, wherever on the panel it
    /// lands. The content's own tap on its background was the only one that
    /// promoted it, and a click that something in the panel took for its own
    /// — a card's title line, which drags; a conversation's text, which
    /// selects; a field — never reached it: the panel stayed a peek, and it
    /// took a second click, or a third (0.9.8, the operator's «иногда нужно
    /// несколько раз нажать»). Heard here, before any of them, it cannot be
    /// missed. A click in the margin round the panel is not on it.
    private func promoteOnAClick(_ event: NSEvent) {
        guard state.phase == .peek, event.window === panel, let geometry else { return }
        let point = panel.convertPoint(toScreen: event.locationInWindow)
        guard geometry.frame(for: .peek).contains(point) else { return }
        DeckLog.panel.debug("a click on the peek: it is held")
        apply(.interacted)
    }

    // MARK: - Geometry

    private var currentScreen: ScreenSnapshot? {
        if let attachedScreenID, let screen = screens.screen(withID: attachedScreenID) { return screen }
        return screens.screenUnderCursor ?? screens.screens.first
    }

    private var geometry: PanelGeometry? {
        currentScreen.map { geometry(for: $0) }
    }

    private func geometry(for screen: ScreenSnapshot) -> PanelGeometry {
        let chosen = liveOpenSize?.screen == screen.keptID ? liveOpenSize?.size
            : TabPanelSizes.size(in: settings.openPanelSizes, screen: screen.keptID, tab: tab())
        var geometry = PanelGeometry(screen: screen, tuning: settings.gesture, metrics: settings.panel, openSize: chosen)
        geometry.ears = notchEars()
        geometry.peekNeeds = peekNeeds
        return geometry
    }

    // MARK: - Size

    /// How tall what the peek shows is, as it was last measured.
    private var peekNeeds: CGFloat = 0

    /// Told when a size is chosen for the tab shown on a screen by dragging,
    /// or nil when a double click puts it back: the settings keep it (Q271 «1»).
    public var onOpenSizeChosen: ((String, PanelSize?) -> Void)?
    /// The tab shown, whose size the open panel takes (Q280).
    public var tab: () -> String? = { nil }

    /// The size while a handle is dragged, for the screen it is on: the
    /// panel follows it before the settings have it.
    private var liveOpenSize: (screen: String, size: PanelSize)?
    /// Where the drag began.
    private var resizeStart: CGSize?

    /// A handle dragged: the open panel follows, within what its screen
    /// allows; let go, the size is kept for that screen.
    private func resize(_ handle: PanelResize.Handle, by translation: CGSize, ended: Bool) {
        guard state.phase == .open, let geometry else { return }
        let start = resizeStart ?? geometry.openContentSize
        resizeStart = start
        let size = PanelResize.size(from: start, dragging: handle, by: translation, within: geometry.openLimits)
        liveOpenSize = (geometry.screen.keptID, PanelSize(size))
        shell.resizing = ended ? nil : size
        applyPhase(animated: false)
        guard ended else { return }
        resizeStart = nil
        // Let go past the edge — dragged to the limit — the pointer is off the
        // panel: the panel stays until it has been on it again, rather than
        // leave with the pointer it was only dragged by.
        pointerHasBeenOnThePanel = false
        DeckLog.panel.notice("panel resized on \(geometry.screen.id, privacy: .public) to \(PanelResize.label(size), privacy: .public)")
        onOpenSizeChosen?(geometry.screen.keptID, PanelSize(size))
        liveOpenSize = nil
    }

    /// Back to the size the screen gives the panel.
    private func resetOpenSize() {
        guard let geometry else { return }
        resizeStart = nil
        liveOpenSize = nil
        shell.resizing = nil
        DeckLog.panel.notice("panel size on \(geometry.screen.id, privacy: .public) back to the screen's")
        onOpenSizeChosen?(geometry.screen.keptID, nil)
        applyPhase(animated: true)
    }

    /// Another tab is shown while the panel is open: it takes that tab's size,
    /// its top and its middle where they were. A panel that is away takes it
    /// when it opens.
    private func tabShown() {
        guard state.phase == .open, resizeStart == nil, let geometry else { return }
        let now = shownFrame
        let next = geometry.frame(for: .open)
        guard abs(now.width - next.width) >= 1 || abs(now.height - next.height) >= 1 else { return }
        // A narrower panel may leave the pointer outside: it stays until the
        // pointer has been on it again.
        if !geometry.containsPointer(NSEvent.mouseLocation, in: geometry.keepAliveRegion(for: .open)) {
            pointerHasBeenOnThePanel = false
        }
        applyPhase(animated: true, leaving: now)
    }

    /// Where the panel is drawn on the screen now, its window being the panel or the stage it moves on.
    private var shownFrame: CGRect {
        let rect = shell.panelRect
        return CGRect(x: panel.frame.minX + rect.minX, y: panel.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    // MARK: - Pointer

    private func handlePointer(_ sample: PointerSample, environment: GestureEnvironment) {
        // The gesture is always evaluated against the screen the cursor is on,
        // not the one the panel is attached to. On a docked machine those are
        // usually different, and binding the trigger to the panel's screen would
        // make it unreachable.
        let screenUnderCursor = screens.screens.screen(containing: sample.location)
        let gestureGeometry = screenUnderCursor.map { geometry(for: $0) }

        // What is behind the panel decides half of which state it is in, and
        // the gesture has already worked it out for its own reasons.
        if shell.surroundingIsFullscreen != environment.frontmostIsFullscreen {
            shell.surroundingIsFullscreen = environment.frontmostIsFullscreen
        }

        let outcome = recognizer.handle(sample, geometry: gestureGeometry, environment: environment, tuning: settings.gesture)
        if case .idle(let reason) = outcome, reason != lastIdleReason {
            lastIdleReason = reason
            // Kept in the log (notice, not debug): once per change of reason,
            // it says why a hover did not open the panel — the operator's
            // «наводил много раз и не работало» (11-27) left no trace.
            DeckLog.gesture.notice("idle: \(reason.rawValue, privacy: .public)")
        }
        switch outcome {
        case .fire(let path):
            DeckLog.gesture.notice("fired by \(path.rawValue, privacy: .public) on \(screenUnderCursor?.name ?? "no screen", privacy: .public)")
            armingTimer?.invalidate()
            if let screenUnderCursor { attachedScreenID = screenUnderCursor.id }
            revealStarted = ProcessInfo.processInfo.systemUptime
            mainThreadStalls.reset()
            mainThreadStalls.start()
            apply(.revealRequested)
        case .arming:
            // A dwell is a measurement of time, but the recognizer only ever
            // hears about time when the pointer moves. A hand resting on a
            // trackpad produces no events at all, so without this the dwell
            // would never finish and the gesture would work only for people
            // whose mouse jitters.
            scheduleArmingTick()
        case .idle:
            armingTimer?.invalidate()
            armingTimer = nil
        }

        trackPeekExit(sample)
    }

    /// Brings the window down to the panel once nothing is moving. Until then
    /// it is the stage, which is bigger than what is drawn on it.
    private func scheduleWindowSettle(after delay: TimeInterval) {
        settleToken += 1
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.settleToken == token else { return }
            self.settleWindow()
        }
    }

    /// Makes the window exactly the panel, so every point in it is a point the
    /// panel draws on and everything outside belongs to whatever is behind it
    /// without uDeck having to decide anything.
    private func settleWindow() {
        // How long a reveal took, the gesture to the panel at rest, kept in the
        // log: the operator, 11-27, «шторка выпадает долго … юдек тормозит».
        if let started = revealStarted {
            revealStarted = nil
            let took = Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded())
            DeckLog.panel.notice("revealed in \(took) ms to rest, \(self.mainThreadStalls.summary(), privacy: .public)")
            mainThreadStalls.reset()
        }
        guard let geometry else { return }
        // Arriving is what the views are waiting to be told: two of their rules
        // — nothing is drawn under a real notch, and the island's mark is not
        // shown until the panel is actually away — hold at rest and not on the
        // way there. Set before the frame check, because a transition that ends
        // where the window already is has still ended.
        //
        // Faded rather than switched, because what it reveals is the island's
        // mark: appearing is the last thing the operator sees of a collapse, and
        // a mark that pops into existence reads as a second event after the one
        // he asked for.
        withAnimation(.easeOut(duration: settings.panel.contentRevealDuration)) {
            shell.isSettled = true
        }
        let frame = geometry.settledWindowFrame(for: state.phase)
        guard panel.frame != frame else { return }
        // The content is told where it will be *before* the window moves, so
        // that the first layout after the resize is already the right one. The
        // other order leaves one frame drawn with the panel in its old place
        // inside the new window, which is a visible jolt at the end of every
        // reveal.
        // Stated against the frame the window is about to have, not against the
        // one the phase would pick for itself. For a visible panel the two are
        // the same and this is the window's own origin; for the collapsed state,
        // whose window stays the size of the stage, it is the island's place
        // inside it.
        shell.panelRect = geometry.panelRect(for: state.phase, inWindow: frame)
        panel.setFrame(frame, display: true)
    }

    /// Gives every screen but the active one an island of its own, and takes
    /// away the ones for screens that are gone or have become active.
    private func syncIslands(activeScreenID: String) {
        let wanted = Set(screens.screens.map(\.id)).subtracting([activeScreenID])

        for id in islands.keys where !wanted.contains(id) {
            islands.removeValue(forKey: id)?.close()
        }
        for screen in screens.screens where wanted.contains(screen.id) {
            let island: IslandWindow
            if let existing = islands[screen.id] {
                island = existing
            } else {
                island = IslandWindow(content: makeContent)
                islands[screen.id] = island
            }
            island.place(using: geometry(for: screen))
        }
    }


    /// What a held panel does when the cursor leaves it: the operator's
    /// choice, or — chosen by nobody — the standard, which the lab sets to
    /// `stays` for the checks written before there was a choice
    /// (`HeldPanelLeaveDefault`).
    var heldLeave: HeldPanelLeave {
        settings.heldPanelLeave
            ?? UserDefaults.standard.string(forKey: "HeldPanelLeaveDefault").flatMap(HeldPanelLeave.init(rawValue:))
            ?? .standard
    }

    /// Whether the cursor leaving may close the panel now: the phase allows it
    /// (`PanelPhase.isDismissibleByPointer`), and for a held panel nothing is
    /// in the way — a menu or a dialog of uDeck's open, a button held down
    /// (a card dragged, text selected past the edge), or a cursor that has not
    /// been on the panel since it opened, as when the shortcut opened it with
    /// the cursor elsewhere.
    private var mayLeaveWithThePointer: Bool {
        guard state.phase.isDismissibleByPointer(heldLeave) else { return false }
        guard state.phase == .open else { return true }
        return pointerHasBeenOnThePanel && NSEvent.pressedMouseButtons == 0
            && NSApp.modalWindow == nil && !PopoverPresence.isOpen
    }

    /// A peek closes when the cursor has been away from the panel for a grace
    /// period — long enough that flicking past a corner does not count — and
    /// a held panel too, as the operator chose (`HeldPanelLeave`).
    private func trackPeekExit(_ sample: PointerSample) {
        guard let geometry else {
            peekExit.reset()
            return
        }
        let inside = geometry.containsPointer(
            sample.location, in: geometry.keepAliveRegion(for: state.phase)
        )
        if inside, state.phase.isVisible { pointerHasBeenOnThePanel = true }
        // The same question `PanelState` asks before it collapses on
        // `pointerLeft`, so that the rule cannot be broken in one layer and kept
        // in the other — which is exactly how the lab stayed green over half of
        // it (see `PanelPhase.isDismissibleByPointer`).
        switch peekExit.update(
            isPeeking: mayLeaveWithThePointer,
            isInsideRegion: inside,
            now: sample.timestamp,
            grace: settings.gesture.peekExitGrace
        ) {
        case .stay, .waiting:
            break
        case .leftJustNow:
            scheduleExitCheck()
        case .close:
            leave()
        }
    }

    /// The cursor left: the panel goes, and a held one gives the keyboard
    /// back to what the operator went back to.
    private func leave() {
        apply(.pointerLeft, closing: state.phase == .open ? .byThePointerLeaving : .atThePanel)
    }

    /// Feeds the recognizer a still sample, so a dwell can complete without the
    /// pointer moving.
    private func scheduleArmingTick() {
        guard armingTimer == nil else { return }
        armingTimer = Self.commonModeTimer(every: Self.armingTickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.state.phase == .collapsed else {
                    self.armingTimer?.invalidate()
                    self.armingTimer = nil
                    return
                }
                self.handlePointer(
                    PointerSample(
                        location: NSEvent.mouseLocation,
                        delta: .zero,
                        timestamp: ProcessInfo.processInfo.systemUptime
                    ),
                    environment: self.pointer.currentEnvironment()
                )
            }
        }
    }

    /// The cursor can stop moving while outside the panel, and a peek that only
    /// closed on the next movement would sit there indefinitely.
    private func scheduleExitCheck() {
        exitTimer?.invalidate()
        exitTimer = Self.commonModeTimer(
            every: settings.gesture.peekExitGrace, repeats: false
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.mayLeaveWithThePointer, self.peekExit.isTiming,
                      let geometry = self.geometry
                else { return }
                if geometry.isPastThePanel(NSEvent.mouseLocation, in: self.state.phase) {
                    self.leave()
                }
            }
        }
    }

    // MARK: - Events

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard panel.isKeyWindow, state.phase.isVisible else { return false }

        // Which class actually holds the keyboard decides whether the rule that
        // Escape must never discard typed text can work at all — it is reached
        // through an `NSText` cast, and SwiftUI is migrating text to its own
        // implementation. Recorded once per kind.
        let responder = String(describing: type(of: panel.firstResponder))
        if loggedResponderTypes.insert(responder).inserted {
            DeckLog.panel.debug("first responder while typing: \(responder, privacy: .public)")
        }

        let escape = 53
        let closeShortcut = event.modifierFlags.contains(.command)
            && event.charactersIgnoringModifiers?.lowercased() == "w"

        if Int(event.keyCode) == escape {
            // A rename in progress is what Escape means first, whether or not
            // anything has been typed into it yet. An empty field used to fall
            // through and collapse the whole panel — and the content's own
            // Escape handling can never run, because this monitor sees the key
            // before the window does.
            if shell.tabRename != nil {
                shell.tabRename = nil
                return true
            }
            // A menu open over the panel is what Escape closes, and only it:
            // passed on to the popover, which closes itself. It used to take
            // the whole panel away with it (the lab, 11-25, run 45536857973).
            if PopoverPresence.isOpen { return false }
            // A field's suggestions open: Escape closes them, and only them —
            // the field or the list's search takes it; with neither holding
            // the keyboard, they are closed here.
            if SuggestionsPresence.isOpen {
                if panel.firstResponder is NSText { return false }
                SuggestionsPresence.closeAll()
                return true
            }
            // Whether a field is holding text is the content's business; the
            // state machine only needs to be told, and it protects the text.
            apply(.escape(isEditingText: isEditingText()))
            return state.lastEventWasConsumedByField == false
        }
        if closeShortcut {
            apply(.closeRequested)
            return true
        }

        // Any other keystroke while merely peeking is a real interaction and
        // promotes the panel, so that what follows cannot be lost.
        if state.phase == .peek { apply(.interacted) }
        return false
    }

    /// True when a text field holds focus and has something in it.
    ///
    /// This is what makes the first Escape give up the field rather than the
    /// panel. Losing a half-typed answer to a stray key is the failure that
    /// would make the panel untrustworthy for the one job it exists for.
    private func isEditingText() -> Bool {
        // Logged because the shape of this is an open question: SwiftUI is
        // moving to its own text implementation, and if a focused field ever
        // stops being reachable as `NSText` this returns false and Escape
        // starts eating typed text instead of protecting it. The type is in the
        // diagnostics so a bug report can say what it actually was.
        guard let responder = panel.firstResponder as? NSText else {
            DeckLog.panel.debug(
                "escape with first responder \(String(describing: type(of: self.panel.firstResponder)), privacy: .public), which is not NSText"
            )
            return false
        }
        return !responder.string.isEmpty
    }

    private func handleClickOutside(wentDown: TimeInterval, at location: CGPoint) {
        // Heard before anything is decided about it, in the same call that
        // closes the panel when it is past it — so that the notification can
        // never find this click heard and the panel still open because of it.
        //
        // And heard at all because a click in the margin round the panel is
        // answered here too, by leaving the panel be. Measured on 2026-09-27 on
        // a restored panel, a click in that margin and then another application
        // brought forward with no click: with this line, a switch 3 times of 3
        // (.build/e2e/kept/20260927-165246Z, probe.margin); without it, the
        // margin click taken for a click past the panel 4 and 7 s after it,
        // 2 times of 2 (-183705Z). `panel.a-switch-after-a-click-in-the-margin`
        // holds it.
        noteClickHeard(wentDown: wentDown)
        guard state.phase.isVisible else { return }
        // A click on a window of uDeck's own — a card's menu open in its
        // popover, the folder dialog a plugin asked for — is not past the
        // panel, though it lies outside it: it closed the panel on the
        // choice itself (0.9.4, the log of 2026-11-23 01:08:12, a new
        // conversation chosen in the Agents card's menu).
        if NSApp.modalWindow != nil || PopoverPresence.holds(at: wentDown)
            || Self.landsOnAnOwnWindow(location, besides: panel) {
            DeckLog.panel.debug("a click on a window of uDeck's own past the panel — a popover, a dialog — so it stays")
            return
        }
        // Where the click was, not where the pointer is now.
        guard isPastThePanel(location) else {
            DeckLog.panel.debug("a click outside uDeck but not past the panel, so it stays")
            return
        }
        // Said, so that the keyboard is not handed back over whatever the click
        // chose: this road often arrives before the workspace's news of it, while
        // uDeck still reads as in front, and the handback waits for that news —
        // and, where the click landed, for whatever it opened to go
        // (`KeyboardHandback`).
        apply(.closeRequested, closing: .byAClickHeard, clickAt: location)
    }

    /// Whether `location`, on the screen, is on one of uDeck's own windows
    /// other than the panel's: a popover, a dialog.
    static func landsOnAnOwnWindow(_ location: CGPoint, besides panel: NSWindow?) -> Bool {
        NSApp.windows.contains { candidate in
            candidate !== panel && candidate.isVisible && !candidate.ignoresMouseEvents
                && candidate.frame.contains(location)
        }
    }

    /// Whether the pointer is past the panel — the question itself is
    /// `PanelGeometry.isPastThePanel`, and this only reads where the pointer is.
    ///
    /// Without geometry there is no region and therefore nothing the pointer
    /// can be past, so this answers false, and the two messengers take that
    /// differently. For the click monitor it means the panel stays as it is,
    /// which is what the monitor did before this had a name. For the
    /// notification it means the activation is *not* a click past the panel, so
    /// it is read as a switch — `otherAppActivated` — and the panel collapses
    /// as interrupted rather than staying put.
    private func pointerIsPastThePanel() -> Bool {
        isPastThePanel(NSEvent.mouseLocation)
    }

    private func isPastThePanel(_ location: CGPoint) -> Bool {
        geometry?.isPastThePanel(location, in: state.phase) ?? false
    }

    /// A click uDeck has heard, by when its button went down — never by now,
    /// which can be long after (`ApplicationSwitch.LastHeard`).
    private func noteClickHeard(wentDown: TimeInterval) {
        lastHeard.heard(wentDown: wentDown, handedOverAt: ProcessInfo.processInfo.systemUptime)
    }

    /// One of uDeck's menus let go of the pointer. If it let go on a click,
    /// that click was the menu's — heard, and answered by whatever the menu did.
    ///
    /// Only a click. A menu that is dismissed by a click past it lets go on
    /// something else — an event of AppKit's own, not a click — and that click
    /// goes on to whatever it landed on: the Finder came forward and the panel
    /// closed as dismissed, which is the operator's rule for a click past the
    /// panel, menu or no menu. Measured on 2026-09-27, 2 times of 2 before
    /// uDeck heard its menus and 2 of 2 after
    /// (.build/e2e/kept/20260927-194310Z and -202257Z, probe.tab-menu-outside).
    private func noteMenuLetGo() {
        guard let event = NSApp.currentEvent,
              [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        else {
            DeckLog.panel.debug("a menu let go on something other than a click in it")
            return
        }
        noteClickHeard(wentDown: event.timestamp)
        let ago = Self.milliseconds(ProcessInfo.processInfo.systemUptime - event.timestamp)
        DeckLog.panel.debug("a menu let go on a click in it \(ago, privacy: .public) ms ago, and uDeck counts that click as heard")
    }

    private func handleApplicationActivated(pid: pid_t?) {
        guard let pid else { return }

        // Whoever came forward, the click uDeck let go on chose it, and nothing
        // is brought back over it — uDeck itself included, coming forward for a
        // panel shown again.
        if let pending = pendingHandback {
            cancelPendingHandback()
            let after = Self.milliseconds(ProcessInfo.processInfo.systemUptime - pending.since)
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
            DeckLog.panel.debug(
                "\(name, privacy: .public) came forward \(after, privacy: .public) ms after uDeck let go on a click past the panel, so \(pending.application.localizedName ?? "nothing", privacy: .public) is not brought back"
            )
        }

        // uDeck activating itself must not collapse uDeck. Without this the
        // panel would retract the instant it took focus to accept a keystroke —
        // the one behaviour that would make it useless to type in.
        guard pid != ProcessInfo.processInfo.processIdentifier else { return }

        // Whether this is a switch or the operator clicking past the panel is a
        // decision, so it is made in `UDeckCore`, and what is left here is
        // reading the machine when it asks. How long ago a button went down is
        // asked of the event source rather than remembered from uDeck's own
        // click monitor, and that is the whole point: the monitor's callback is
        // the message that arrives *second* (see `ApplicationSwitch`), so
        // waiting for it is what made the same click mean two different things.
        let verdict = ApplicationSwitch.verdict(in: state.phase) {
            // uDeck's own two marks are turned into ages first, and the system
            // is asked after, so that one click read both ways can only come
            // out older from the system — "heard", never "news"
            // (`ApplicationSwitch.Verdict.Evidence.clickIsUnheard`). A panel on
            // screen always has `shownAt`; without it the panel is taken to
            // have shown this instant, which no click can come after.
            let now = ProcessInfo.processInfo.systemUptime
            let shown = shownAt.map { now - $0 } ?? 0
            let heard = lastHeard.age(at: now)
            let click = ApplicationSwitch.secondsSinceLastClick {
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
            }
            return ApplicationSwitch.Verdict.Evidence(
                secondsSinceLastClick: click,
                secondsSinceShown: shown,
                secondsSinceLastClickHeard: heard,
                pointerIsPastThePanel: pointerIsPastThePanel()
            )
        }

        // Both outcomes are written down, with every reading they were decided
        // from. Only the dismissal used to be, so a click read as a switch left
        // the log saying exactly what an honest ⌘-Tab says; and a line that
        // gave only the age of the last click could not say whose click it was.
        if let evidence = verdict.evidence {
            let click = Self.milliseconds(evidence.secondsSinceLastClick)
            let shown = Self.milliseconds(evidence.secondsSinceShown)
            // And how late uDeck was handed that click, which is how far behind
            // the machine was running — the one reading that says whether a
            // verdict was made under load.
            let heard = evidence.secondsSinceLastClickHeard.isFinite
                ? "\(Self.milliseconds(evidence.secondsSinceLastClickHeard)) ms ago, handed to it \(Self.milliseconds(lastHeard.handedOverAfter ?? 0)) ms after the button"
                : "never"
            if verdict.event == .closeRequested {
                DeckLog.panel.debug(
                    "another application came forward \(click, privacy: .public) ms after a click past the panel, which came after the panel showed (\(shown, privacy: .public) ms ago) and which uDeck had not heard yet (the last click it heard: \(heard, privacy: .public)), so the panel counts it as closed"
                )
            } else {
                let pointer = evidence.pointerIsPastThePanel ? "past the panel" : "on the panel"
                DeckLog.panel.debug(
                    "another application came forward \(click, privacy: .public) ms after the last click, with the pointer \(pointer, privacy: .public), the panel showing for \(shown, privacy: .public) ms and the last click uDeck heard \(heard, privacy: .public), so the panel counts it as a switch"
                )
            }
        }
        // A `closeRequested` here is the other road of a click past the panel,
        // and it is the news that the click brought another application forward.
        apply(verdict.event, closing: verdict.event == .closeRequested ? .byAClickThatBroughtAnotherForward : .atThePanel)
    }

    /// An age as whole milliseconds, for the log.
    private static func milliseconds(_ seconds: TimeInterval) -> String {
        String(format: "%.0f", seconds * 1000)
    }

    /// The screen arrangement changed: a display was plugged in or unplugged,
    /// the resolution changed, the Dock moved, the machine woke up.
    ///
    /// If the panel's screen is still there, only the geometry needs redoing.
    /// If it is gone, the panel has nowhere to be, so it retracts — and because
    /// that is an interruption rather than a dismissal, a panel that was being
    /// worked in comes back as it was on whichever screen is left.
    private func handleScreenChange() {
        let stillThere = attachedScreenID.flatMap { screens.screen(withID: $0) } != nil
        if stillThere {
            applyPhase(animated: false)
            return
        }
        attachedScreenID = screens.screenUnderCursor?.id ?? screens.screens.first?.id
        if state.phase.isVisible {
            apply(.screenLost)
        } else {
            applyPhase(animated: false)
        }
    }

    // MARK: - Applying state

    /// `closing` is the caller saying whether the event is the operator clicking
    /// somewhere else, and by which of the two roads that click reached uDeck —
    /// which decides whether, and when, the keyboard goes back to the
    /// application from before (`KeyboardHandback`); `clickAt` is where that
    /// click was, when uDeck heard it itself.
    private func apply(
        _ event: PanelEvent,
        closing: KeyboardHandback.Closing = .atThePanel,
        clickAt point: CGPoint? = nil
    ) {
        let before = state.phase
        let changed = state.apply(event, collapseOnAppSwitch: settings.collapseOnAppSwitch, heldLeave: heldLeave)
        guard changed else {
            DeckLog.panel.debug("\(String(describing: event), privacy: .public) ignored in \(before.rawValue, privacy: .public)")
            return
        }
        DeckLog.panel.debug("\(before.rawValue, privacy: .public) -> \(self.state.phase.rawValue, privacy: .public) on \(String(describing: event), privacy: .public)")

        if before == .collapsed, state.phase != .collapsed {
            shownAt = ProcessInfo.processInfo.systemUptime
            pointerHasBeenOnThePanel = geometry.map {
                $0.containsPointer(NSEvent.mouseLocation, in: $0.keepAliveRegion(for: state.phase))
            } ?? false
            // Reveal: hand the gesture a clean slate so a half-armed dwell from
            // before cannot fire into the newly opened panel.
            recognizer.reset()
            peekExit.reset()
        }

        if state.phase == .collapsed {
            pointer.lastDismissal = ProcessInfo.processInfo.systemUptime
            recognizer.suppressUntilPointerLeaves()
            peekExit.reset()
            exitTimer?.invalidate()
            releaseKeyboard(after: state.collapseReason, closing: closing, clickAt: point)
        }

        pointer.panelVisible = state.phase.isVisible
        shell.phase = state.phase
        onPhaseChange?(state.phase)
        applyPhase(animated: true)

        // The keyboard comes with the panel, not with the first click.
        //
        // A peek used to be deliberately non-activating: a glance should not
        // pull the application forward. In use that meant the panel was on
        // screen, under the pointer, and typing into whatever was behind it —
        // so revealing it takes the keyboard too, and collapsing gives it back
        // along with the application that had it.
        //
        // Not over another application's full screen. Activating uDeck there
        // does not swap a focus ring, it switches spaces: the game or the film
        // goes away, which is the one place the island exists to stay out of.
        if state.phase.isHeld || (state.phase.isVisible && !shell.surroundingIsFullscreen) {
            takeKeyboard()
        }
    }

    private func applyPhase(animated: Bool, leaving: CGRect? = nil) {
        guard let geometry else { return }

        // Every other screen keeps its own island, so that opening the panel
        // here does not take the mark off the display it was wanted on.
        syncIslands(activeScreenID: geometry.screen.id)
        placedScreenID = geometry.screen.id

        // Everything this transition decides, worked out before anything moves
        // and away from AppKit, because deciding it in here is what put four
        // faults in front of the operator. See `PanelTransition`.
        let phase = state.phase
        if phase == .open || phase == .fullscreen { workspacePhase = phase }
        shell.workspaceSize = geometry.frame(for: workspacePhase).size
        let plan = PanelTransition.plan(
            from: lastAppliedPhase,
            to: phase,
            currentWindowFrame: panel.frame,
            geometry: geometry,
            metrics: settings.panel,
            animated: animated,
            leaving: leaving
        )

        // Facts about the screen, pushed to the views rather than guessed at
        // inside them.
        shell.topOverhang = geometry.topOverhang
        shell.band = geometry.topBand(for: workspacePhase)
        shell.screenHasNotch = geometry.screen.hasNotch
        shell.weldedToTopEdge = plan.weldedToTopEdge

        // While away the island is a hint, not a target: it must not swallow
        // clicks meant for whatever is underneath it.
        panel.ignoresMouseEvents = plan.ignoresMouseEvents
        shell.contentAnimation = plan.contentMotion.swiftUI.delay(plan.contentDelay)

        // The window is a stage only while something is moving. Oversized, it
        // covers screen it does not draw on — and a window above every ordinary
        // one that covers screen it does not draw on is a window that eats
        // clicks meant for what is underneath. It is never animated: it is
        // invisible, and animating it is what made the panel fly between
        // displays.
        if panel.frame != plan.stageFrame {
            panel.setFrame(plan.stageFrame, display: true)
        }

        // Something is about to move. Until it stops, the panel is drawn even in
        // the states that draw nothing when they are standing still.
        if animated { shell.isSettled = false }

        lastAppliedPhase = phase
        panel.orderFrontRegardless()

        // A visible panel is a key window, whatever else is going on.
        //
        // The system's material is dimmed in a window that is not key — that is
        // what AppKit does to every inactive window, and the glass inherits it:
        // `NSGlassEffectView` has a `_windowChangedKeyState` and a private
        // `_subduedState` to prove it. Measured over a flat grey backdrop, the
        // same panel read 93.2/255 while merely hovered and 122.0 after a click,
        // and the click is what made the window key. That is the whole of "у
        // чёлки одна, а если нажать то другая", and every other explanation
        // offered for it — the tint, the material's size, the backdrop — was
        // wrong.
        //
        // Being key is not being active. The frontmost application stays
        // frontmost and keeps the keyboard; this was measured too, with Finder
        // in front throughout. What it buys is that the panel is drawn the way
        // it will look when it is used, from the moment it is seen — which is
        // the only honest thing for a surface whose whole job is to be glanced
        // at from inside another application.
        // Always, not as a fallback.
        //
        // This was made conditional on the private switch being unavailable, on
        // the reasoning that two fixes for one fault is one too many. It is not:
        // they cover different windows and they land at different moments. The
        // private switch is re-asserted before a draw, and the operator sees the
        // panel arrive before it has drawn twice — so with the key window gone
        // the colour was wrong until he clicked, which is worse than what it
        // replaced. He said so within the minute.
        //
        // Being key is not being active: the frontmost application keeps the
        // keyboard, measured with Finder in front throughout.
        if phase.isVisible {
            panel.makeKeyAndOrderFront(nil)
        }

        guard animated else {
            shell.panelRect = plan.panelRect
            settleWindow()
            return
        }

        let motion = plan.motion.swiftUI
        if let restated = plan.restatedPanelRect {
            // The window has moved or changed size, so the panel's rectangle —
            // which is expressed inside it — now means somewhere else. The
            // outgoing state is restated in the new window's coordinates first,
            // and the animation starts from there on the next turn of the run
            // loop. One frame later is invisible; sliding in from the corner,
            // which is what the other order does, was not.
            shell.panelRect = restated
            DispatchQueue.main.async { [weak self] in
                guard let self, self.state.phase == phase else { return }
                withAnimation(motion) { self.shell.panelRect = plan.panelRect }
                self.scheduleWindowSettle(after: plan.settleAfter)
            }
            return
        }

        withAnimation(motion) { shell.panelRect = plan.panelRect }
        scheduleWindowSettle(after: plan.settleAfter)
    }

    /// Gives the panel the keyboard, activating uDeck only if that turns out to
    /// be necessary.
    ///
    /// A non-activating panel can take clicks without pulling the application
    /// forward, which is what a glance should do. Keystrokes are a different
    /// matter: the system routes them to the active application, so a panel in a
    /// background application can be key and still see nothing typed. Rather
    /// than assume either way, the panel asks for key status first and checks
    /// whether it worked — and only then does the least intrusive thing that
    /// makes typing possible.
    private func takeKeyboard() {
        // A panel shown again within a click's wait for its answer: uDeck is
        // taking the keyboard itself, and nothing is to come back over it now —
        // the application that was waiting comes back when this panel goes
        // (`KeyboardHandback.takesTheKeyboard`).
        let waiting = pendingHandback?.application
        cancelPendingHandback()

        // What is on screen before any click that can close this panel — the
        // windows a later click past it is to be told apart from
        // (`KeyboardHandback.HeardClick.before`).
        windowsBeforeAnyClick = Set(readWindowsOnScreen().map(\.number))

        // Whether uDeck is the application in front, asked of the workspace
        // rather than of `NSApp`.
        //
        // `NSApp.isActive` is not that for an accessory application: measured
        // through the panel's own log while Warp was verifiably frontmost, it
        // read `active=true` — so the activation below never ran, the keyboard
        // stayed where it was, and nothing was ever restored on the way out.
        // The same shape of mistake as `isKeyWindow`, in the same place.
        //
        // Named in front is not holding the keyboard while a click past the
        // panel waits for its answer: uDeck has let go, and the workspace goes
        // on naming it (`KeyboardHandback.takesTheKeyboard`).
        let frontmost = NSWorkspace.shared.frontmostApplication
        let taking = KeyboardHandback.takesTheKeyboard(
            front: frontmost,
            frontIsUDeck: frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
            waiting: waiting
        )
        let alreadyInFront = taking == .alreadyUDecks

        // Only while somebody else has it. Taking the keyboard twice — once for
        // the peek and again when the peek becomes a working panel — would
        // otherwise record uDeck as the application to go back to, and going
        // back to yourself is staying.
        if case .from(let application) = taking {
            applicationToRestore = application
        }
        if let waiting, !alreadyInFront {
            DeckLog.panel.debug(
                "the panel showed while a click past it waited for its answer, so uDeck takes the keyboard from \(self.applicationToRestore?.localizedName ?? "nothing", privacy: .public), which comes back when the panel goes (\(waiting.localizedName ?? "nothing", privacy: .public) was waiting)"
            )
            // Out first, or it does not become key. uDeck's `NSApp.deactivate()`
            // at the let-go, with nothing else coming forward, leaves AppKit
            // active and naming the panel its key window while the panel says it
            // is not key — and ordering it front again changes neither. Measured:
            // the panel the shortcut opened then said `key=false` and Escape
            // never reached it, 2 of 2 in a Tart guest (20261016-165622Z,
            // -171102Z) and 12 of 12 on a runner (run 38933545091); ordered out
            // first, it said `key=true`, Escape closed it and the next key reached
            // TextEdit, 2 of 2 in a Tart guest (20261016-171102Z, -171905Z) and
            // 12 of 12 on a runner (run 38938650252).
            panel.orderOut(nil)
        }
        panel.makeKeyAndOrderFront(nil)

        // `didActivateForKeyboard` records that uDeck *asked* for the front, not
        // that it got it, and the two differ for a peek: `NSApp.activate()`
        // returns nothing to check, and the workspace goes on naming the other
        // application as frontmost — measured every time the lab has kept a run,
        // in uDeck's own handback line. So this must not be read as "uDeck is in
        // front"; `releaseKeyboard` asks the workspace for that, freshly, and
        // gets a different answer at a peek on purpose. What this does mean is
        // the narrow thing `releaseKeyboard` guards on: uDeck took the keyboard
        // away from somebody, so it has something to give back.
        if !alreadyInFront {
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
            didActivateForKeyboard = true
        }
        DeckLog.panel.debug(
            "took the keyboard: key=\(self.panel.isKeyWindow, privacy: .public) active=\(NSApp.isActive, privacy: .public) activated=\(self.didActivateForKeyboard, privacy: .public)"
        )
    }

    /// Gives the keyboard back, and the previous application with it — but
    /// only when uDeck took either away, and only when the operator did not
    /// just choose somewhere else to be. Closing for a window of uDeck's own
    /// gives back neither: that window takes both (`closeForAWindowOfUDeck`).
    ///
    /// The second condition matters. Collapsing because another application was
    /// activated means the operator picked that application; pulling the one
    /// that was in front *before* uDeck back over it would be uDeck answering a
    /// choice it was not asked about. The reason for the collapse does not say
    /// that on its own: a click past the panel is a dismissal and a choice at
    /// once, so whoever closed the panel says whether it was one and by which
    /// road, and whether uDeck is still in front is asked too — see
    /// `KeyboardHandback`.
    private func releaseKeyboard(after reason: CollapseReason, closing: KeyboardHandback.Closing, clickAt point: CGPoint?) {
        // No `resignKey()` here: `NSWindow` documents it as something the
        // system calls, never the application. Ordering the panel out is what
        // actually gives up key status.
        guard didActivateForKeyboard else { return }
        didActivateForKeyboard = false
        let previous = applicationToRestore
        applicationToRestore = nil

        // Asked of the workspace, as `takeKeyboard` asks it and for the same
        // reason, and asked before the deactivation below — after it uDeck is
        // not in front by definition.
        let front = NSWorkspace.shared.frontmostApplication
        let me = ProcessInfo.processInfo.processIdentifier
        let uDeckIsInFront = front?.processIdentifier == me
        let handback = KeyboardHandback.handback(after: reason, closing: closing, uDeckIsInFront: uDeckIsInFront)
        let how = switch closing {
        case .atThePanel: ""
        case .byAClickHeard: " by a click past the panel"
        case .byAClickThatBroughtAnotherForward: " by a click past the panel that brought another application forward"
        case .forAWindowOfUDeck: " for a window of uDeck's own"
        case .byThePointerLeaving: " by the pointer leaving it"
        }
        let wait = Self.milliseconds(KeyboardHandback.answerSeconds)
        let then = switch handback {
        case .leave: "leaving it there"
        case .restore: "bringing back \(previous?.localizedName ?? "nothing")"
        case .restoreUnlessAnotherComesForward:
            "bringing back \(previous?.localizedName ?? "nothing") once the click has answered: not if another application comes forward, not while a window it opened is on screen, and in \(wait) ms if neither"
        }
        DeckLog.panel.debug(
            "gave the keyboard back after \(reason.rawValue, privacy: .public)\(how, privacy: .public) with \(front?.localizedName ?? "nothing", privacy: .public) in front, so \(then, privacy: .public)"
        )

        // What was on screen before the click: whatever is on screen later and
        // was not then, near where the click landed, is what the click opened.
        // Read when uDeck took the keyboard; only if that reading is missing,
        // now, before uDeck lets go of anything.
        let heard: KeyboardHandback.HeardClick? = if handback == .restoreUnlessAnotherComesForward, let previous {
            KeyboardHandback.HeardClick(
                point: point ?? NSEvent.mouseLocation,
                before: windowsBeforeAnyClick ?? Set(readWindowsOnScreen().map(\.number)),
                uDeck: me,
                earlier: previous.processIdentifier
            )
        } else {
            nil
        }

        // Let go of the keyboard before handing it anywhere.
        //
        // The panel does not go away when it collapses — it is the island — so
        // it keeps first responder and key status, and uDeck keeps the
        // keyboard. Measured after a hover: the frontmost application was Warp,
        // and the system's focused application was *nobody*; nothing typed
        // reached either of them. Giving up the responder and deactivating is
        // what actually releases it.
        panel.makeFirstResponder(nil)
        // A window of uDeck's own is opening in the panel's place and needs the
        // front: deactivating here would hand it to whatever application the
        // system picks next, and that one would race the window for it. What
        // the window needs to know goes with it instead.
        if closing == .forAWindowOfUDeck {
            handover = SettingsHandover(heldTheFront: uDeckIsInFront, cameFrom: previous)
            return
        }
        NSApp.deactivate()

        guard let previous else { return }
        switch handback {
        case .leave:
            return
        case .restore:
            previous.activate()
        case .restoreUnlessAnotherComesForward:
            // Measured on Tart: after a click on the Dock nothing comes forward,
            // and without this the next key reached nobody (`KeyboardHandback`).
            guard let heard else { return }
            cancelPendingHandback()
            pendingHandback = PendingHandback(
                application: previous,
                click: heard,
                since: ProcessInfo.processInfo.systemUptime,
                timer: lookAtTheClick(after: KeyboardHandback.windowsPollSeconds)
            )
        }
    }

    private func lookAtTheClick(after seconds: TimeInterval) -> Timer {
        Self.commonModeTimer(every: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.handBackAfterTheClick() }
        }
    }

    /// What the click uDeck let go on has answered so far, read every
    /// `KeyboardHandback.windowsPollSeconds` until it is decided: an application
    /// coming forward ends it (`handleApplicationActivated`), and otherwise the
    /// application from before comes back, as it does after Escape — once
    /// nothing the click opened is on screen, and once the click has had
    /// `KeyboardHandback.answerSeconds` to open anything at all. A menu of the
    /// Dock, or another application's panel that takes no front, is the click's
    /// answer, and bringing an application forward over it puts it away.
    ///
    /// The workspace is asked each time too, in case its news is still on its
    /// way: another application named in front stays there. The application
    /// from before, named in front, is brought back all the same: after a click
    /// on the Dock System Events named TextEdit in front while the next key
    /// reached nobody.
    private func handBackAfterTheClick() {
        guard var pending = pendingHandback else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let me = ProcessInfo.processInfo.processIdentifier
        let waited = ProcessInfo.processInfo.systemUptime - pending.since
        let ms = Self.milliseconds(waited)
        let earlier = pending.application.localizedName ?? "nothing"
        if let front, front.processIdentifier != me, front.processIdentifier != pending.application.processIdentifier {
            cancelPendingHandback()
            DeckLog.panel.debug(
                "no news of the click past the panel in \(ms, privacy: .public) ms, but \(front.localizedName ?? "another application", privacy: .public) is in front, so leaving it there"
            )
            return
        }
        let opened = KeyboardHandback.opened(by: pending.click, among: readWindowsOnScreen())
        switch KeyboardHandback.afterTheClick(waited: waited, opened: opened, openedBefore: pending.openedBefore) {
        case .waitForAnAnswer:
            pending.timer = lookAtTheClick(after: KeyboardHandback.windowsPollSeconds)
            pendingHandback = pending
        case .waitForWhatItOpened:
            let numbers = opened.map(\.number)
            if numbers != pending.opened {
                DeckLog.panel.debug(
                    "\(ms, privacy: .public) ms after the click past the panel no application has come forward, and what the click opened is on screen — \(Self.describe(opened), privacy: .public) — so \(earlier, privacy: .public) waits for it to go"
                )
            }
            pending.opened = numbers
            pending.openedBefore = true
            pending.timer = lookAtTheClick(after: KeyboardHandback.windowsPollSeconds)
            pendingHandback = pending
        case .restore:
            cancelPendingHandback()
            let opening = pending.openedBefore
                ? "and what the click opened has gone"
                : "and the click opened nothing that is on screen"
            DeckLog.panel.debug(
                "no application came forward in \(ms, privacy: .public) ms after the click past the panel, \(opening, privacy: .public), with \(front?.localizedName ?? "nothing", privacy: .public) in front, so bringing back \(earlier, privacy: .public)"
            )
            pending.application.activate()
        }
    }

    /// Windows as the log names them: whose, how high, and where — the window
    /// server's own numbers, in AppKit's coordinates.
    private static func describe(_ windows: [KeyboardHandback.Window]) -> String {
        windows.map { window in
            let b = window.bounds
            return "window \(window.number) of \(window.ownerName) (pid \(window.ownerPID)) at level \(window.layer), \(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))x\(Int(b.height))"
        }.joined(separator: "; ")
    }

    private func cancelPendingHandback() {
        pendingHandback?.timer.invalidate()
        pendingHandback = nil
    }

    // MARK: - Introspection, for the smoke test and the settings screen

    public var debugDescription: String {
        let screen = currentScreen
        return """
        phase=\(state.phase.rawValue) restore=\(state.restorePhase.rawValue) reason=\(state.collapseReason.rawValue)
        screen=\(screen?.name ?? "none") notch=\(screen?.hasNotch == true)
        frame=\(panel.frame)
        key=\(panel.isKeyWindow) appActive=\(NSApp.isActive) activatedForKeyboard=\(didActivateForKeyboard)
        firstResponder=\(String(describing: type(of: panel.firstResponder))) editingText=\(isEditingText())
        calibration polarity=\(pointer.calibration.polarity) scale=\(String(format: "%.2f", pointer.calibration.scale)) agreement=\(pointer.calibration.agreementRun)
        """
    }
}

/// See `MainThreadEvent` in `PointerMonitor`: the same narrow assumption, for
/// the key-event monitor.
private struct MainThreadKeyEvent: @unchecked Sendable {
    let event: NSEvent
    init(_ event: NSEvent) { self.event = event }
}

/// The main thread's stalls while the panel opens: the longest gap between
/// two ticks of a 10 ms timer on the main run loop, and how many went past
/// 50 ms — a frame lost three times over. Measured from the gesture to rest.
@MainActor
final class StallMeter {
    private var timer: Timer?
    private var began: TimeInterval = 0
    private var last: TimeInterval = 0
    private var longest: TimeInterval = 0
    /// When the longest stall began, since the reveal did: the first frame's,
    /// or one in the middle of the motion — a card's update arriving then.
    private var longestAt: TimeInterval = 0
    /// The longest stall that began in the first tenth of a second: the
    /// first frame's own (the operator's 14th point of 11-29).
    private var firstFrame: TimeInterval = 0
    private var over50 = 0

    func start() {
        guard timer == nil else { return }
        began = ProcessInfo.processInfo.systemUptime
        last = began
        let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let gap = now - last
        if gap > longest {
            longest = gap
            longestAt = last - began
        }
        if last - began < 0.1 { firstFrame = max(firstFrame, gap) }
        last = now
        if gap > 0.05 { over50 += 1 }
    }

    func summary() -> String {
        let ms = { (seconds: TimeInterval) in Int((seconds * 1000).rounded()) }
        return "main thread: longest stall \(ms(longest)) ms, \(over50) over 50 ms; it began \(ms(longestAt)) ms in; "
            + "the first 100 ms: \(ms(firstFrame)) ms"
    }

    func reset() {
        timer?.invalidate()
        timer = nil
        longest = 0
        longestAt = 0
        firstFrame = 0
        over50 = 0
    }
}
