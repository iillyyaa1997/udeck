import CoreGraphics
import Foundation
import Testing
@testable import UDeckCore

@Suite("The tabs beside the notch, each with a size of its own (Q280 «3»)")
struct PanelBandTests {
    func geometry(_ screen: ScreenSnapshot, _ size: PanelSize? = nil) -> PanelGeometry {
        PanelGeometry(screen: screen, tuning: GestureTuning(), metrics: PanelMetrics(), openSize: size)
    }

    @Test("with a notch the middle is kept free for it, as wide on a panel of any width; without one nothing is")
    func gap() throws {
        let screen = ScreenFixtures.builtInNotched
        let notch = try #require(screen.notchRect)
        let narrow = geometry(screen, PanelSize(width: 500, height: 400)), wide = geometry(screen, PanelSize(width: 1200, height: 700))
        for geometry in [narrow, wide] {
            let band = try #require(geometry.topBand(for: .open))
            #expect(band.height == geometry.topOverhang)
            #expect(band.hidden == geometry.metrics.topEdgeBleed)
            #expect(band.gap == notch.width + 2 * PanelBand.besideTheNotch)
            // Where the tabs end, from the notch: the same on both panels.
            let width = geometry.openFrame.width
            let end = geometry.openFrame.minX + 12 + band.side(of: width, inset: 12)
            #expect(abs(end - (notch.midX - band.gap / 2)) < 1, "the tabs end beside the notch on a panel \(width) wide")
        }
        let external = try #require(geometry(ScreenFixtures.externalMain).topBand(for: .open))
        #expect(external.gap == 0)
    }

    @Test("full screen's band is under the menu bar: no notch in it, none of it off the screen")
    func fullscreen() throws {
        let band = try #require(geometry(ScreenFixtures.builtInNotched).topBand(for: .fullscreen))
        #expect(band.gap == 0 && band.hidden == 0)
    }

    @Test("a menu bar the system hides, on a screen without a notch, leaves no room for the tabs: a row of their own")
    func hiddenMenuBar() {
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let screen = ScreenSnapshot(id: "bare", name: "Bare", frame: frame, visibleFrame: frame, backingScale: 1,
                                    safeAreaTop: 0, auxiliaryTopLeft: nil, auxiliaryTopRight: nil)
        #expect(geometry(screen).topBand(for: .open) == nil)
        #expect(PanelBand(height: 24, hidden: 2, notch: nil) != nil)
        #expect(PanelBand(height: 23, hidden: 2, notch: nil) == nil)
    }

    @Test("a tab's size is its own on each screen; another tab's and another screen's are not touched")
    func ownSize() {
        let big = PanelSize(width: 1000, height: 700), small = PanelSize(width: 450, height: 300)
        var sizes = TabPanelSizes.setting(big, screen: "a", tab: "chats", tabs: ["chats", "notes"], in: nil)
        sizes = TabPanelSizes.setting(small, screen: "a", tab: "notes", tabs: ["chats", "notes"], in: sizes)
        sizes = TabPanelSizes.setting(small, screen: "b", tab: "chats", tabs: ["chats", "notes"], in: sizes)
        #expect(TabPanelSizes.size(in: sizes, screen: "a", tab: "chats") == big)
        #expect(TabPanelSizes.size(in: sizes, screen: "a", tab: "notes") == small)
        #expect(TabPanelSizes.size(in: sizes, screen: "b", tab: "chats") == small)
        #expect(TabPanelSizes.size(in: sizes, screen: "b", tab: "notes") == nil)
        sizes = TabPanelSizes.setting(nil, screen: "a", tab: "chats", tabs: ["chats", "notes"], in: sizes)
        #expect(TabPanelSizes.size(in: sizes, screen: "a", tab: "chats") == nil, "put back: the screen's own")
        #expect(TabPanelSizes.size(in: sizes, screen: "a", tab: "notes") == small)
    }

    @Test("0.9.42's one size is every tab's until one is put back: that one takes the screen's own, the others keep it")
    func ofTheReleaseBefore() {
        let old = ["a": PanelSize(width: 900, height: 600)]
        #expect(TabPanelSizes.size(in: old, screen: "a", tab: "chats") == old["a"])
        let dragged = TabPanelSizes.setting(PanelSize(width: 500, height: 300), screen: "a", tab: "notes", tabs: ["chats", "notes"], in: old)
        #expect(TabPanelSizes.size(in: dragged, screen: "a", tab: "chats") == old["a"])
        let back = TabPanelSizes.setting(nil, screen: "a", tab: "notes", tabs: ["chats", "notes", "new"], in: dragged)
        #expect(TabPanelSizes.size(in: back, screen: "a", tab: "notes") == nil)
        #expect(TabPanelSizes.size(in: back, screen: "a", tab: "chats") == old["a"])
        #expect(TabPanelSizes.size(in: back, screen: "a", tab: "new") == old["a"])
    }

    @Test("a tab that is gone takes its sizes with it; a screen's id may have a slash")
    func pruned() {
        var sizes = TabPanelSizes.setting(PanelSize(width: 700, height: 500), screen: "dock/1", tab: "gone", tabs: ["gone", "kept"], in: nil)
        sizes = TabPanelSizes.setting(PanelSize(width: 800, height: 500), screen: "dock/1", tab: "kept", tabs: ["gone", "kept"], in: sizes)
        sizes = TabPanelSizes.setting(PanelSize(width: 810, height: 500), screen: "dock/1", tab: "kept", tabs: ["kept"], in: sizes)
        #expect(sizes == ["dock/1/kept": PanelSize(width: 810, height: 500)])
        #expect(TabPanelSizes.setting(nil, screen: "dock/1", tab: "kept", tabs: ["kept"], in: sizes) == nil, "none left: none written")
    }

    @Test("another tab's size: the window holds both while it changes, the panel's top and middle stay, and it ends as the panel")
    func changes() throws {
        let screen = ScreenFixtures.builtInNotched
        let big = geometry(screen, PanelSize(width: 1000, height: 700)), small = geometry(screen, PanelSize(width: 450, height: 300))
        for (from, to) in [(big, small), (small, big)] {
            let was = from.settledWindowFrame(for: .open)
            let plan = PanelTransition.plan(from: .open, to: .open, currentWindowFrame: was, geometry: to, metrics: PanelMetrics(),
                                            animated: true, leaving: was)
            #expect(plan.stageFrame.contains(was) && plan.stageFrame.contains(to.windowFrame(for: .open)))
            // What is drawn first, on the screen: where the panel was.
            let first = plan.restatedPanelRect ?? CGRect(origin: .zero, size: was.size)
            let onScreen = CGRect(x: plan.stageFrame.minX + first.minX, y: plan.stageFrame.maxY - first.maxY,
                                  width: first.width, height: first.height)
            #expect(abs(onScreen.minX - was.minX) < 1 && abs(onScreen.maxY - was.maxY) < 1 && abs(onScreen.width - was.width) < 1)
            // And last: the tab's own size, hung from the same top, centred where it was.
            let last = CGRect(x: plan.stageFrame.minX + plan.panelRect.minX, y: plan.stageFrame.maxY - plan.panelRect.maxY,
                              width: plan.panelRect.width, height: plan.panelRect.height)
            #expect(last == to.openFrame)
            #expect(abs(last.midX - onScreen.midX) < 1 && abs(last.maxY - onScreen.maxY) < 1)
            #expect(plan.settledWindowFrame == to.settledWindowFrame(for: .open))
        }
    }
}
