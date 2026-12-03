import CoreGraphics
import Foundation
import UDeckPluginFormat

/// What a width draws (picker3/5): the rail up to 100 points, names and
/// marks up to 240, everything past it.
public enum SideLayout: Equatable, Sendable {
    case rail, names, full

    public static let railWidth: CGFloat = 42
    /// Let go narrower than this, it goes back to the rail.
    public static let snap: CGFloat = 120
    /// The width a double-click opens it to the first time.
    public static let opened: CGFloat = 280

    public static func of(_ width: CGFloat) -> SideLayout {
        width <= 100 ? .rail : width < 240 ? .names : .full
    }

    /// What a card's content keeps beside a side that makes room for it;
    /// with less, a widened list is drawn over the content instead (picker3:
    /// «narrow card → overlay»; lab 11-30: a 270-point feed cut its field).
    public static let contentRoom: CGFloat = 360

    /// Whether a side `width` wide on a card `cardWidth` wide is drawn over
    /// the content rather than beside it: when what it leaves is less than
    /// `contentRoom` and it is wider than the rail.
    public static func floats(_ width: CGFloat, cardWidth: CGFloat) -> Bool {
        width > railWidth && cardWidth - width - 7 < contentRoom
    }

    /// The width drawn: the one chosen, within what the card allows now — a
    /// card made narrower after does not push the list past its edge.
    public static func shown(_ width: CGFloat, widest: CGFloat) -> CGFloat {
        min(width, max(widest, railWidth))
    }

    /// Where a drag that ends at `width` leaves it: back to the rail below
    /// `snap`, at most `widest`.
    public static func settled(_ width: CGFloat, widest: CGFloat) -> CGFloat {
        width < snap ? railWidth : min(width, max(widest, railWidth))
    }

    /// The width a window's side starts at, or goes to on a double-click.
    public static func toggled(_ width: CGFloat, last: CGFloat?, widest: CGFloat) -> CGFloat {
        width > railWidth ? railWidth : min(max(last ?? opened, snap), max(widest, railWidth))
    }

    /// The least a column of the board takes: a chat's name beside how long
    /// ago it was.
    public static let boardLeast: CGFloat = 200
    public static let boardGap: CGFloat = 8

    /// How wide each of the board's `count` columns is on `width`: they share
    /// it while each keeps `boardLeast`; with more they go past the edge, to
    /// be scrolled to.
    public static func boardColumn(of count: Int, on width: CGFloat) -> CGFloat {
        guard count > 0 else { return boardLeast }
        return max(boardLeast, ((width - boardGap * CGFloat(count - 1)) / CGFloat(count)).rounded(.down))
    }

    /// The sections with what `query` finds — by name, any case — the ones
    /// with nothing found left out; with no query, all of them.
    public static func filtered(_ side: CardSide, query: String) -> [SideSection] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return side.sections }
        return side.sections.compactMap { section in
            var found = section
            found.items = section.items.filter { $0.text.localizedCaseInsensitiveContains(query) }
            return found.items.isEmpty ? nil : found
        }
    }

    /// The chat on `side` whose question is `id`.
    public static func asking(_ id: String, on side: CardSide) -> SideItem? {
        side.sections.lazy.flatMap(\.items).first { $0.ask?.id == id }
    }

    public static func key(_ section: SideSection, _ index: Int) -> String { "\(index)·" + section.title }
}
