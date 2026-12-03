import CoreGraphics
import Foundation

/// The four states the panel can be in.
public enum PanelPhase: String, Codable, CaseIterable, Sendable {
    /// Away. A thin pill hangs under the anchor; this is what the operator sees
    /// while working in another application.
    case collapsed

    /// Revealed by the pointer. Read-only in spirit: moving the cursor away
    /// closes it again, so nothing typed can be lost here — because nothing has
    /// been typed yet.
    case peek

    /// Working size. Entered by the first click or keystroke, and from that
    /// moment the cursor leaving no longer closes anything.
    case open

    /// The whole working area of the screen. One button in, the same button out.
    case fullscreen

    /// Whether the panel currently accepts and holds keyboard focus.
    public var isHeld: Bool {
        switch self {
        case .collapsed, .peek: false
        case .open, .fullscreen: true
        }
    }

    public var isVisible: Bool { self != .collapsed }

    /// Whether the cursor leaving is allowed to close the panel in this phase.
    ///
    /// A peek always: nothing has been typed into it yet, so nothing can be
    /// lost. A held panel as the operator chose (`HeldPanelLeave`): by default
    /// it goes too, and comes back whole at the next reveal, which is what makes
    /// its going cost nothing (the operator, 2026-11-24: «если мышка ушла за
    /// границы юдеск в среднем режиме, то стоит сразу скрывать окно»). Never
    /// the whole screen, which the cursor cannot leave.
    ///
    /// Stated here once because it used to be stated three times — in
    /// `PanelState` and in both of the controller's gates that decide whether
    /// a departure is worth timing at all. Measured on 2026-09-21: breaking
    /// only the gates left the lab green, because the state machine still
    /// refused, and breaking only the state machine left it green too, because
    /// the gates never asked it. One question asked in all three places means
    /// one edit breaks both layers, and the lab sees it.
    public func isDismissibleByPointer(_ held: HeldPanelLeave) -> Bool {
        switch self {
        case .peek: true
        case .open: held != .stays
        case .collapsed, .fullscreen: false
        }
    }
}

/// How the island says something waits for the person on a screen whose
/// notch hides it — the operator's choice, in Settings → Look.
public enum NotchAttention: String, Codable, CaseIterable, Sendable {
    /// The notch grows ears while something waits: a dot, and how many.
    case earsWhileWaiting
    /// The notch's lower edge glows while something waits.
    case glowAlongTheEdge
    /// Ears always, the dot in the colour of how things are.
    case earsAlways

    public static let standard = NotchAttention.earsWhileWaiting
}

/// What a held panel does when the cursor leaves it — the operator's choice,
/// in Settings → Opening.
public enum HeldPanelLeave: String, Codable, CaseIterable, Sendable {
    /// It goes, and the next reveal brings it back as it was: held, whatever
    /// was being typed still there.
    case backAsItWas
    /// It goes as a click past it would: the next reveal is a peek.
    case backAsAPeek
    /// It stays until it is put away — a click past it, Escape, the shortcut.
    case stays

    /// What uDeck does when nobody chose.
    public static let standard = HeldPanelLeave.backAsItWas
}

/// What a click on the open panel's empty space does — where there is neither
/// a card nor a button: the operator's choice, in Settings → Opening (Q274:
/// «1 но сделай режимами чтобы любой мог настроить»).
public enum EmptySpaceClick: String, Codable, CaseIterable, Sendable {
    /// The panel closes, as on a click past it.
    case closes
    case nothing

    /// What uDeck does when nobody chose.
    public static let standard = EmptySpaceClick.closes

    /// Whether `point` is between `cards`: one on each side of it, or above
    /// and below — a click there meant a card, and is never past them.
    public static func isBetween(_ cards: [CGRect], _ point: CGPoint) -> Bool {
        let beside = cards.filter { $0.minY <= point.y && point.y <= $0.maxY }
        let along = cards.filter { $0.minX <= point.x && point.x <= $0.maxX }
        return beside.contains { $0.maxX <= point.x } && beside.contains { $0.minX >= point.x }
            || along.contains { $0.maxY <= point.y } && along.contains { $0.minY >= point.y }
    }
}

/// Why the panel last collapsed. This decides what a later reveal restores.
public enum CollapseReason: String, Codable, Sendable {
    /// The operator switched to another application, or the panel lost focus.
    /// The work in it is not finished, so revealing it again should bring back
    /// exactly what was there.
    case interrupted

    /// The operator closed it: Escape, the close button, a click outside.
    /// A later reveal starts from a peek again.
    case dismissed
}

