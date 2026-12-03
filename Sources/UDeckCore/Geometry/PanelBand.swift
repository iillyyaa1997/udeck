import CoreGraphics

/// The band the open panel has above its content: what the screen keeps at its
/// top — the menu bar, a notch — and the panel reaches over
/// (`PanelGeometry.topOverhang`). It was empty until the tabs and the panel's
/// buttons moved into it (Q280 «3»): they stand beside the notch, the tabs on
/// its left, and so stay under the pointer when another tab makes the panel
/// wider or narrower; the cards have a row more.
public struct PanelBand: Equatable, Sendable {
    /// As high as the panel reaches above its content.
    public let height: CGFloat
    /// How much of that is off the screen's top edge.
    public let hidden: CGFloat
    /// What the middle keeps free: the notch and a little on both its sides, 0 without one.
    public let gap: CGFloat

    /// The least height that a tab can be read and pressed in.
    public static let least: CGFloat = 22
    /// Between the notch and what stands beside it.
    public static let besideTheNotch: CGFloat = 8

    /// Nil when the screen keeps too little at its top — a menu bar hidden by
    /// the system, on a screen without a notch: the tabs have a row of their own.
    public init?(height: CGFloat, hidden: CGFloat, notch: CGFloat?) {
        guard height - hidden >= Self.least else { return nil }
        self.height = height
        self.hidden = hidden
        gap = notch.map { $0 + 2 * Self.besideTheNotch } ?? 0
    }

    /// How wide each side of the notch is in a panel `width` wide, `inset` from its edges.
    public func side(of width: CGFloat, inset: CGFloat) -> CGFloat {
        max(0, (width - gap) / 2 - inset)
    }
}

extension PanelGeometry {
    /// The open panel's band on this screen; full screen's is below the menu
    /// bar, with no notch in it and nothing of it off the screen.
    public func topBand(for phase: PanelPhase) -> PanelBand? {
        phase == .fullscreen
            ? PanelBand(height: topOverhang, hidden: 0, notch: nil)
            : PanelBand(height: topOverhang, hidden: metrics.topEdgeBleed, notch: screen.notchRect?.width)
    }
}
