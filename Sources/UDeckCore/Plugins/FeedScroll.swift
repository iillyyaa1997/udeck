import Foundation

/// Where a feed's scroll view stands against what it holds. Pure, so that it
/// is tested here rather than through the panel. Past its end is the black
/// stretch: an offset kept from a longer feed, nothing drawn under the card's
/// title (the operator, 11-28, 11-30 and 12-01); much shorter at once is how
/// a feed gets there.
public enum FeedScroll {
    /// How far past the end of what it holds a scroll view may stand — as a
    /// bounce at the bottom does — before it is past it.
    public static let past: Double = 40
    /// How much shorter at once is more than its entries measured as they are
    /// drawn: a screenful, and never less than this.
    public static let shorter: Double = 120

    /// Scrolled past the end of what it holds by more than `past`.
    public static func isPastTheEnd(offset: Double, contentHeight: Double, visibleHeight: Double) -> Bool {
        offset > max(0, contentHeight - visibleHeight) + past
    }

    /// What it holds grew shorter at once by more than it shows, and by more
    /// than `shorter`.
    public static func grewMuchShorter(from old: Double, to now: Double, visibleHeight: Double) -> Bool {
        old - now > max(shorter, visibleHeight)
    }

    /// What it shows, as the log says it, in the same words for every reason.
    public static func measures(entries: Int, contentHeight: Double, offset: Double, visibleHeight: Double,
                                following: Bool) -> String {
        "\(entries) entries, \(points(contentHeight)) pt tall, scrolled \(points(offset)) in \(points(visibleHeight)), following \(following)"
    }

    private static func points(_ value: Double) -> Int {
        value.isFinite ? Int(value.rounded(.towardZero)) : 0
    }
}