/// What happened, as far as the panel is concerned.
public enum PanelEvent: Sendable, Equatable {
    /// The pointer gesture (or the hotkey) fired.
    case revealRequested

    /// The cursor has been outside the keep-alive region for longer than the grace period.
    case pointerLeft

    /// The first real interaction: a click inside, a keystroke, a field focused,
    /// a scroll or a drag begun. This is what promotes a peek into a held panel.
    case interacted

    /// Escape. `isEditingText` is true when a text field holds focus and has
    /// content — in which case Escape must give up the field, not the panel.
    case escape(isEditingText: Bool)

    /// The close button, or a click outside the panel.
    case closeRequested

    /// The fullscreen button, or its keyboard equivalent.
    case toggleFullscreen

    /// Another application became frontmost.
    case otherAppActivated

    /// The screen the panel is on went away, or the arrangement changed such
    /// that the current frame is no longer valid.
    case screenLost
}

/// Reading "another application came forward" as what the operator actually did.
///
/// One click past the panel reaches uDeck by two roads, and they race. The
/// global mouse monitor hears the click itself; the workspace says the clicked
/// application has come forward. Whichever arrives first collapses the panel and
/// the loser finds nothing left to do — so the same click closed the panel as a
/// dismissal on some days and as an interruption on others, and the operator saw
/// the *next* reveal come back as a peek or as the whole panel accordingly.
///
/// Which road wins is decided by something the operator cannot see: whether
/// uDeck was the frontmost application at all. Measured in the lab on 2026-09-21
/// (macOS 27 guest, eight clicks, four by each path): a panel promoted from a
/// peek by a click *inside* it has made uDeck frontmost, so clicking away really
/// does switch applications and the notification arrives 2.0–2.7 ms after the
/// button went down — about 5 ms ahead of the monitor's own callback. A click
/// that lands on the application already in front switches nothing, so no
/// notification is posted at all and the monitor is the only messenger; that
/// was measured with a panel restored straight to `open`, and again on
/// 2026-09-21 with the Finder switched to under a held panel and then clicked.
/// It is the click landing on the same application that decides it, not how the
/// panel was opened: a restored panel over TextEdit, and a click on the desktop,
/// brought the notification 11 ms after the button all the same.
///
/// The operator's rule is that a click past the panel is him closing it, whoever
/// brings the news. So the news is read rather than taken at face value: an
/// application coming forward while the pointer sits past the panel, after a
/// click that came once the panel was showing and that uDeck has not heard yet,
/// *is* that click.
///
/// **There is no clock in that rule, and there used to be.** It said "a moment
/// after a click": another application coming forward within 0.15 s of the last
/// mouse-down, which was five times the slowest delivery measured on 2026-09-21.
/// A delivery time has no ceiling that can be measured once. On 2026-09-26, in a
/// whole lab run at `--jobs 2`, the news of a click past a held panel came 232 ms
/// after the button (.build/e2e/kept/20260926-211629Z,
/// panel.a-click-past-the-panel), and the panel read the operator putting it
/// away as an interruption and came back whole. So the rule asks in what order
/// things happened, not how long they took.
///
/// **What the order is taken from.** uDeck hears every click itself, by one of
/// three roads: a click on one of its own windows through its local monitor, as
/// it is delivered; a click anywhere else through the global one, which is the
/// messenger that loses the race above; and a click inside one of its own menus
/// — the context menu of a card or a tab, a picker in the settings window —
/// through the menu, when it lets go. A menu tracks the pointer in a loop of its
/// own and hands neither monitor a thing, so that last road is not optional:
/// measured on 2026-09-27, a choice in a tab's context menu and then a switch
/// with no click, and uDeck took the choice for a click past the panel and
/// threw the held panel away, 3 times of 3
/// (.build/e2e/kept/20260927-193950Z and -194310Z, probe.tab-menu-1 to -3).
/// A click uDeck has heard has already been answered — a click on the panel was
/// an interaction, a click past it closed the panel through the monitor, a
/// click in the margin round the panel was forgiven there, and a choice in a
/// menu was the menu's. So the news of another application can only be the
/// news of a click that is younger than every click uDeck has heard, and
/// younger than the panel itself: a click from before the panel showed is about
/// something else.
///
/// Younger by when its button went down, and not by when uDeck was handed it
/// (`LastHeard`): a handler can run a long way behind its click, and every
/// click in between would otherwise count as heard.
///
/// Measured in the guest on 2026-09-27 (.build/e2e/kept/20260927-165246Z): twelve
/// clicks past a held panel, the news 5 to 148 ms after the button and the last
/// click uDeck had heard 13 to 36 s old — all twelve read as closed. Three
/// switches with no click after a click inside, and three after a click in the
/// margin of a restored panel: uDeck had been handed the last click 7 to 16 ms
/// after the system dated it, and all six were read as switches. Again once
/// clicks were dated by their own button and menus heard
/// (.build/e2e/kept/20260927-200818Z): eight switches with no click after a
/// click uDeck had heard — inside the panel, in its margin, in its tab's menu —
/// all eight read as switches, and a click past the panel as closed.
///
/// "Any click since the panel showed" is not enough, and the difference is the
/// work this exists to protect. A peek is held open by a click *inside* it, and
/// that click came after the panel showed. The operator who then leaves with
/// ⌘-Tab, clicking nothing, would find the panel closed as dismissed and his work
/// gone at the next reveal — which is exactly what an honest switch must not do.
/// That click is uDeck's own, and uDeck heard it.
public enum ApplicationSwitch {
    /// The presses whose age is asked: every button, because the click monitor
    /// that is the other messenger listens for every button, and a click past
    /// the panel with the right button is still the operator putting it away.
    public static let clickEventTypes: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

