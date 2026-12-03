import CoreGraphics

/// How tall a grid row is drawn.
public enum GridRows {
    /// The row height that shows a tab's `rows` in `available` points: the
    /// tab fills the panel exactly and does not scroll — whatever the screen,
    /// the density or the text size (11-26: an 8-row card was some 20 points
    /// taller than the panel, and its top or its bottom was cut off). Rows
    /// that fit with room to spare are the theme's, stretched to fill; more
    /// rows than fit are shrunk, down to `smallest` of the theme's — a layout
    /// taller still scrolls, as every layout did before.
    public static func height(available: CGFloat, rows: Int, nominal: CGFloat, spacing: CGFloat,
                              smallest: CGFloat = 0.5) -> CGFloat {
        guard available > 0, nominal > 0 else { return nominal }
        let fitting = max(1, Int(((available + spacing) / (nominal + spacing)).rounded(.down)))
        let shown = max(1, rows, fitting)
        let height = (available - spacing * CGFloat(shown - 1)) / CGFloat(shown)
        return max(nominal * smallest, height)
    }

    /// Whether `window` is drawn down to the bottom of the panel, however tall
    /// that was dragged: nothing is under it, and by the theme's rows it goes
    /// most of the way down a panel nobody dragged, `usual` points tall. A
    /// chat grows with the panel then — its ten rows ended where the eleventh
    /// began, and a panel dragged lower was empty under them — while a clock
    /// of three stays one. A card the person made shorter stays so
    /// (`GridWindow.isShort`).
    public static func reachesBottom(_ window: GridWindow, among windows: [GridWindow],
                                     nominal: CGFloat, spacing: CGFloat, usual: CGFloat) -> Bool {
        guard usual > 0, window.isShort != true, !window.place.isAway else { return false }
        let end = window.row + window.height
        guard !windows.contains(where: {
            $0.id != window.id && $0.row >= end && $0.columnRange.overlaps(window.columnRange)
        }) else { return false }
        return CGFloat(end) * (nominal + spacing) >= usual * 0.7
    }
}
