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

    /// A section as the list draws it (Q288 «1», Q289 «1»): a part of
    /// another right after that one, indented; a section's count with its
    /// parts'; the pinned ones headed «Закреплённые», a line after them.
    public struct Shown: Equatable, Sendable {
        public var section: SideSection
        /// Drawn as a part of the section above it.
        public var part: Bool
        /// Its items and its parts' items.
        public var count: Int
        /// «Закреплённые» is said above it.
        public var pinsBegin = false
        /// A line under it and its parts: the pinned end there.
        public var pinsEnd = false
    }

    /// `sections` in the list's order: each with its parts after it — one
    /// level: a part of a part, or of a section not among them, is one of
    /// its own. The pinned are headed only when some are not.
    public static func nested(_ sections: [SideSection]) -> [Shown] {
        let tops = sections.filter { section in
            guard let parent = section.parent else { return true }
            return !sections.contains { $0.parent == nil && $0.title == parent && $0.title != section.title }
        }
        var shown: [Shown] = []
        for top in tops {
            let parts = top.parent == nil ? sections.filter { $0.parent == top.title && $0.title != top.title } : []
            shown.append(Shown(section: top, part: false, count: top.items.count + parts.reduce(0) { $0 + $1.items.count }))
            shown += parts.map { Shown(section: $0, part: true, count: $0.items.count) }
        }
        let pinned = shown.indices.filter { !shown[$0].part && shown[$0].section.pinned == true }
        let others = shown.contains { !$0.part && $0.section.pinned != true }
        if let first = pinned.first, others {
            shown[first].pinsBegin = true
            // The last pinned one's parts end with it.
            let last = pinned.last ?? first
            var end = last
            while end + 1 < shown.count, shown[end + 1].part { end += 1 }
            shown[end].pinsEnd = true
        }
        return shown
    }
}