    /// How long ago any mouse button last went down: the youngest of the three.
    ///
    /// - Parameter ageOf: how long ago a press of one kind last happened. In
    ///   the application that is `CGEventSource.secondsSinceLastEventType`;
    ///   it is handed in so that nothing here reads the machine it runs on —
    ///   the tests run on the operator's Mac and must not ask it anything.
    ///
    /// The `?? .infinity` is never reached: the list is never empty, and `min()`
    /// on a non-empty list always answers. What a machine that has never seen a
    /// press of some kind answers for that kind is `CGEventSource`'s business
    /// and its documentation does not say. The lab clicks with the left button
    /// only, so its guests had never had a right or middle press when they
    /// logged every age above — and the youngest of the three was a few
    /// milliseconds old each time, which only the real left click could be. An
    /// unused button answered with something no younger, not with zero.
    public static func secondsSinceLastClick(ageOf: (CGEventType) -> TimeInterval) -> TimeInterval {
        clickEventTypes.map(ageOf).min() ?? .infinity
    }

    /// What was decided about one activation, and what it was decided from.
    public struct Verdict: Equatable, Sendable {
        /// The readings the decision took, kept so that both outcomes can be
        /// written down with them. A switch read as a switch and a click read
        /// as a switch look the same in the panel's phase; only these tell a
        /// false interruption from an honest ⌘-Tab afterwards.
        ///
        /// Every one of them is an age, counted back from the same moment.
        public struct Evidence: Equatable, Sendable {
            /// How long ago any mouse button last went down, anywhere on the
            /// machine, as the system counts it.
            public let secondsSinceLastClick: TimeInterval

            /// How long the panel has been on screen: since it last came out of
            /// `collapsed`.
            public let secondsSinceShown: TimeInterval

            /// How long ago the button of the youngest click uDeck has heard
            /// itself went down, by whichever road (`LastHeard`). Infinite when
            /// it has heard none.
            public let secondsSinceLastClickHeard: TimeInterval

            public let pointerIsPastThePanel: Bool

            public init(
                secondsSinceLastClick: TimeInterval,
                secondsSinceShown: TimeInterval,
                secondsSinceLastClickHeard: TimeInterval,
                pointerIsPastThePanel: Bool
            ) {
                self.secondsSinceLastClick = secondsSinceLastClick
                self.secondsSinceShown = secondsSinceShown
                self.secondsSinceLastClickHeard = secondsSinceLastClickHeard
                self.pointerIsPastThePanel = pointerIsPastThePanel
            }

            /// Whether the last click came after the panel showed.
            public var clickCameAfterThePanel: Bool {
                secondsSinceLastClick < secondsSinceShown
            }

            /// Whether the last click is one uDeck has not heard yet.
            ///
            /// Strictly younger, so a tie is heard. The same click read twice is
            /// dated by one instant — its button going down, which is the
            /// event's timestamp for uDeck and the moment the system counts its
            /// age from — and the caller reads its own clock before it asks the
            /// system, so the system's age of that click comes out older by
            /// however long the asking took: "heard", never "news". That is the
            /// whole margin, and it was measured rather than assumed, on a
            /// build that logged both readings at microseconds on 2026-09-27
            /// (.build/e2e/kept/20260927-200818Z): read the way the verdict
            /// reads it, the system dated its last click 1.2 to 20.7 µs before
            /// the event's own timestamp, and never after, in all 15 clicks
            /// uDeck heard; and in the 8 switches that followed a click it had
            /// heard, the system's age of that click came out older than
            /// uDeck's by 1.3 to 24.8 µs.
            public var clickIsUnheard: Bool {
                secondsSinceLastClick < secondsSinceLastClickHeard
            }
        }

