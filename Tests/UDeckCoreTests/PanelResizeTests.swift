import CoreGraphics
import Foundation
import Testing
@testable import UDeckCore

@Suite("The open panel's size, dragged (Q271 «1»)")
struct PanelResizeTests {
    let limits = PanelResize.Limits(min: CGSize(width: 420, height: 260), max: CGSize(width: 1728, height: 900))
    let start = CGSize(width: 800, height: 600)

    @Test("the bottom: taller, down only; a side: wider by twice the drag, as the other side goes as far; a corner: both")
    func handles() {
        #expect(PanelResize.size(from: start, dragging: .bottom, by: CGSize(width: 30, height: 50), within: limits)
            == CGSize(width: 800, height: 650))
        #expect(PanelResize.size(from: start, dragging: .right, by: CGSize(width: 40, height: 9), within: limits)
            == CGSize(width: 880, height: 600))
        #expect(PanelResize.size(from: start, dragging: .left, by: CGSize(width: -40, height: 0), within: limits)
            == CGSize(width: 880, height: 600), "the left edge dragged left widens it as much")
        #expect(PanelResize.size(from: start, dragging: .left, by: CGSize(width: 40, height: 0), within: limits)
            == CGSize(width: 720, height: 600))
        #expect(PanelResize.size(from: start, dragging: .bottomRight, by: CGSize(width: 10, height: -20), within: limits)
            == CGSize(width: 820, height: 580))
        #expect(PanelResize.size(from: start, dragging: .bottomLeft, by: CGSize(width: -10, height: 20), within: limits)
            == CGSize(width: 820, height: 620))
    }

    @Test("within the screen's limits, in whole points; the size said as «880 × 600»")
    func limited() {
        #expect(PanelResize.size(from: start, dragging: .bottom, by: CGSize(width: 0, height: -900), within: limits).height == 260)
        #expect(PanelResize.size(from: start, dragging: .right, by: CGSize(width: 2000, height: 0), within: limits).width == 1728)
        #expect(PanelResize.size(from: start, dragging: .bottom, by: CGSize(width: 0, height: 10.4), within: limits).height == 610)
        #expect(PanelResize.label(CGSize(width: 880, height: 600)) == "880 × 600")
        let upsideDown = PanelResize.Limits(min: CGSize(width: 500, height: 300), max: CGSize(width: 400, height: 200))
        #expect(upsideDown.max == CGSize(width: 500, height: 300), "a screen smaller than the minimum: the minimum")
    }

    @Test("a size chosen for a screen: its open frame that wide, its content that tall, centred under the notch; none, the metrics' own")
    func geometry() {
        let screen = ScreenFixtures.builtInNotched
        let plain = PanelGeometry(screen: screen, tuning: GestureTuning(), metrics: PanelMetrics())
        let chosen = PanelGeometry(screen: screen, tuning: GestureTuning(), metrics: PanelMetrics(),
                                   openSize: PanelSize(width: 900, height: 500))
        #expect(plain.openContentSize == plain.defaultOpenSize)
        #expect(chosen.openContentSize == CGSize(width: 900, height: 500))
        #expect(chosen.openFrame.width == 900)
        #expect(chosen.openFrame.height == 500 + chosen.topOverhang)
        #expect(abs(chosen.openFrame.midX - chosen.anchor.midX) < 0.5, "centred under the notch")
        #expect(chosen.openFrame.maxY == plain.openFrame.maxY, "it hangs from the same top")
        // Chosen on a larger screen: shrunk to fit this one.
        let huge = PanelGeometry(screen: screen, tuning: GestureTuning(), metrics: PanelMetrics(),
                                 openSize: PanelSize(width: 5000, height: 5000))
        #expect(huge.openContentSize.width == screen.frame.width)
        #expect(huge.openContentSize.height == huge.openLimits.max.height)
    }

    @Test("kept in the settings by screen; a file without them reads, and one with a size that does not read costs only the sizes")
    func settings() throws {
        var settings = AppSettings()
        settings.openPanelSizes = ["builtin": PanelSize(width: 900, height: 500)]
        let data = try JSONEncoder().encode(settings)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(back.openPanelSizes?["builtin"] == PanelSize(width: 900, height: 500))
        let without = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(without.openPanelSizes == nil)
        let broken = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"openPanelSizes":{"builtin":"wide"},"textSize":14}"#.utf8))
        #expect(broken.openPanelSizes == nil && broken.textSize == 14)
    }
}
