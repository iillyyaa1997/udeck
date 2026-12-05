import Foundation
import Testing
@testable import UDeckCore

@Suite("A menu open, for the gesture")
struct MenuTrackingTests {
    @Test("not said begun: no menu, and the screen is not asked")
    func notSaid() {
        var asked = 0
        #expect(!MenuTracking.isOpen(said: false, since: 10, now: 100) { asked += 1; return true })
        #expect(asked == 0)
    }

    @Test("said begun a moment ago: believed, the screen not asked — its window may not be there yet")
    func believedAtFirst() {
        var asked = 0
        #expect(MenuTracking.isOpen(said: true, since: 100, now: 100.4) { asked += 1; return false })
        #expect(MenuTracking.isOpen(said: true, since: 100, now: 100.99) { asked += 1; return false })
        #expect(asked == 0)
    }

    @Test("said begun past the grace: open only with a menu's window on screen — 12-05's three minutes with none let go")
    func heldAgainstTheScreen() {
        #expect(MenuTracking.isOpen(said: true, since: 100, now: 101) { true })
        #expect(!MenuTracking.isOpen(said: true, since: 100, now: 101) { false })
        #expect(!MenuTracking.isOpen(said: true, since: 0, now: 190) { false })
    }

    @Test("said begun with no moment known: believed, as before")
    func noMoment() {
        #expect(MenuTracking.isOpen(said: true, since: nil, now: 1_000) { false })
    }

    @Test("a menu's window is one at the pop-up menu level; the menu bar's and the windows' are not")
    func menuWindows() {
        // What this Mac had on screen with an NSMenu open (12-05): the desktop, windows, the menu bar, its items, the menu.
        #expect(MenuTracking.anyMenu(layers: [-2147483601, 0, 0, 24, 25, 25, 101, 2147483630], menuLevel: 101))
        #expect(!MenuTracking.anyMenu(layers: [-2147483601, 0, 0, 24, 25, 25, 2147483630], menuLevel: 101))
        #expect(!MenuTracking.anyMenu(layers: [], menuLevel: 101))
    }
}