        public let event: PanelEvent

        /// Nil when nothing was asked, which is when there was no panel on screen.
        public let evidence: Evidence?
    }

    /// The youngest click uDeck has heard itself, dated by its button going down
    /// — the event's own timestamp — and never by the moment uDeck was handed it.
    ///
    /// The two are not the same moment, and under load they are further apart
    /// than two clicks. Measured in the guest on 2026-09-27, 21 clicks logged
    /// with both (.build/e2e/kept/20260927-193950Z and -194310Z): the local
    /// monitor was handed its click 0.5 to 117 ms after the button went down,
    /// and the global one 11 to 321 ms after. Dated by the handing-over, a click
    /// on the panel whose monitor ran late counts as heard every click made
    /// before the monitor ran — a click past the panel among them — and the news
    /// of that one reads as a switch: the operator putting the panel away taken
    /// for an interruption, under exactly the load that made the rule give up
    /// its window.
    ///
    /// The event's clock is the one `ProcessInfo.systemUptime` reads: in the
    /// same 21 clicks the handing-over came 0.5 to 321 ms after the event's
    /// timestamp and never before it. And it is the clock the system dates its
    /// last click by: read just before and just after asking the system, its
    /// date of the click brackets the event's timestamp, 15 clicks of 15 on a
    /// build that logged both at microseconds (.build/e2e/kept/20260927-200818Z).
    public struct LastHeard: Equatable, Sendable {
        /// When the button went down, in seconds of uptime. Nil until uDeck has
        /// heard a click.
        public private(set) var wentDown: TimeInterval?

        /// How long after that uDeck was handed it. Nothing is decided from
        /// this; it is written down, because it is the one number that says how
        /// far behind the machine was running.
        public private(set) var handedOverAfter: TimeInterval?

        public init() {}

        /// A click whose button went down at `wentDown`, heard at `handedOverAt`.
        ///
        /// Only a younger click replaces the one held. Three roads bring clicks,
        /// and one that runs late can bring an older click after a younger one
        /// has arrived by another — which must not make the younger one news
        /// again.
        public mutating func heard(wentDown time: TimeInterval, handedOverAt now: TimeInterval) {
            if let wentDown, wentDown >= time { return }
            wentDown = time
            handedOverAfter = now - time
        }

        /// How long ago that button went down; infinite when uDeck has heard no
        /// click at all.
        public func age(at now: TimeInterval) -> TimeInterval {
            wentDown.map { now - $0 } ?? .infinity
        }
    }

    /// What to tell the panel when another application became frontmost, and
    /// whether it was worth asking at all.
    ///
    /// Telling a click from a switch is only worth doing while there is a panel
    /// on screen to collapse. Against the island the keep-alive region is the
    /// island's own, so the question would be about something nobody asked —
    /// and the readings are one closure so that, when it is not asked, they are
    /// not taken either.
    public static func verdict(in phase: PanelPhase, readings: () -> Verdict.Evidence) -> Verdict {
        guard phase.isVisible else { return Verdict(event: .otherAppActivated, evidence: nil) }
        let evidence = readings()
        return Verdict(event: event(given: evidence), evidence: evidence)
    }

    /// What to tell the panel when another application became frontmost.
    ///
    /// A click past the panel, and so `closeRequested`, when all three hold:
    ///
    /// * the pointer is past the panel — outside the region that keeps it alive,
    ///   the same test a click outside has to pass. A click *on* the panel that
    ///   launches something is not the operator putting the panel away, so that
    ///   stays an interruption;
    /// * the last click came after the panel showed, so it is about this panel;
    /// * and uDeck has not heard it yet, so no monitor has answered it — it is
    ///   the click whose news this is, and not the one that held the panel open.
    ///
    /// Anything else is another application coming forward on its own account,
    /// and that is an interruption. An age that cannot be true — below zero, or
    /// not a number — is not a click.
    public static func event(given evidence: Verdict.Evidence) -> PanelEvent {
        guard evidence.pointerIsPastThePanel,
              evidence.secondsSinceLastClick >= 0,
              evidence.clickCameAfterThePanel,
              evidence.clickIsUnheard
        else {
            return .otherAppActivated
        }
        return .closeRequested
    }
}

/// Whether giving the keyboard back also brings back the application that had
/// it before uDeck took it.
///
/// Only when the operator closed the panel *and uDeck is still in front* at the
/// moment it lets go — and, when he closed it by clicking somewhere else, only
/// once that click has brought nothing else forward (below).
///
/// A panel that was clicked into has made uDeck the frontmost application, so
/// Escape and ⌘W pressed at one find it in front and the application from
/// before comes back, which is what closing a panel you were typing into should
/// do. Measured for Escape on 2026-09-21 at a held panel, TextEdit in front
/// before it: the workspace named uDeck as in front when Escape closed it, and
/// a key typed next reached TextEdit. With nothing brought back, the same key
/// reached nobody at all.
///
/// At a **peek** it is not in front, and the two keys therefore restore nothing
/// there. Holding the keyboard is not being in front: a peek takes the keyboard
/// and says so (`took the keyboard: … activated=true`), and the handback names
/// the *other* application as frontmost every time the lab has kept a run of it.
/// So this rule did change what happens after a peek — and it changed nothing
/// the operator can see, which was measured on 2026-09-22 rather than argued:
/// TextEdit in front on a document, a peek opened by the gesture, Escape, and
/// then one key — TextEdit held it, on this rule (`so leaving it there`) and on
/// the rule before it (`so bringing back TextEdit`) alike; ⌘W, twice over, the
/// same. There is nothing to bring back at a peek, because the application that
/// would be brought back never lost the front. What holds that is
/// `panel.the-key-after-escape` in the lab, which types and reads the document:
/// the panel being gone from the log is what `panel.escape` watches, and a uDeck
/// still holding the keyboard passes that.
///
/// A click past the panel is also a dismissal, but it is a click on something:
/// the system has already brought that something forward, or is about to.
/// Measured the same day, with TextEdit in front before the panel and a click
/// past it onto the desktop: two seconds later TextEdit was in front again, not
/// the Finder the click had activated — uDeck gave the keyboard back and then
/// pulled the application from before over the one the operator had just
/// chosen. Before a click past the panel was always read as a dismissal, the
/// same click often arrived as an interruption, which never brings anything
/// back, so this was hidden rather than absent: the click monitor did the same
/// whenever it won the race. The monitor is the only messenger when the click
/// lands on the application already in front, and that was measured too —
/// collapsing on an app switch turned off, the Finder switched to with the panel
/// held open, a click past the panel onto it — and TextEdit came back over the
/// Finder.
///
/// **So a click past the panel heard while uDeck is in front waits for its
/// answer.** Asking whether uDeck is still in front was a stand-in for "the
/// click has already moved the keyboard", and it holds only while the
/// workspace's news of the click arrives before the click monitor does. On a
/// GitHub runner it never did: the monitor closed the panel first, the workspace
/// still named uDeck as in front, and uDeck brought TextEdit back over the
/// Finder the click had chosen — 12 clicks of 12, the news of the Finder coming
/// 53 to 141 ms after the panel had gone (`panel.a-click-past-the-panel`, runs
/// 38243017720 and 38288544383). A person sees that on any Mac where the monitor
/// wins: a click on another window past a panel he was working in puts the
/// panel away and brings back the application from before it, over the window
/// he clicked.
///
/// Bringing nothing back after such a click is wrong the other way. A click on
/// the Dock — its separator, or the Downloads stack — brings no application
/// forward at all, and a uDeck that only let go left the keyboard with nobody:
/// the next key reached no document, 4 clicks of 4, with TextEdit named in
/// front all along (Tart, 20261016-055254Z, probe.dock-gap and probe.dock-stack,
/// each twice).
///
/// And bringing it back half a second later whatever the click did puts away
/// what the click opened, which no application coming forward announces: the
/// Downloads stack, open after the click while nothing was brought back, was
/// closed with TextEdit back after half a second, 2 readings of 2 each (Tart,
/// 20261016-055254Z and -060209Z); a stack open 2 s after the click was gone by
/// 5 s with TextEdit back at 3 s in 3 readings of 4 (-141357Z, -142347Z); and
/// the Dock's menu, coming 1353 ms after the click with TextEdit already back,
/// faded at once (-140156Z).
///
/// So the click monitor's road says only that a click was heard, and the click
/// is given `answerSeconds` to answer. An application coming forward is one
/// answer, the news the monitor was ahead of, and it leaves that application in
/// front. A window the click opened is the other — another process's, not on
/// screen before the click, near where it landed (`opened(by:among:)`) — and
/// the application from before comes back only once no such window is on
/// screen. A click that does neither in `answerSeconds` brings it back then
/// (`afterTheClick`). The workspace's own road of the same click is the news,
/// and brings nothing back.
///
/// What the window server shows is all uDeck reads, and some things a click
/// opens are not in it: the Dock draws its stacks — the "Open in Finder" of an
/// empty folder, a fan of five files, a fan of forty — inside its own window,
/// which covers the whole screen at level 20 before any click, so not one
/// window came or went with them, and that window kept every key the window
/// server gives (Tart, 20261016-141357Z, -142347Z and -143757Z; a runner, run
/// 38915483520). The application from before comes back after `answerSeconds`
/// with such a stack on screen, and the stack was gone by the screenshot 5 s
/// after the click in 20 readings of 26 (Tart, 20261016-144410Z; run
/// 38918223759). The Dock's menus are windows of their own, of DockHelper, and
/// are waited for: open 2 s and 5 s after the click until Escape, 14 readings
/// of 14 (the same runs).
public enum KeyboardHandback {
    /// Who closed the panel, as far as the keyboard is concerned.
    public enum Closing: String, Sendable, CaseIterable {
        /// Anything but a click past the panel: Escape, ⌘W, the shortcut.
        case atThePanel
        /// A click past the panel, heard by uDeck's own click monitor: what it
        /// landed on, and whether that comes forward, is not known yet.
        case byAClickHeard
        /// A click past the panel, known by the workspace's news that another
        /// application came forward on it.
        case byAClickThatBroughtAnotherForward
        /// A window of uDeck's own opening in the panel's place — Settings, from
        /// the panel's gear, the status item or a notice about an update. It
        /// takes the front, so nothing comes back over it: brought back as an
        /// Escape brings it back, the Finder's window came up over Settings
        /// opened from the gear (the operator, 2026-11-18: «настройки не
        /// становятся активным окном»; the lab, run 44291798885).
        case forAWindowOfUDeck
        /// The cursor left a held panel (`HeldPanelLeave`): the operator went
        /// back to what they were doing, which has the keyboard back — even
        /// though the panel will come back whole.
        case byThePointerLeaving
    }

    /// What becomes of the application from before.
    public enum Handback: String, Sendable {
        /// It stays where it is, and whatever is in front keeps the keyboard.
        case leave
        /// It comes back now.
        case restore
        /// It comes back once the click has answered (`afterTheClick`): not if
        /// another application comes forward, not while a window the click
        /// opened is on screen, and after `answerSeconds` if neither happens.
        case restoreUnlessAnotherComesForward
    }

    /// How long a click past the panel heard by the click monitor is given to
    /// answer — an application coming forward, or a window opening — before the
    /// application from before comes back.
    ///
    /// The news of an application was measured 53 to 141 ms behind the monitor
    /// on a GitHub runner (runs 38243017720 and 38288544383), and once 232 ms
    /// behind the click in a whole lab run. A window takes longer when the
    /// process drawing it has to start first: the Dock's menu came 255 ms after
    /// a right click with DockHelper already running, and 1251 and 1353 ms after
    /// it with DockHelper started by that click (Tart, 20261016-141357Z,
    /// -142347Z and -140156Z). Two seconds is above all of them; it is chosen,
    /// not measured, and it is also how long a click that answers nothing — the
    /// Dock's separator — leaves the keyboard with nobody.
    public static let answerSeconds: TimeInterval = 2

    public static func handback(after reason: CollapseReason, closing: Closing, uDeckIsInFront: Bool) -> Handback {
        guard uDeckIsInFront else { return .leave }
        // The one interruption that is not another application coming forward.
        if closing == .byThePointerLeaving { return .restore }
        guard reason == .dismissed else { return .leave }
        switch closing {
        case .atThePanel, .byThePointerLeaving: return .restore
        case .byAClickHeard: return .restoreUnlessAnotherComesForward
        case .byAClickThatBroughtAnotherForward, .forAWindowOfUDeck: return .leave
        }
    }

    // MARK: - What the click opened

    /// A window on screen, as the window server describes any window to any
    /// application without asking a permission: whose it is, how high it floats
    /// and where it is — never its title or anything in it.
    public struct Window: Equatable, Sendable {
        /// The window server's number for it, which no other window has while
        /// it lives.
        public var number: UInt32
        /// The process it belongs to.
        public var ownerPID: Int32
        /// That process's name, which the window server gives without a
        /// permission too.
        public var ownerName: String
        /// Its window level: 0 is where applications' ordinary windows are; the
        /// Dock's own window is at 20 and the menus DockHelper draws for it at
        /// 101.
        public var layer: Int
        /// Where it is, in AppKit's screen coordinates — the ones a click's
        /// location comes in (`QuartzCoordinates`).
        public var bounds: CGRect

        public init(number: UInt32, ownerPID: Int32, ownerName: String, layer: Int, bounds: CGRect) {
            self.number = number
            self.ownerPID = ownerPID
            self.ownerName = ownerName
            self.layer = layer
            self.bounds = bounds
        }
    }

    /// A click past the panel that uDeck's click monitor heard before any news
    /// of it, and what was on screen before it.
    public struct HeardClick: Equatable, Sendable {
        /// Where the button went down, in AppKit's screen coordinates.
        public var point: CGPoint
        /// The windows on screen before the click, by number: read when uDeck
        /// last took the keyboard, which is before any click that can close the
        /// panel. Not when the monitor hears the click: that can come hundreds
        /// of milliseconds after the button (`ApplicationSwitch.LastHeard`),
        /// later than the Dock's menu (255 ms).
        public var before: Set<UInt32>
        /// uDeck's own process, whose windows the click did not open.
        public var uDeck: Int32
        /// The application waiting to come back, whose windows would come back
        /// with it and are not something the click opened.
        public var earlier: Int32

        public init(point: CGPoint, before: Set<UInt32>, uDeck: Int32, earlier: Int32) {
            self.point = point
            self.before = before
            self.uDeck = uDeck
            self.earlier = earlier
        }
    }

    /// How far from the click a window that was not there before it may be and
    /// still be what the click opened, in points. The Dock's menu was measured
    /// 41 points above a click on the middle of its icon, and the highlight
    /// DockHelper puts over the icon covers the click itself (Tart,
    /// 20261016-140156Z); the rest is room for a larger Dock. Chosen.
    public static let aroundTheClick: CGFloat = 100

    /// How often the windows on screen are read until the click has answered.
    /// A reading took 0.6 to 1.7 ms at the median in a Tart guest, and up to
    /// 297 ms once (20261016-141357Z and -142347Z). Chosen.
    public static let windowsPollSeconds: TimeInterval = 0.1

    /// The windows a click past the panel opened that are on screen now: another
    /// process's — neither uDeck's nor the application waiting to come back, nor
    /// the window server's own — not on screen before the click, and under the
    /// click or within `aroundTheClick` of it.
    ///
    /// The window server's own windows answer no click: on a GitHub runner its
    /// `StatusIndicator`, the dot by the clock that says the screen is being
    /// recorded, came and went every few seconds while the lab took its
    /// screenshots (run 38915483520), and one that came after uDeck took the
    /// keyboard would have held the handback for as long as it stayed.
    public static func opened(by click: HeardClick, among windows: [Window]) -> [Window] {
        windows.filter { window in
            window.ownerPID != click.uDeck
                && window.ownerPID != click.earlier
                && window.ownerName != windowServer
                && !click.before.contains(window.number)
                && distance(from: click.point, to: window.bounds) <= aroundTheClick
        }
    }

    /// The name the window server's own process goes by among the owners of
    /// windows.
    public static let windowServer = "Window Server"

    /// How far a point is from a rectangle: 0 inside it or on its edge.
    static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// What a click past the panel heard before any news of it comes to so far.
    public enum AfterTheClick: String, Sendable {
        /// Nothing yet: no application has come forward and nothing the click
        /// opened is on screen, and the click still has time to answer.
        case waitForAnAnswer
        /// A window the click opened is on screen: a menu of the Dock, another
        /// application's panel that took no front.
        case waitForWhatItOpened
        /// What the click opened has gone, or it opened nothing in
        /// `answerSeconds`: the application from before comes back.
        case restore
    }

    /// `waited` seconds after uDeck let go on the click, with `opened` what the
    /// click opened that is on screen now (`opened(by:among:)`) and
    /// `openedBefore` whether any reading before this one found something. An
    /// application coming forward is the other answer, and ends the wait before
    /// this is asked.
    public static func afterTheClick(waited: TimeInterval, opened: [Window], openedBefore: Bool) -> AfterTheClick {
        if !opened.isEmpty { return .waitForWhatItOpened }
        if openedBefore { return .restore }
        return waited < answerSeconds ? .waitForAnAnswer : .restore
    }

    // MARK: - The panel shown again

    /// Whom the panel, shown, takes the keyboard from.
    public enum TakesTheKeyboard<Application> {
        /// Nobody: uDeck has it already, and whoever it took it from last time
        /// is still the one to give it back to.
        case alreadyUDecks
        /// This application — none, when nothing is in front — which is the one
        /// to come back when the panel goes.
        case from(Application?)
    }

    /// Whom showing the panel takes the keyboard from: the application the
    /// workspace names in front, unless that is uDeck.
    ///
    /// Except while a click past the panel waits for its answer
    /// (`afterTheClick`): uDeck has let go of the keyboard, nothing has come
    /// back yet, and the workspace goes on naming uDeck in front — every
    /// handback after a click on the Dock's separator or its stack said "with
    /// uDeck in front" two seconds after uDeck let go (Tart, 20261016-144410Z;
    /// run 38918223759). The keyboard is with nobody then, and a panel shown in
    /// that time, by the shortcut or the gesture, takes it from the application
    /// `waiting` to come back, which comes back when the panel goes. Taken for
    /// uDeck in front, the panel took the keyboard from nobody and its closing
    /// gave it back to nobody. With nothing named in front at all, the same:
    /// the application waiting, rather than nobody.
    public static func takesTheKeyboard<Application>(
        front: Application?, frontIsUDeck: Bool, waiting: Application?
    ) -> TakesTheKeyboard<Application> {
        guard frontIsUDeck else { return .from(front ?? waiting) }
        guard let waiting else { return .alreadyUDecks }
        return .from(waiting)
    }
}

extension KeyboardHandback.TakesTheKeyboard: Equatable where Application: Equatable {}

/// The panel's state, and the rules that move it between phases.
///
/// The one rule this exists to guarantee: **once the panel is held, the cursor
/// leaving never closes it.** Everything else is detail. A panel that closes
/// itself while the operator is typing into it loses whatever was typed, and
/// the keystrokes after that go to whatever was frontmost before — which, on
/// this machine, is usually a shell with a live session in it.
public struct PanelState: Equatable, Sendable {
    public private(set) var phase: PanelPhase

    /// The phase to come back to after an interruption. Only meaningful while
    /// collapsed with `collapseReason == .interrupted`.
    public private(set) var restorePhase: PanelPhase

    public private(set) var collapseReason: CollapseReason

    /// Set when the panel wants Escape handled by the focused field rather than
    /// by itself. The host reads it to know that the event was consumed.
    public private(set) var lastEventWasConsumedByField: Bool

    public init(
        phase: PanelPhase = .collapsed,
        restorePhase: PanelPhase = .open,
        collapseReason: CollapseReason = .dismissed
    ) {
        self.phase = phase
        self.restorePhase = restorePhase
        self.collapseReason = collapseReason
        self.lastEventWasConsumedByField = false
    }

    /// Applies an event and returns whether the phase changed.
    @discardableResult
    public mutating func apply(_ event: PanelEvent, collapseOnAppSwitch: Bool = true,
                               heldLeave: HeldPanelLeave = .stays) -> Bool {
        let before = phase
        lastEventWasConsumedByField = false

        switch event {
        case .revealRequested:
            guard phase == .collapsed else { break }
            // An interrupted panel comes back in the phase it was interrupted
            // in. Not "exactly as it was left, content and all", which is what
            // this comment used to claim and was not true: the panel's content
            // is a view, and a collapse takes the view down with it. Anything
            // that has to survive lives outside the view, in `ShellState` — a
            // half-typed tab name, for instance. A dismissed panel starts over
            // from a peek, because the operator said they were done with it.
            phase = collapseReason == .interrupted ? restorePhase : .peek

        case .pointerLeft:
            // The whole typing-safety rule, and `PanelPhase` is where it is
            // stated: the controller asks the same question before it times a
            // departure at all. A held panel the operator wants back as it was
            // goes as an interruption, which is what brings it back whole.
            guard phase.isDismissibleByPointer(heldLeave) else { break }
            collapse(reason: phase == .open && heldLeave == .backAsItWas ? .interrupted : .dismissed)

        case .interacted:
            if phase == .peek { phase = .open }

        case .escape(let isEditingText):
            if isEditingText {
                // The field gives up focus; the panel and the text stay.
                lastEventWasConsumedByField = true
            } else if phase != .collapsed {
                collapse(reason: .dismissed)
            }

        case .closeRequested:
            if phase != .collapsed { collapse(reason: .dismissed) }

        case .toggleFullscreen:
            switch phase {
            case .fullscreen: phase = .open
            case .open, .peek: phase = .fullscreen
            case .collapsed: break
            }

        case .otherAppActivated:
            guard collapseOnAppSwitch, phase != .collapsed else { break }
            collapse(reason: .interrupted)

        case .screenLost:
            if phase != .collapsed { collapse(reason: .interrupted) }
        }

        return phase != before
    }

    private mutating func collapse(reason: CollapseReason) {
        // Only a panel that was being worked in is worth restoring. A peek
        // interrupted by an application switch has nothing in it yet, and
        // bringing it back as a full working panel would be a much bigger
        // gesture than the one the operator made.
        if phase.isHeld {
            restorePhase = phase
            collapseReason = reason
        } else {
            collapseReason = .dismissed
        }
        phase = .collapsed
    }
}
