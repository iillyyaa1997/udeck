import AppKit
import SwiftUI
import UDeckCore
import UniformTypeIdentifiers

/// The rows a resident plugin's card may take input with — chips, a feed, an
/// ask, a text field. uDeck draws them; what the person does goes back to the
/// plugin as an event (`send`). Nothing here knows what the plugin is about.

struct ChipsRowView: View {
    let items: [ChipItem]
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(items, id: \.id) { item in
                    Button { send(.select(id: item.id)) } label: {
                        HStack(spacing: 4) {
                            if let state = item.state, state != .ok {
                                Circle().fill(color(state)).frame(width: 6, height: 6)
                            }
                            Text(item.text).lineLimit(1)
                        }
                        .font(theme.chipFont)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(item.selected == true ? Color.accentColor : theme.recess))
                        .foregroundStyle(item.selected == true ? Color.white : theme.text)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("row.chip.\(item.id)")
                }
            }
        }
    }

    private func color(_ state: CardState) -> Color {
        switch state {
        case .warn: theme.warn
        case .crit: .red
        default: theme.dim
        }
    }
}

struct FeedRowView: View {
    let entries: [FeedEntry]
    let theme: DeckTheme
    /// The card's look (the release after 0.9.38): its background, text and
    /// how its entries are drawn.
    @Environment(\.cardLook) private var look
    /// The theme its entries are drawn in, and what is under them: kept out of
    /// `body`, which the compiler could not type-check in time with them in.
    private var drawn: DeckTheme { theme.applying(look) }
    private var underneath: Color { look?.background?.color(theme.ink) ?? theme.backing }
    /// Where the person scrolled it, told to the plugin (`feed`, 0.9.37).
    var send: ((ResidentEvent) -> Void)? = nil
    @State private var openGroups: Set<String> = []
    /// Bumped when the feed is another — none of its last entries is among
    /// the new ones, as when another conversation is shown: the scroll view
    /// starts again, at the newest entry. Kept, the old one's offset showed an
    /// empty stretch of the lazy stack, black (the operator, 11-28).
    @State private var generation = 0
    /// Whether it keeps to the newest entry as entries come: until the person
    /// scrolls away from it, and again once they are back. It followed
    /// always, and what was read above was pulled away from under the eyes
    /// (the operator, 11-28: «чат сдвигается постоянно»).
    @State private var following = true
    /// Where it is scrolled to, how tall it is and what was last said of it:
    /// in an object, not as the view's state (`FeedScrollState`).
    @State private var scroll = FeedScrollState()
    /// What of the entries is drawn.
    @State private var window = FeedWindow()
    /// What the plugin was last told, and the end — its first entry, or its
    /// last — more were asked for at.
    @State private var told: ResidentEvent.FeedEdge = .bottom
    @State private var asked: String?
    @Environment(\.strings) private var strings

    private typealias Ends = FeedScrollState.Ends

    var body: some View {
        let items = FeedLayout.items(entries)
        ScrollViewReader { proxy in
            watched(scrolled(items, proxy), items, proxy)
        }
    }

    /// What it does as entries come and the person scrolls — apart from
    /// `body`, for the type-checker.
    private func watched(_ view: some View, _ items: [FeedLayout.Item], _ proxy: ScrollViewProxy) -> some View {
        view
            .onChange(of: entries.last.map { $0.id + String($0.text.count) + String($0.detail?.count ?? 0) }) {
                if following { proxy.scrollTo("feed-end", anchor: .bottom) }
            }
            // More drawn at an end, less at the other: what is read stays where it was.
            .onChange(of: window) {
                if following {
                    proxy.scrollTo("feed-end", anchor: .bottom)
                } else if let held = scroll.held {
                    proxy.scrollTo(held.item, anchor: held.anchor)
                }
                scroll.held = nil
            }
            .onChange(of: Ends(first: entries.first?.id, last: entries.last?.id, newest: newestSent)) { old, new in
                changed(old: old, new: new, items: items, proxy)
            }
            // Again once the lazy stack has been laid out: on appearing alone
            // it measured entries not drawn yet and stopped half-way.
            .onAppear {
                window.settle(in: items, following: following)
                appeared(proxy)
            }
            .onChange(of: following, initial: true) { _, now in FeedReading.shared.reads(scroll, above: !now) }
            .onDisappear { FeedReading.shared.reads(scroll, above: false) }
    }

    /// The entries in their scroll view, as drawn: kept out of `body`, whose
    /// one expression the compiler could not type-check in time with it in.
    private func scrolled(_ items: [FeedLayout.Item], _ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            stack(items)
        }
        .id(generation)
        // Shown again — back from a window of its own, a tab switched to —
        // it opens on the newest entry: scrolling there on appearing alone
        // landed half-way, the lazy stack not laid out yet. Only where it
        // starts: a short conversation stays at the top, not pushed down.
        .modifier(StartsAtTheBottom())
        .modifier(FeedScrollWatch(
            changed: { changed(to: $0, proxy) },
            scrolling: { now in
                guard scroll.scrolling != now else { return }
                scroll.scrolling = now
                if !now { moved(to: scroll.geometry.edge); lookPastTheEnd(proxy) }
            }))
        .background(RoundedRectangle(cornerRadius: 10).fill(underneath))
        // Reading above the newest: a way back down to it, following again.
        .overlay(alignment: .bottomTrailing) {
            ToNewestButton(shown: !following, theme: theme) {
                following = true
                window = FeedWindow()
                // Held back by the plugin, they are asked of it.
                if !newestSent {
                    told = .bottom
                    asked = nil
                    send?(.feed(at: .bottom, first: nil))
                }
                toTheEnd(proxy)
            }
        }
        // It gives way first: a question or the field under it is never
        // pushed out, nor the title line above.
        .frame(minHeight: 24, maxHeight: .infinity)
    }

    private func stack(_ items: [FeedLayout.Item]) -> some View {
        let drawnItems = window.range(in: items, following: following)
        let first = drawnItems.lowerBound
        let hidden = items[..<first].reduce(entries.first?.before ?? 0) { $0 + $1.entries.count }
        let more = entries.first?.more == true
        // Not lazy: `FeedWindow` says why, and what is drawn of it.
        return VStack(alignment: .leading, spacing: 8) {
            if hidden > 0 || more {
                Button { moved(to: .top) } label: {
                    HStack(spacing: 6) {
                        if first == 0, asked == entries.first?.id { ProgressView().controlSize(.mini) }
                        Text(strings(more ? .feedEarlierMore : .feedEarlier(count: hidden)))
                    }
                    .font(theme.smallFont)
                    .foregroundStyle(theme.dim)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id("feed-start")
            }
            ForEach(items[drawnItems]) { item in
                switch item {
                case .entry(let entry):
                    FeedEntryView(entry: entry, theme: drawn).id(item.id)
                case .tools(let group):
                    ToolGroupView(entries: group, theme: drawn, open: Binding(
                        get: { openGroups.contains(item.id) },
                        set: { if $0 { openGroups.insert(item.id) } else { openGroups.remove(item.id) } }
                    )).id(item.id)
                }
            }
            Color.clear.frame(height: 1).id("feed-end")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
    }

    /// Whether the newest entry is among those the plugin sent, and drawn.
    private var newestSent: Bool { (entries.last?.after ?? 0) == 0 }
    private var newestDrawn: Bool { newestSent && window.end == nil }

    /// Its first or last entry is another: another feed — neither end of the
    /// old one is in it — from its newest; the person's own message — down to
    /// it, following; more at an end asked for — drawn there.
    private func changed(old: Ends, new: Ends, items: [FeedLayout.Item], _ proxy: ScrollViewProxy) {
        let kept = { (id: String?) in id.map { id in entries.contains { $0.id == id } } ?? true }
        if !kept(old.last), !kept(old.first) {
            begin(proxy)
        } else if sentByThePerson(old: old, new: new) {
            following = true
            toTheEnd(proxy)
        } else if !following, let asked {
            if asked == old.first, old.first != new.first { showEarlier() }
            if asked == old.last, old.last != new.last { showLater() }
        }
        window.settle(in: items, following: following)
    }

    /// More of the feed drawn above what is (`FeedWindow`); false with nothing
    /// above it.
    @discardableResult
    private func showEarlier() -> Bool {
        let items = FeedLayout.items(entries)
        let drawn = window.range(in: items, following: following)
        guard window.earlier(in: items, following: following) else { return false }
        scroll.held = (items[drawn.lowerBound].id, .top)
        return true
    }

    /// The same below it.
    @discardableResult
    private func showLater() -> Bool {
        let items = FeedLayout.items(entries)
        let drawn = window.range(in: items, following: false)
        guard !drawn.isEmpty, window.later(in: items) else { return false }
        scroll.held = (items[drawn.upperBound - 1].id, .bottom)
        return true
    }

    /// The person's own message came last: down to it, and to the answer as
    /// it comes (the operator, 11-30: «после отправки сообщения, чат
    /// спустился вниз, и следовал»).
    private func sentByThePerson(old: Ends, new: Ends) -> Bool {
        old.newest && new.newest && new.last != old.last && entries.last?.role == .user
    }

    /// It is scrolled, or tall, otherwise than it was.
    private func changed(to now: FeedGeometry, _ proxy: ScrollViewProxy) {
        let old = scroll.geometry
        guard old != now else { return }
        scroll.geometry = now
        if old.edge != now.edge, scroll.scrolling { moved(to: now.edge) }
        if old.offset != now.offset { scrolled(from: old.offset, to: now.offset) }
        // Much shorter at once — how a feed gets past its end — said in the
        // log; past its end after it, looked at as at any time.
        if old.contentHeight != now.contentHeight { measured(from: old.contentHeight, to: now.contentHeight) }
        lookPastTheEnd(proxy)
        // Less drawn than shows, in a tall card: more of it.
        if now.contentHeight > 0, now.contentHeight < now.visibleHeight + 40 {
            DispatchQueue.main.async { showEarlier() }
        }
    }

    /// Scrolled by the person: up — following stops; down near the end — it
    /// follows again. An answer growing under the eyes is no scroll (the
    /// operator, 11-30: «если вниз опуститься, то автоматически продолжит
    /// следить»).
    private func scrolled(from old: CGFloat, to now: CGFloat) {
        guard scroll.scrolling else { return }
        if now < old - 2 {
            follow(false)
        } else if newestDrawn, scroll.geometry.belowEnd <= FeedScrollWatch.follows {
            follow(true)
        }
    }

    private func follow(_ now: Bool) {
        if following != now { following = now }
    }

    private func appeared(_ proxy: ScrollViewProxy) {
        toTheEnd(proxy)
        checkDrawn(proxy, "appeared")
    }

    /// A moment after it came into view or became another: what it shows,
    /// said in the log; and scrolled past what it holds — the black stretch
    /// seen after a notification (11-30) — started again at its newest entry.
    private func checkDrawn(_ proxy: ScrollViewProxy, _ why: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let empty = !entries.isEmpty && (scroll.geometry.contentHeight < 4 || isPastTheEnd)
            let line = "\(why): \(measures)"
            if empty {
                DeckLog.feedKept("feed drawn empty — \(line); starting it again at its newest entry", error: true)
                generation += 1
                following = true
                toTheEnd(proxy)
            } else {
                DeckLog.feed.notice("feed \(line, privacy: .public)")
            }
        }
    }

    /// What it holds grew much shorter at once — a plugin's feed sent again
    /// with fewer entries, as after it was started again: said in the log,
    /// once for each feed, with where it stood then. 12-01: Agents' card over
    /// a black feed, half an hour after Agents was started again; five lab
    /// runs of shorter feeds and plugins started again did not show it.
    private func measured(from old: CGFloat, to now: CGFloat) {
        guard !scroll.scrolling, FeedScroll.grewMuchShorter(from: old, to: now, visibleHeight: scroll.geometry.visibleHeight) else { return }
        let ends = Ends(first: entries.first?.id, last: entries.last?.id)
        guard scroll.shorterSaid != ends else { return }
        scroll.shorterSaid = ends
        DeckLog.feedKept("feed grew shorter from \(Int(old)) pt: \(measures)")
    }

    /// Scrolled past the end of what it holds — the black stretch — and still
    /// there a moment later, the person not scrolling: said in the log once
    /// each time it gets there. With the person at the newest entry it is
    /// mended there, the scroll view kept; reading above, it is left where it
    /// is — nothing pulled away from under the eyes (the operator, 11-28).
    private func lookPastTheEnd(_ proxy: ScrollViewProxy) {
        guard isPastTheEnd else {
            scroll.pastSeen = false
            return
        }
        guard !scroll.scrolling, !scroll.pastSeen else { return }
        scroll.pastSeen = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard isPastTheEnd, !scroll.scrolling else {
                scroll.pastSeen = false
                return
            }
            guard following else {
                DeckLog.feedKept("feed scrolled past its end — \(measures); read above, left where it is")
                return
            }
            DeckLog.feedKept("feed scrolled past its end — \(measures); mended: to its newest entry", error: true)
            toTheEnd(proxy)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if isPastTheEnd { DeckLog.feedKept("feed still past its end once mended — \(measures)", error: true) }
            }
        }
    }

    private var isPastTheEnd: Bool {
        FeedScroll.isPastTheEnd(offset: scroll.geometry.offset, contentHeight: scroll.geometry.contentHeight,
                                visibleHeight: scroll.geometry.visibleHeight)
    }

    /// What it shows, for the log.
    private var measures: String {
        FeedScroll.measures(entries: entries.count, contentHeight: scroll.geometry.contentHeight, offset: scroll.geometry.offset,
                            visibleHeight: scroll.geometry.visibleHeight, following: following)
    }

    /// Another feed: from its newest entry, following it.
    private func begin(_ proxy: ScrollViewProxy) {
        checkDrawn(proxy, "another feed")
        generation += 1
        following = true
        window = FeedWindow()
        scroll.geometry.edge = .bottom
        if told != .bottom { told = .bottom }
        asked = nil
        toTheEnd(proxy)
    }

    private func toTheEnd(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("feed-end", anchor: .bottom)
        DispatchQueue.main.async { proxy.scrollTo("feed-end", anchor: .bottom) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { proxy.scrollTo("feed-end", anchor: .bottom) }
    }

    /// The person scrolled it to `now`: it follows the newest again only
    /// there, and the plugin is told — at an end of what it sent, once for
    /// each, so that it sends what is past it.
    private func moved(to now: ResidentEvent.FeedEdge) {
        // Left at the bottom, or near it: following again. An answer that
        // grew while the person scrolled down does not count against it.
        if newestDrawn, now == .bottom || scroll.geometry.belowEnd <= FeedScrollWatch.follows { follow(true) }
        // The rest of what the plugin sent first, then what it holds back.
        if now == .top, showEarlier() { return }
        if now == .top, let first = entries.first, (first.before ?? 0) > 0 || first.more == true {
            ask(at: .top, for: first.id)
            return
        }
        if now == .bottom, !newestDrawn {
            if !showLater(), let last = entries.last { ask(at: .bottom, for: last.id) }
            return
        }
        guard now != told else { return }
        told = now
        send?(.feed(at: now, first: entries.first?.id, last: entries.last?.id))
    }

    private func ask(at edge: ResidentEvent.FeedEdge, for entry: String) {
        guard asked != entry else { return }
        asked = entry
        told = edge
        send?(.feed(at: edge, first: entries.first?.id, last: entries.last?.id))
    }
}

/// Where a feed is scrolled to and how tall it is, in whole points.
struct FeedGeometry: Equatable {
    var edge: ResidentEvent.FeedEdge = .bottom
    /// How far the newest entry is below what is shown.
    var belowEnd: CGFloat = 0
    var offset: CGFloat = 0
    /// How tall what it holds is, and the room it is shown in: to tell, and
    /// to mend, a feed drawn empty with entries to show.
    var contentHeight: CGFloat = 0
    var visibleHeight: CGFloat = 0
}

/// What a feed knows of its scrolling (macOS 15 and later; before, it
/// follows always and says nothing). An object, not the view's state: what is
/// measured redraws nothing.
@MainActor final class FeedScrollState {
    struct Ends: Equatable {
        let first: String?
        let last: String?
        /// The newest entry is the last one sent.
        var newest = true
    }

    var geometry = FeedGeometry()
    /// The person is scrolling it.
    var scrolling = false
    /// What to keep in place as more is drawn at an end: an item, and which end.
    var held: (item: String, anchor: UnitPoint)?
    /// Past the end of what it holds: looked at once each time it gets there.
    var pastSeen = false
    /// The feed — its first and last entries — last said in the log to have
    /// grown much shorter at once.
    var shorterSaid: Ends?
}

/// Tells where a feed is scrolled to, and whether the person is scrolling it
/// (macOS 15 and later).
private struct FeedScrollWatch: ViewModifier {
    let changed: (FeedGeometry) -> Void
    let scrolling: (Bool) -> Void
    /// How near an edge counts as at it.
    static let near: CGFloat = 24
    /// How near the end the person may stop and still have it follow.
    static let follows: CGFloat = 80

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content
                .onScrollGeometryChange(for: FeedGeometry.self) { geometry in
                    let visible = geometry.visibleRect
                    let below = geometry.contentSize.height - visible.maxY
                    return FeedGeometry(edge: below <= Self.near ? .bottom : visible.minY <= Self.near ? .top : .middle,
                                        belowEnd: max(0, below).rounded(), offset: geometry.contentOffset.y.rounded(),
                                        contentHeight: geometry.contentSize.height.rounded(), visibleHeight: visible.height.rounded())
                } action: { _, now in
                    changed(now)
                }
                .onScrollPhaseChange { _, phase in
                    scrolling(phase == .interacting || phase == .decelerating || phase == .tracking)
                }
        } else {
            content
        }
    }
}

/// Back to the newest entry, while the person reads above it.
private struct ToNewestButton: View {
    let shown: Bool
    let theme: DeckTheme
    let action: () -> Void
    @Environment(\.strings) private var strings

    var body: some View {
        if shown {
            Button(action: action) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(theme.subtleFill))
                    .overlay(Circle().strokeBorder(theme.line))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(10)
            .help(strings(.feedToNewest))
            .accessibilityIdentifier("feed.toNewest")
        }
    }
}

/// Two or more operations in a row: one quiet line, «4 действия · Bash ×2,
/// Read ×2», that opens to the lines themselves.
private struct ToolGroupView: View {
    let entries: [FeedEntry]
    let theme: DeckTheme
    @Binding var open: Bool
    @Environment(\.strings) private var strings

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(strings(.feedActions(count: entries.count)) + " · " + FeedLayout.toolSummary(entries))
                        .lineLimit(1).truncationMode(.tail)
                    if entries.contains(where: { $0.error == true }) {
                        Text("· " + strings(.feedActionFailed)).foregroundStyle(theme.crit)
                    } else if entries.last?.streaming == true {
                        Text("· " + strings(.feedActionRunning)).foregroundStyle(theme.warn)
                    }
                }
                .font(theme.smallFont)
                .foregroundStyle(theme.muted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("row.feed.group.\(entries.first?.id ?? "")")
            if open {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(entries, id: \.id) { FeedEntryView(entry: $0, theme: theme) }
                }
                .padding(.leading, 12)
            }
        }
    }
}

private struct FeedEntryView: View {
    let entry: FeedEntry
    let theme: DeckTheme
    @Environment(\.cardLook) private var look
    @State private var open = false

    var body: some View {
        switch entry.role {
        case .user where look?.style != nil || look?.mine != nil:
            VStack(alignment: .trailing, spacing: 2) {
                if let files = entry.files, !files.isEmpty {
                    HStack {
                        Spacer(minLength: 30)
                        MessageFiles(paths: files, theme: theme, entryID: entry.id)
                    }
                    .padding(.bottom, 2)
                }
                if !entry.text.isEmpty, let look {
                    LookedUserMessage(text: entry.text, pending: entry.label != nil, look: look, theme: theme)
                }
                if let label = entry.label, !label.isEmpty {
                    Text(label).font(theme.smallFont).foregroundStyle(theme.dim)
                }
            }
        case .assistant where look != nil:
            if let look { LookedAnswer(entry: entry, look: look, theme: theme) }
        case .user:
            VStack(alignment: .trailing, spacing: 2) {
                if let files = entry.files, !files.isEmpty {
                    HStack {
                        Spacer(minLength: 30)
                        MessageFiles(paths: files, theme: theme, entryID: entry.id)
                    }
                    .padding(.bottom, 2)
                }
                // A picture sent with no words is its picture alone.
                if !entry.text.isEmpty {
                HStack {
                    Spacer(minLength: 30)
                    Text(entry.text)
                        .font(theme.bodyFont)
                        .textSelection(.enabled)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(UnevenRoundedRectangle(topLeadingRadius: 13, bottomLeadingRadius: 13,
                                                           bottomTrailingRadius: 4, topTrailingRadius: 13)
                            .fill(Color.accentColor.opacity(entry.label == nil ? 1 : 0.55)))
                        .foregroundStyle(.white)
                }
                }
                // A message's state, under it: queued behind the running turn.
                if let label = entry.label, !label.isEmpty {
                    Text(label).font(theme.smallFont).foregroundStyle(theme.dim)
                }
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 3) {
                if let label = entry.label, !label.isEmpty {
                    Text(label).font(theme.smallFont).foregroundStyle(theme.dim)
                }
                MarkdownBlocks(text: entry.text, streaming: entry.streaming == true, theme: theme)
                if let pages = entry.pages, !pages.isEmpty { PageCards(paths: pages, theme: theme, entryID: entry.id) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .tool:
            VStack(alignment: .leading, spacing: 3) {
                Button { open.toggle() } label: {
                    HStack(spacing: 6) {
                        Text(entry.name ?? "").fontWeight(.semibold).foregroundStyle(
                            entry.streaming == true ? theme.warn : theme.muted)
                        Text(entry.name.map { entry.text.hasPrefix($0) ? String(entry.text.dropFirst($0.count))
                            .trimmingCharacters(in: .whitespaces) : entry.text } ?? entry.text)
                            .lineLimit(1).truncationMode(.middle)
                        if entry.error == true { Image(systemName: "exclamationmark.circle").foregroundStyle(theme.crit) }
                    }
                    .font(theme.monoFont.weight(.regular))
                    .foregroundStyle(theme.dim)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open, let detail = entry.detail {
                    Text(detail)
                        .font(theme.chipFont)
                        .foregroundStyle(entry.error == true ? theme.crit : theme.dim)
                        .textSelection(.enabled)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 5).fill(theme.recess))
                }
            }
        case .note:
            Text(entry.text).font(theme.smallFont).foregroundStyle(theme.dim).frame(maxWidth: .infinity)
        }
    }
}

/// Markdown as a feed draws it: paragraphs, bullet and numbered lists,
/// headings and fenced code, with inline emphasis, code and links. Not a
/// renderer for documents — what an answer in a conversation uses.
struct MarkdownBlocks: View {
    let text: String
    let streaming: Bool
    let theme: DeckTheme

    /// Parsed once, not on every drawing: a feed is drawn again for each new
    /// card, and the panel lays it out again as it opens (the operator, 11-27,
    /// «юдек тормозит»). Bounded; a streaming answer's text changes, so its
    /// parses come and go.
    @MainActor private static var inlineMade: [String: AttributedString] = [:]
    @MainActor private static var blocksMade: [String: [MarkdownBlock]] = [:]

    @MainActor static func inline(_ text: String) -> AttributedString {
        if let made = inlineMade[text] { return made }
        var parsed = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        linkSites(&parsed)
        if inlineMade.count > 2_000 { inlineMade.removeAll() }
        inlineMade[text] = parsed
        return parsed
    }

    /// Sites named without `https://` made links (`BareDomains`) — not in
    /// code, not in a link already.
    static func linkSites(_ text: inout AttributedString) {
        let plain = String(text.characters)
        for found in BareDomains.find(in: plain) {
            let start = text.characters.index(text.startIndex, offsetBy: plain.distance(from: plain.startIndex, to: found.range.lowerBound))
            let end = text.characters.index(start, offsetBy: plain.distance(from: found.range.lowerBound, to: found.range.upperBound))
            let taken = text[start ..< end].runs.contains { run in
                run.link != nil || run.inlinePresentationIntent?.contains(.code) == true
            }
            if !taken { text[start ..< end].link = found.url }
        }
    }

    @MainActor static func blocks(_ text: String) -> [MarkdownBlock] {
        if let made = blocksMade[text] { return made }
        let parsed = MarkdownBlock.blocks(text)
        if blocksMade.count > 600 { blocksMade.removeAll() }
        blocksMade[text] = parsed
        return parsed
    }

    var body: some View {
        let blocks = Self.blocks(text)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                let caret = streaming && index == blocks.count - 1 ? AttributedString(" ▍") : AttributedString()
                switch block {
                case .paragraph(let value):
                    LinkedText(text: Self.inline(value) + caret, theme: theme).font(theme.bodyFont)
                case .bullet(let value, let level):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(level == 0 ? "•" : "◦").font(theme.bodyFont).foregroundStyle(theme.muted)
                        LinkedText(text: Self.inline(value) + caret, theme: theme).font(theme.bodyFont)
                    }
                    .padding(.leading, CGFloat(level) * 14)
                case .numbered(let marker, let value, let level):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(marker).font(theme.bodyFont).foregroundStyle(theme.muted).monospacedDigit()
                        LinkedText(text: Self.inline(value) + caret, theme: theme).font(theme.bodyFont)
                    }
                    .padding(.leading, CGFloat(level) * 14)
                case .heading(let value, let level):
                    let size = theme.textSize + (level == 1 ? 3 : level == 2 ? 1.5 : 0)
                    LinkedText(text: Self.inline(value) + caret, theme: theme, size: size, weight: .semibold)
                        .font(.system(size: size, weight: .semibold))
                        .padding(.top, 2)
                case .code(let value, let language):
                    CodeBlock(code: value, language: language, caret: caret, theme: theme)
                case .table(let header, let rows):
                    FeedTable(header: header, rows: rows, theme: theme)
                case .quote(let value):
                    HStack(alignment: .top, spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5).fill(theme.muted.opacity(0.5)).frame(width: 3)
                        LinkedText(text: Self.inline(value) + caret, theme: theme).font(theme.bodyFont).foregroundStyle(theme.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                case .rule:
                    Rectangle().fill(theme.line).frame(height: 1).padding(.vertical, 3)
                }
            }
            if blocks.isEmpty && streaming { Text("▍").font(theme.bodyFont) }
        }
        .foregroundStyle(theme.text)
        .textSelection(.enabled)
    }
}

/// Fenced code: its language and a Copy button over it, the code in a
/// monospaced font with strings and comments told apart.
struct CodeBlock: View {
    let code: String
    let language: String
    let caret: AttributedString
    let theme: DeckTheme
    @State private var copied = false
    @Environment(\.strings) private var strings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? " " : language).foregroundStyle(theme.muted)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Text(copied ? strings(.feedCopied) : strings(.feedCopy)).foregroundStyle(theme.muted)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("feed.code.copy")
            }
            .font(.system(size: max(9, theme.textSize - 3)))
            .padding(.horizontal, 8).padding(.vertical, 3)
            Rectangle().fill(theme.line).frame(height: 1)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(CodeColors.colored(code, theme: theme) + caret)
                    .font(theme.monoFont)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.recess))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
    }
}

/// Strings and comments in code a shade apart — enough to read it by, with
/// no grammar of any one language.
enum CodeColors {
    static func colored(_ code: String, theme: DeckTheme) -> AttributedString {
        var out = AttributedString()
        var current = ""
        var quote: Character?
        var comment = false
        func push(_ text: String, _ color: Color?) {
            guard !text.isEmpty else { return }
            var piece = AttributedString(text)
            if let color { piece.foregroundColor = color }
            out += piece
        }
        var characters = Array(code)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if comment {
                current.append(character)
                if character == "\n" { push(current, theme.muted); current = ""; comment = false }
            } else if let open = quote {
                current.append(character)
                if character == open, index == 0 || characters[index - 1] != "\\" { push(current, theme.ok); current = ""; quote = nil }
                if character == "\n" { push(current, theme.ok); current = ""; quote = nil }
            } else if character == "\"" || character == "'" || character == "`" {
                push(current, nil); current = String(character); quote = character
            } else if character == "#" || (character == "/" && index + 1 < characters.count && characters[index + 1] == "/") {
                push(current, nil); current = String(character); comment = true
            } else {
                current.append(character)
            }
            index += 1
        }
        push(current, comment ? theme.muted : quote != nil ? theme.ok : nil)
        characters.removeAll()
        return out
    }
}

/// A table as the feed draws it (the operator's «1», 11-27): a clean table
/// where it fits — hairlines, the first column bold — and where it does not,
/// a list on a plate, as the Mac's Settings: the first column as the title,
/// the others in a grey line under it.
struct FeedTable: View {
    let header: [String]
    let rows: [[String]]
    let theme: DeckTheme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            table.fixedSize(horizontal: true, vertical: false)
            list
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feed.table")
    }

    private func cell(_ text: String) -> Text { Text(MarkdownBlocks.inline(text)) }

    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(header.enumerated()), id: \.offset) { _, title in
                    cell(title).font(.system(size: max(9, theme.textSize - 2.5))).foregroundStyle(theme.muted)
                        .padding(.bottom, 5)
                }
            }
            Rectangle().fill(theme.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, value in
                        cell(value).font(column == 0 ? theme.bodyFont.weight(.semibold) : theme.bodyFont)
                            .monospacedDigit()
                            .padding(.vertical, 6)
                    }
                }
                if index < rows.count - 1 {
                    Rectangle().fill(theme.line.opacity(0.7)).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                }
            }
        }
        .accessibilityIdentifier("feed.table.grid")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                VStack(alignment: .leading, spacing: 1) {
                    cell(row.first ?? "").font(theme.bodyFont.weight(.semibold))
                    let rest = row.dropFirst().filter { !$0.isEmpty }
                    if !rest.isEmpty {
                        cell(rest.joined(separator: " · ")).font(theme.smallFont).foregroundStyle(theme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 7)
                if index < rows.count - 1 { Rectangle().fill(theme.line).frame(height: 1).padding(.leading, 10) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.recess))
        .accessibilityIdentifier("feed.table.list")
    }
}

struct AskRowView: View {
    let ask: AskRow
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ask.title).font(theme.bodyFont.weight(.semibold)).foregroundStyle(theme.text)
            if let detail = ask.detail, !detail.isEmpty {
                Text(detail)
                    .font(theme.chipFont)
                    .foregroundStyle(theme.muted)
                    .textSelection(.enabled)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 5).fill(theme.recess))
            }
            HStack(spacing: 6) {
                ForEach(ask.buttons, id: \.id) { button in
                    if button.primary == true {
                        Button(button.label) { send(.press(id: button.id)) }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                            .accessibilityIdentifier("row.ask.\(button.id)")
                    } else {
                        Button(button.label) { send(.press(id: button.id)) }
                            .buttonStyle(.bordered).controlSize(.small)
                            .accessibilityIdentifier("row.ask.\(button.id)")
                    }
                }
            }
            // The system draws these: in the panel's appearance, not the Mac's.
            .environment(\.colorScheme, theme.colorScheme)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.warn.opacity(0.7), lineWidth: 1))
    }
}

struct InputRowView: View {
    let input: InputRow
    let theme: DeckTheme
    /// The card's look: the field's colour and the send button's accent.
    @Environment(\.cardLook) private var look
    private var sendFill: Color { look?.accentColor(theme.ink, theme: theme) ?? Color.accentColor }
    private var fieldFill: Color { look?.field?.color(theme.ink) ?? theme.backing }
    let send: (ResidentEvent) -> Void
    /// Whose field this is, for `Drafts`: the card's plugin and its window.
    var plugin: String = ""
    var window: String = ""
    /// The plugin's own settings, on a group: a picker's panel's link.
    var openSettings: ((String) -> Void)? = nil
    @Environment(\.strings) private var strings

    /// What is typed here, kept outside the view (`Drafts`).
    private var draft: String {
        get { Drafts.shared[key].text }
        nonmutating set { Drafts.shared.change(key) { $0.text = newValue } }
    }

    private var key: String { FieldDrafts.key(input, plugin: plugin, window: window) }

    private var draftBinding: Binding<String> {
        Binding(get: { draft }, set: { draft = $0 })
    }

    /// The files going with the message, kept outside the view as the text is.
    private var files: [URL] {
        get { Drafts.shared[key].files }
        nonmutating set { Drafts.shared.change(key) { $0.files = newValue } }
    }

    private var takesFiles: Bool { input.files == true && input.enabled != false }

    @State private var dropping = false
    /// The field's suggestions (0.9.25): open or not, where, for what.
    @State private var suggesting = SuggestState()
    @State private var handle = EditorHandle()
    @State private var history = FieldHistory()
    /// What was sent last, until the plugin's own history has changed.
    @State private var justSent: String?
    /// When Return was last pressed here: the next within the double-click
    /// interval, with nothing to send, is `twice` (the release after 0.9.55).
    @State private var lastReturn: Date?
    /// Room above the field in the card, for the list over it: in a box, as
    /// the card's feed height is (`CardRoom`) — it changes on every frame the
    /// panel opens, and as state it redrew the row each time.
    @State private var fieldRoom = FieldRoom()
    /// The card's feed height, which an open list takes its room from — what
    /// the card can give; the other rows do not shrink (lab 45996031854: a
    /// list with a question open pushed the field past the card's bottom).
    @Environment(\.cardRoom) private var cardRoom
    /// The room the open list has, set as it opens.
    @State private var listRoom: CGFloat = 200

    /// What the list may take: the feed less a little of it kept in view; or,
    /// with no feed, part of the room above.
    private func measureListRoom() {
        let feed = cardRoom?.feedHeight ?? 0
        listRoom = feed > 0 ? feed - 56 : fieldRoom.above * 0.6
    }

    private var suggest: InputSuggest? {
        guard let suggest = input.suggest, !suggest.tabs.isEmpty, input.enabled != false else { return nil }
        return suggest
    }

    var body: some View {
        Group {
            if let pickers = input.pickers, !pickers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    suggestionList
                    panel(pickers)
                }
            } else {
                line
            }
        }
        // The room above the field while the list is shut: the list, open,
        // takes part of it from the feed.
        .background(GeometryReader { geometry in
            Color.clear
                .onAppear { if !suggesting.open { fieldRoom.above = geometry.frame(in: .named(CardBodyView.space)).minY } }
                .onChange(of: geometry.frame(in: .named(CardBodyView.space)).minY) { _, top in
                    if !suggesting.open { fieldRoom.above = top }
                }
        })
        .onChange(of: input.suggest == nil) { _, gone in if gone { suggesting.close() } }
        // Shut, the list gives the keyboard back to the field.
        .onChange(of: suggesting.open) { _, open in if !open { handle.focus() } }
        .onDrop(of: [.fileURL], isTargeted: takesFiles ? $dropping : .constant(false)) { providers in
            guard takesFiles else { return false }
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    DispatchQueue.main.async { attach([url]) }
                }
            }
            return true
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.backing.opacity(0.85)))
                    .overlay(Text(strings(.inputDropFiles)).font(theme.smallFont).foregroundStyle(Color.accentColor))
                    .accessibilityIdentifier("row.input.\(input.id).drop")
            }
        }
        .onAppear(perform: applyFill)
        .onChange(of: input.fill) { _, _ in applyFill() }
        .onChange(of: key) { old, new in
            // The plugin was updated and says whose the text is: the one's shown.
            if input.draft != nil, old == FieldDrafts.key(InputRow(id: input.id), plugin: plugin, window: window) {
                Drafts.shared.move(old, to: new)
            }
            // Another conversation's field: nothing of the last one's stays.
            suggesting.close()
            history = FieldHistory()
            justSent = nil
            applyFill()
        }
        .onChange(of: input.history) { _, _ in justSent = nil }
    }

    /// The plugin's text put into the field (`InputRow.fill`), once per fill:
    /// after what is typed already, on a line of its own.
    private func applyFill() {
        guard let fill = input.fill, Drafts.shared[key].filled != fill.id else { return }
        Drafts.shared.change(key) { $0.filled = fill.id }
        let text = fill.text.trimmingCharacters(in: .newlines)
        guard !text.isEmpty else { return }
        draft = draft.isEmpty ? text : draft + "\n" + text
    }

    private func attach(_ urls: [URL]) {
        var now = files
        for url in urls where !now.contains(url) { now.append(url) }
        files = Array(now.prefix(Self.mostFiles))
    }

    /// No more files than this go with one message.
    static let mostFiles = 10

    /// A paste of files, or of a picture, attaches it; a paste of text is
    /// the field's.
    private func pasteFiles() -> Bool {
        guard takesFiles, let pasted = PastedFiles.take(from: .general) else { return false }
        attach(pasted)
        return true
    }

    private func chooseFiles() {
        attach(FilePicker.files(prompt: strings(.inputAttach)))
    }

    /// The files above the text: a picture by its thumbnail, any other by its
    /// icon, each with ✕.
    @ViewBuilder
    private var attachments: some View {
        if takesFiles, !files.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(files.enumerated()), id: \.element) { index, url in
                        HStack(spacing: 5) {
                            // A click opens it — and the field's others — in Quick Look.
                            Button { QuickLook.shared.show(files, at: index) } label: {
                                HStack(spacing: 5) {
                                    Image(nsImage: PastedFiles.thumbnail(of: url))
                                        .resizable().aspectRatio(contentMode: .fill)
                                        .frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 4))
                                    Text(url.lastPathComponent).font(theme.smallFont).lineLimit(1).truncationMode(.middle)
                                        .frame(maxWidth: 160, alignment: .leading)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(url.path)
                            .accessibilityIdentifier("row.input.\(input.id).file.\(index).open")
                            Button { files = files.filter { $0 != url } } label: {
                                // The whole square takes the click, not only the glyph's lines.
                                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                                    .frame(width: 16, height: 16).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(strings(.inputRemoveFile))
                            .accessibilityIdentifier("row.input.\(input.id).file.\(index).remove")
                        }
                        .foregroundStyle(theme.text)
                        .padding(.leading, 3).padding(.trailing, 7).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 7).fill(theme.subtleFill))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1))
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("row.input.\(input.id).file.\(index)")
                    }
                }
            }
        }
    }

    private var attachButton: some View {
        Button(action: chooseFiles) {
            Image(systemName: "paperclip").font(.system(size: 12))
                .frame(width: 24, height: 24)
                // The whole square takes the click: a paperclip is thin lines
                // (lab run 45601824620: a click in its middle did nothing).
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.muted)
        .help(strings(.inputAttach))
        .accessibilityIdentifier("row.input.\(input.id).attach")
    }

    /// The text: grows to `lines` lines, then scrolls inside (`MessageEditor`).
    private func field(lines: Int) -> some View {
        MessageEditor(text: draftBinding, placeholder: input.placeholder ?? "",
                      font: .systemFont(ofSize: theme.textSize), textColor: NSColor(theme.text),
                      placeholderColor: NSColor(theme.muted), enabled: input.enabled != false, maxLines: lines,
                      identifier: "row.input.\(input.id)", owner: key, onSubmit: returned,
                      onEscape: input.stop.map { stop in { send(.press(id: stop)) } },
                      onPasteFiles: pasteFiles,
                      onCaret: suggest == nil ? nil : { text, caret in typed(text, caret: caret) },
                      onSuggestKey: suggest == nil ? nil : { key in suggestKey(key) },
                      onHistory: recall,
                      onShortcut: suggest == nil ? nil : { files in openSuggestions(searched: files) },
                      menuItems: (suggest?.tabs ?? []).map { tab in
                          (title: tab.title + "…", action: { openSuggestions(tab: tab.id) })
                      },
                      handle: handle)
    }

    /// ↑ and ↓ through what was sent (`FieldHistory`) — with the message sent
    /// a moment ago first, before the plugin says it. A command brought back
    /// opens no list of them: the arrows are still the history's.
    private func recall(up: Bool, atEdge: Bool) -> String? {
        var sent = input.history ?? []
        if let last = justSent, sent.first != last { sent.insert(last, at: 0) }
        guard !sent.isEmpty, let text = history.move(up: up, text: draft, history: sent, atEdge: atEdge) else { return nil }
        suggesting.dismissedAt = suggest.flatMap {
            Suggestions.token(in: text, caret: (text as NSString).length, tabs: $0.tabs)?.range.location
        }
        return text
    }

    // MARK: - Suggestions

    /// The list, above the field and part of its row: the feed gives it room
    /// while it is open — an overlay over the feed went below the field, past
    /// the card's edge (lab 45993059585).
    @ViewBuilder
    private var suggestionList: some View {
        if let suggest, suggesting.open {
            SuggestList(rowID: input.id, suggest: suggest, theme: theme, state: suggesting,
                        maxHeight: max(70, min(260, listRoom)), pick: pick, send: send)
        }
    }

    /// The «/» by the field: opens the suggestions, or closes them.
    @ViewBuilder
    private var suggestButton: some View {
        if suggest != nil {
            Button {
                if suggesting.open { suggesting.close() } else { openSuggestions() }
            } label: {
                Text("/").font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6).fill(suggesting.open ? Color.accentColor.opacity(0.3) : Color.clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.muted)
            .help(strings(.suggestOpen))
            .accessibilityIdentifier("row.input.\(input.id).suggest")
        }
    }

    /// Opened without typing — the button, ⌘/, the menu: on a tab, with a
    /// search of the list's own.
    private func openSuggestions(tab: String? = nil, searched: Bool = false) {
        guard let suggest else { return }
        suggesting.close()
        measureListRoom()
        // The list's search takes the keyboard from the field.
        handle.view?.window?.makeFirstResponder(nil)
        suggesting.searching = true
        suggesting.tab = tab ?? (searched ? suggest.tabs.first { $0.search == true }?.id : nil)
        if suggesting.tab == nil, suggest.tabs.filter({ $0.search != true }).count <= 1 {
            suggesting.tab = suggest.tabs.first { $0.search != true }?.id ?? suggest.tabs.first?.id
        }
        suggesting.open = true
    }

    /// The text or the caret moved: a trigger before the caret opens the
    /// list on its tabs, and what follows it is the query; without one, a
    /// list a trigger opened closes.
    private func typed(_ text: String, caret: Int) {
        guard let suggest else { return }
        let token = Suggestions.token(in: text, caret: caret, tabs: suggest.tabs)
        if let token {
            if suggesting.dismissedAt == token.range.location { return }
            suggesting.dismissedAt = nil
            if !suggesting.open || suggesting.searching || suggesting.token?.trigger != token.trigger {
                if !suggesting.open { measureListRoom() }
                suggesting.close()
                suggesting.scope = token.tabs
                suggesting.tab = token.tabs.count == 1 ? token.tabs[0] : nil
            }
            suggesting.token = token
            suggesting.query = token.query
            suggesting.open = true
        } else {
            suggesting.dismissedAt = nil
            if suggesting.open, !suggesting.searching { suggesting.close() }
        }
    }

    /// A key from the field, the list's while it is open.
    private func suggestKey(_ key: SuggestKey) -> Bool {
        guard let suggest, suggesting.open else { return false }
        return SuggestList.key(key, suggest, suggesting, pick: pick)
    }

    /// A suggestion picked: its text into the field — in place of the
    /// trigger typed, or at the caret — and the list closed.
    private func pick(_ item: SuggestItem) {
        let atStart = suggest?.tabs.first { $0.id == item.tab }?.start == true
        let caret = handle.caret ?? (draft as NSString).length
        let result = Suggestions.insert(item, into: draft, caret: caret, token: suggesting.token, atStart: atStart)
        suggesting.close()
        if handle.view != nil {
            handle.apply(result.text, caret: result.caret)
        } else {
            draft = result.text
        }
    }

    private var line: some View {
        VStack(alignment: .leading, spacing: 6) {
            suggestionList
            attachments
            HStack(spacing: 6) {
            if takesFiles { attachButton }
            suggestButton
            field(lines: 6)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(theme.backing))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.line, lineWidth: 1))
            if let stop = input.stop {
                ProgressView().controlSize(.small)
                Button { send(.press(id: stop)) } label: { Image(systemName: "stop.fill") }
                    .controlSize(.small)
                    .accessibilityIdentifier("row.input.\(input.id).stop")
            }
            }
        }
    }

    /// The field as a panel: the text on top; the menus, Stop and Send under
    /// it.
    private func panel(_ pickers: [CardMenu]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            attachments
            field(lines: 8)
            HStack(spacing: 6) {
                if takesFiles { attachButton }
                suggestButton
                // By id: a picker pinned before another must not take the
                // other's state — its popover open (11-28, the lab).
                ForEach(Array(pickers.enumerated()), id: \.element.id) { index, picker in
                    MenuPill(menu: picker, row: input.id, theme: theme, send: send, openSettings: openSettings, opensUp: true)
                        .layoutPriority(Double(-index))
                }
                Spacer(minLength: 4)
                if let stop = input.stop {
                    // Something runs while there is a Stop: said where the eye
                    // is, by the field, not only in a badge above.
                    ProgressView().controlSize(.small).accessibilityIdentifier("row.input.\(input.id).busy")
                    Button { send(.press(id: stop)) } label: {
                        Image(systemName: "stop.fill").font(.system(size: 10))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(theme.subtleFill))
                    }
                    .buttonStyle(.plain)
                    .help(strings(.inputStop))
                    .accessibilityIdentifier("row.input.\(input.id).stop")
                }
                Button(action: submit) {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(sendFill.opacity(canSend ? 1 : 0.4)))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help(strings(.inputSend))
                .accessibilityIdentifier("row.input.\(input.id).send")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(fieldFill))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
    }

    private var canSend: Bool {
        input.enabled != false
            && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (takesFiles && !files.isEmpty))
    }

    /// Return: what is in the field is sent; with nothing to send, a Return
    /// soon after the one before is the field's `twice` — «⏎⏎» in Agents
    /// sends a waiting message at once.
    private func returned() {
        let now = Date()
        let second = DoubleReturn.isSecond(previous: lastReturn, now: now, interval: NSEvent.doubleClickInterval)
        lastReturn = now
        if canSend { submit(); return }
        guard second, let twice = input.twice, input.enabled != false else { return }
        lastReturn = nil
        send(.press(id: twice))
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let sent = takesFiles ? files : []
        guard !text.isEmpty || !sent.isEmpty, input.enabled != false else { return }
        draft = ""
        files = []
        suggesting.close()
        // Of a plugin that keeps no history, none.
        justSent = input.history == nil || text.isEmpty ? nil : text
        send(.submit(row: input.id, text: text, files: sent.map(\.path)))
    }
}

/// A `bar` row: a title, menus, tags, badges and buttons on one line; what
/// follows a spacer sits at the right edge. The title gives way first when
/// the card is narrow.
struct BarRowView: View {
    let bar: BarRow
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void
    /// Draws a badge's `details` — the card's own rows, as the card draws
    /// them; nil where a badge says no more (a window's header).
    var details: (([CardRow]) -> AnyView)? = nil

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(Self.drawn(bar.items).enumerated()), id: \.offset) { _, item in
                switch item {
                case .titledMenu(let title, let menu):
                    TitleMenu(title: title, menu: menu, row: bar.id, theme: theme, send: send)
                        .layoutPriority(-1)
                case .item(.title(let title)):
                    HStack(spacing: 7) {
                        if let tone = title.tone { Circle().fill(BarStyle.color(tone, theme)).frame(width: 7, height: 7) }
                        Text(title.text).font(theme.bodyFont.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                    }
                    .foregroundStyle(theme.text)
                    .layoutPriority(-1)
                case .item(.tag(let text)):
                    Text(text).font(theme.smallFont).foregroundStyle(theme.muted).lineLimit(1)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(theme.line, lineWidth: 1))
                        .fixedSize()
                case .item(.badge(let badge)):
                    // One with shorter forms takes the width there is and picks
                    // the form that fits it; one without is as wide as its text.
                    if let menu = badge.menu {
                        MenuBadge(badge: badge, menu: menu, row: bar.id, theme: theme, send: send)
                    } else if let rows = badge.details, let details {
                        DetailedBadge(badge: badge, theme: theme, rows: rows, row: bar.id, draw: details)
                            .layoutPriority(badge.forms.count > 1 ? 1 : 0)
                    } else if badge.forms.count > 1 {
                        BadgeView(badge: badge, theme: theme).layoutPriority(1)
                    } else {
                        BadgeView(badge: badge, theme: theme).fixedSize()
                    }
                case .item(.menu(let menu)):
                    MenuPill(menu: menu, row: bar.id, theme: theme, send: send, plain: true)
                case .item(.button(let button)):
                    BarButtonView(button: button, row: bar.id, theme: theme, send: send)
                case .item(.spacer):
                    Spacer(minLength: 4)
                case .item(.mark(let mark)):
                    // What kind of thing the line is about: ✳ Claude, ◎ Codex.
                    let color = mark.tone.map { SoftTones.color($0, theme) } ?? theme.muted
                    Text(mark.text).font(.system(size: 11)).foregroundStyle(color)
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.2)))
                        .fixedSize()
                case .item(.note(let note)):
                    Text(note.text).font(theme.smallFont)
                        .foregroundStyle(note.tone.map { SoftTones.color($0, theme) } ?? theme.dim)
                        .lineLimit(1).fixedSize()
                case .item(.unsupported):
                    EmptyView()
                }
            }
        }
        // One of several like groups: a thin line over it, from what comes
        // before — an account's heading in a list of accounts (12-04) — the
        // whole width: as wide as its items, it was a stub (12-05, his shot).
        .frame(maxWidth: bar.divider == true ? .infinity : nil, alignment: .leading)
        .padding(.top, bar.divider == true ? 9 : 0)
        .overlay(alignment: .top) {
            if bar.divider == true { Rectangle().fill(theme.line).frame(height: 1) }
        }
        // Its items keep identifiers of their own: one set on the stack alone
        // would be given to every control in it.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("row.bar.\(bar.id)")
    }

    /// What is drawn: the items, a `title` followed at once by a `menu` made
    /// one — the whole title opens the menu (0.9.14). It was the 8 pt
    /// chevron alone, and the operator kept aiming at it (11-25).
    enum Drawn {
        case item(BarItem)
        case titledMenu(BarTitle, CardMenu)
    }

    static func drawn(_ items: [BarItem]) -> [Drawn] {
        var drawn: [Drawn] = []
        var index = 0
        while index < items.count {
            if case .title(let title) = items[index], index + 1 < items.count, case .menu(let menu) = items[index + 1] {
                drawn.append(.titledMenu(title, menu))
                index += 2
            } else {
                drawn.append(.item(items[index]))
                index += 1
            }
        }
        return drawn
    }
}

/// A bar's title that opens the menu after it: its dot, its name and the
/// chevron, one button, lit while the pointer is on it.
struct TitleMenu: View {
    let title: BarTitle
    let menu: CardMenu
    let row: String
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                if let tone = title.tone { Circle().fill(BarStyle.color(tone, theme)).frame(width: 7, height: 7) }
                Text(title.text).font(theme.bodyFont.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(theme.text)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.muted)
            }
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(open ? theme.selection
                : hovering ? Color.primary.opacity(0.08) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityIdentifier("row.menu.\(menu.id)")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            OptionList(options: menu.options, selected: menu.selected, note: menu.note, prefix: "row.menu.\(menu.id)",
                       theme: theme, press: { send(.press(id: $0)) }, headings: menu.groups,
                       act: { open = false; send(.press(id: $0)) },
                       drop: { send(.drop(row: row, menu: menu.id, option: $0, group: $1)) },
                       move: { send(.move(row: row, menu: menu.id, group: $0, before: $1)) }) { option in
                open = false
                send(.choose(row: row, menu: menu.id, option: option))
            }
        }
    }
}

/// Colours and symbols for tones and bar icons.
enum BarStyle {
    /// A menu group's badge (0.9.37).
    static func color(_ color: MenuColor) -> Color {
        switch color {
        case .blue: .blue
        case .green: .green
        case .orange: .orange
        case .red: .red
        case .purple: .purple
        case .pink: .pink
        case .teal: .teal
        case .brown: .brown
        case .gray: .gray
        }
    }

    static func color(_ tone: CardTone, _ theme: DeckTheme) -> Color {
        switch tone {
        case .run, .ok: theme.ok
        case .wait, .warn: theme.warn
        case .crit: theme.crit
        case .info: Color.accentColor
        case .idle: theme.dim
        }
    }

    static func symbol(_ icon: BarIcon) -> String {
        switch icon {
        case .plus: "plus"
        case .history: "clock.arrow.circlepath"
        case .folder: "folder"
        case .model: "sparkle"
        case .effort: "speedometer"
        case .account: "person.crop.circle"
        case .gear: "gearshape"
        case .run: "arrow.triangle.2.circlepath"
        case .wait: "bubble.left"
        case .done: "checkmark"
        case .idle: "moon"
        case .info: "info.circle"
        case .browser: "globe"
        }
    }

    @ViewBuilder
    static func icon(_ icon: BarIcon, _ size: CGFloat = 10) -> some View {
        if icon == .run {
            ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: size + 2, height: size + 2)
        } else {
            Image(systemName: symbol(icon)).font(.system(size: size, weight: .medium))
        }
    }
}

/// A small tinted pill; with `fill`, it fills from the left like a battery.
struct BadgeView: View {
    let badge: BarBadge
    let theme: DeckTheme

    var body: some View {
        if let parts = badge.parts, !parts.isEmpty {
            BadgeParts(parts: parts, said: badge.text, theme: theme)
        } else {
            plain
        }
    }

    private var plain: some View {
        let tone = badge.tone.map { BarStyle.color($0, theme) } ?? theme.muted
        return HStack(spacing: 5) {
            if badge.busy == true {
                BusyGlyph(size: theme.textSize - 1.5,
                          color: NSColor(badge.tone == nil || badge.tone == .idle ? theme.muted : theme.text))
            }
            if let icon = badge.icon { BarStyle.icon(icon) }
            let forms = badge.forms
            if forms.count > 1 {
                // The longest form that fits; the last, cut short, when none does.
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(forms.enumerated()), id: \.offset) { index, form in
                        if index < forms.count - 1 {
                            Text(form).lineLimit(1).monospacedDigit().fixedSize()
                        } else {
                            Text(form).lineLimit(1).monospacedDigit().truncationMode(.tail)
                        }
                    }
                }
            } else {
                Text(badge.text).lineLimit(1).monospacedDigit()
            }
        }
        .font(theme.smallFont)
        .foregroundStyle(badge.tone == nil || badge.tone == .idle ? theme.muted : theme.text)
        .padding(.horizontal, 9).padding(.vertical, 3)
        .frame(minWidth: badge.fill == nil ? nil : 96, alignment: .leading)
        .background(
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(badge.fill == nil ? tone.opacity(0.18) : theme.subtleFill)
                    if let fill = badge.fill {
                        Rectangle().fill(tone.opacity(0.42)).frame(width: geometry.size.width * fill)
                    }
                }
                .clipShape(Capsule())
            }
        )
    }
}

/// A badge drawn as one capsule of parts (after 0.9.38): each part its tone's
/// tint, its sign in the tone's colour and its number in the text's; a quiet
/// one — a zero — faint, so that the parts stay where they are. Read aloud
/// as the badge's text.
struct BadgeParts: View {
    let parts: [BadgePart]
    let said: String
    let theme: DeckTheme

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                piece(part)
            }
        }
        .font(theme.smallFont)
        .clipShape(Capsule())
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(said)
    }

    private func piece(_ part: BadgePart) -> some View {
        let tone = part.tone.map { BarStyle.color($0, theme) } ?? theme.muted
        let quiet = part.quiet == true
        return HStack(spacing: 4) {
            if part.busy == true {
                // A zero keeps its sign, standing still.
                if quiet {
                    Text("✻").foregroundStyle(theme.muted)
                } else {
                    BusyGlyph(size: theme.textSize - 1.5, color: NSColor(tone))
                }
            }
            if let icon = part.icon {
                BarStyle.icon(icon, 9).foregroundStyle(quiet ? theme.muted : tone)
            }
            Text(part.text).lineLimit(1).monospacedDigit()
                .foregroundStyle(quiet ? theme.muted : theme.text)
        }
        .opacity(quiet ? 0.55 : 1)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(tone.opacity(quiet ? 0.07 : 0.2))
    }
}

/// A badge whose click opens a menu (after 0.9.38): what the short badge
/// stands for, each thing one click away — choosing sends `choose` with the
/// menu's id, as a bar's menu does.
struct MenuBadge: View {
    let badge: BarBadge
    let menu: CardMenu
    let row: String
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void
    @State private var open = false
    @State private var hovering = false
    /// When its popover last closed: the click that closes it must not open
    /// it again as it is let go (as a menu pill's).
    @State private var closedAt: TimeInterval = 0

    var body: some View {
        Button {
            if !open, ProcessInfo.processInfo.systemUptime - closedAt < 0.4 { return }
            open.toggle()
        } label: {
            BadgeView(badge: badge, theme: theme)
                .overlay(Capsule().strokeBorder(theme.line.opacity(open || hovering ? 1 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering = $0 }
        .help(badge.text)
        .accessibilityIdentifier("row.\(row).badge.menu")
        .onChange(of: open) { _, now in if !now { closedAt = ProcessInfo.processInfo.systemUptime } }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            OptionList(options: menu.options, selected: menu.selected, note: menu.note, prefix: "row.menu.\(menu.id)",
                       theme: theme, press: { send(.press(id: $0)) }, headings: menu.groups,
                       act: { open = false; send(.press(id: $0)) }) { option in
                open = false
                send(.choose(row: row, menu: menu.id, option: option))
            }
        }
    }
}

/// A badge that says more when clicked (0.9.32): its `details`, the card's
/// own rows, in a popover beside it — what «25% · 249k / 1M» is made of, and
/// what can be done about it.
struct DetailedBadge: View {
    let badge: BarBadge
    let theme: DeckTheme
    let rows: [CardRow]
    let row: String
    let draw: ([CardRow]) -> AnyView
    @State private var open = false
    @State private var hovering = false

    /// As tall as the screen leaves under the panel, and never under 520: the
    /// context's window (12-07) is ~600 high, and at 520 its last line went
    /// under a scroll the person never sees.
    static var tallest: CGFloat {
        max(520, (NSScreen.main?.visibleFrame.height ?? 720) - 200)
    }

    var body: some View {
        Button { open.toggle() } label: {
            BadgeView(badge: badge, theme: theme)
                .fixedSize(horizontal: badge.forms.count <= 1, vertical: false)
                .overlay(Capsule().strokeBorder(theme.line.opacity(open || hovering ? 1 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityIdentifier("row.\(row).badge.details")
        // Said by what it shows: two of them in a row read alike, «» and «»
        // (12-04, the lab could not tell «Лимит» from the context).
        .accessibilityLabel(badge.text)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ScrollView {
                draw(rows)
                    .padding(12)
            }
            .frame(width: 320)
            .frame(maxHeight: Self.tallest)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.deckTheme, theme)
            // Its rows are in the panel's colours: so is what they are on, not
            // the Mac's — white words on white, a dark panel on a light Mac.
            .preferredColorScheme(theme.colorScheme)
            .onDisappear { PopoverPresence.closedAt = ProcessInfo.processInfo.systemUptime }
        }
    }
}

/// The room above a field, measured where writing it redraws nothing.
@MainActor
final class FieldRoom {
    var above: CGFloat = 240
}

/// The ✻ of a badge that is `busy`, turning through the glyphs a terminal's
/// agent turns through while it works; still for Reduce Motion.
///
/// Drawn by AppKit on a timer, which runs whatever SwiftUI redraws. Measured
/// turning in lab 45993518051: five different glyphs in seven shots over two
/// seconds, with the guest's Reduce Motion off — the lab's guest has it on,
/// and there the ✻ stands still, as it should.
struct BusyGlyph: NSViewRepresentable {
    let size: CGFloat
    let color: NSColor

    func makeNSView(context: Context) -> BusyGlyphView { BusyGlyphView() }

    func updateNSView(_ view: BusyGlyphView, context: Context) {
        view.font = .systemFont(ofSize: size)
        view.color = color
        view.needsDisplay = true
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BusyGlyphView, context: Context) -> CGSize? {
        CGSize(width: ceil(size * 0.95), height: ceil(size * 1.25))
    }
}

final class BusyGlyphView: NSView {
    static let frames = ["·", "✢", "✳", "✶", "✻", "✽", "✻", "✶", "✳", "✢"]
    var font = NSFont.systemFont(ofSize: 11)
    var color = NSColor.labelColor
    private(set) var index = 4
    private var timer: Timer?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let timer = Timer(timeInterval: 0.12, target: self, selector: #selector(turn), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func turn() {
        index = (index + 1) % Self.frames.count
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let glyph = NSAttributedString(string: Self.frames[index], attributes: [.font: font, .foregroundColor: color])
        let size = glyph.size()
        glyph.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }

    override func setAccessibilityElement(_ isElement: Bool) {}
    override func isAccessibilityElement() -> Bool { false }
}

/// A menu drawn as a small pill (or plain text and a chevron, on a bar):
/// pressing it opens its options in a popover — grouped under their `group`,
/// the selected one checked, the note last. Drawn by uDeck rather than as a
/// system menu, whose button drops the pill's look.
struct MenuPill: View {
    let menu: CardMenu
    let row: String
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void
    var plain = false
    /// The plugin's own settings, on a group: the link at a panel's foot.
    var openSettings: ((String) -> Void)? = nil
    /// Its popover opens over it, not under it: a field's pickers, at a card's
    /// foot — the card goes down to the panel's bottom since 0.9.44, and under
    /// it the popover had no room left: a row's list opened as an empty strip
    /// (the operator, 12-04: «Почему у меня тут пусто?»).
    var opensUp = false
    @State private var open = false
    /// When its popover last closed: a click on the picker while it is open
    /// closes it as the button goes down, and the same click, let go, must
    /// not open it again (the lab, 11-28: the panel would not close by its
    /// own picker).
    @State private var closedAt: TimeInterval = 0

    var body: some View {
        if let panel = menu.panel, !panel.isEmpty {
            panelPill(panel)
        } else {
            listPill
        }
    }

    /// A picker opening a panel of settings (0.9.35): its text, the marks of
    /// what is on, and the panel.
    private func panelPill(_ panel: [CardMenu]) -> some View {
        Button(action: toggle) {
            HStack(spacing: 5) {
                if let icon = menu.icon { BarStyle.icon(icon) }
                if !menu.text.isEmpty { Text(menu.text).lineLimit(1).truncationMode(.tail) }
                ForEach(Array((menu.marks ?? []).enumerated()), id: \.offset) { _, mark in BarStyle.icon(mark) }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(theme.smallFont)
            .foregroundStyle(theme.text)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(open ? theme.selection : theme.subtleFill))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("row.menu.\(menu.id)")
        .onChange(of: open) { _, now in if !now { closedAt = ProcessInfo.processInfo.systemUptime } }
        .popover(isPresented: $open, arrowEdge: opensUp ? .top : .bottom) {
            MenuPanel(menu: menu, rows: panel, row: row, theme: theme, send: send) { group in
                open = false
                openSettings?(group)
            }
        }
    }

    private func toggle() {
        if !open, ProcessInfo.processInfo.systemUptime - closedAt < 0.4 { return }
        open.toggle()
    }

    private var listPill: some View {
        Button(action: toggle) {
            HStack(spacing: 5) {
                if let icon = menu.icon { BarStyle.icon(icon) }
                if !menu.text.isEmpty { Text(menu.text).lineLimit(1).truncationMode(.tail) }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(theme.smallFont)
            .foregroundStyle(plain ? theme.muted : theme.text)
            .padding(.horizontal, plain ? 3 : 9).padding(.vertical, plain ? 2 : 4)
            .background(Capsule().fill(plain ? Color.clear : (open ? theme.selection : theme.subtleFill)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: plain, vertical: true)
        .accessibilityIdentifier("row.menu.\(menu.id)")
        .onChange(of: open) { _, now in if !now { closedAt = ProcessInfo.processInfo.systemUptime } }
        .popover(isPresented: $open, arrowEdge: opensUp ? .top : .bottom) {
            OptionList(options: menu.options, selected: menu.selected, note: menu.note, prefix: "row.menu.\(menu.id)",
                       theme: theme, press: { send(.press(id: $0)) }, headings: menu.groups,
                       act: { open = false; send(.press(id: $0)) },
                       drop: { send(.drop(row: row, menu: menu.id, option: $0, group: $1)) },
                       move: { send(.move(row: row, menu: menu.id, group: $0, before: $1)) }) { option in
                open = false
                send(.choose(row: row, menu: menu.id, option: option))
            }
        }
    }
}

/// A picker's panel (0.9.35): each row a setting — a list opening under it,
/// levels side by side, or a switch — with a pin where it can stand beside
/// the panel's picker on its own, and at the foot what choosing does and the
/// link to the plugin's own settings. One level: a row's own panel is not
/// drawn.
struct MenuPanel: View {
    let menu: CardMenu
    let rows: [CardMenu]
    let row: String
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void
    let openSettings: (String) -> Void
    @Environment(\.strings) private var strings
    /// The row whose list is open under it.
    @State private var expanded: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                if let section = item.section, !section.isEmpty {
                    heading(section, of: item, first: index == 0)
                }
                line(item)
            }
            let note = menu.note.flatMap { $0.isEmpty ? nil : $0 }
            if note != nil || menu.settings != nil {
                Divider().padding(.vertical, 4)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let note {
                        Text(note).font(theme.smallFont).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    if let group = menu.settings {
                        Button { openSettings(group) } label: {
                            Label(strings(.menuPanelDefaults), systemImage: "gearshape").font(theme.smallFont)
                        }
                        .buttonStyle(.link)
                        .accessibilityIdentifier("row.menu.\(menu.id).settings")
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 2)
            }
        }
        .padding(6)
        .frame(width: 360)
        // Its rows keep their own identifiers: on the container alone, the
        // panel's was given to every one of them (the lab, 11-28).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("row.menu.\(menu.id).panel")
        .onDisappear { PopoverPresence.closedAt = ProcessInfo.processInfo.systemUptime }
    }

    /// A part of the panel begins (0.9.53): its heading,
    /// as a list of suggestions heads its groups, with a line over it when
    /// rows come before — «Этот чат», then «Новые чаты» (Q287 «1»).
    @ViewBuilder
    private func heading(_ section: String, of item: CardMenu, first: Bool) -> some View {
        if !first { Divider().padding(.vertical, 4) }
        // The system's secondary colour, as the rows' values: the panel's
        // own muted one is for its dark ground, and read as nothing on a
        // light popover (the lab, 12-06).
        Text(section.uppercased())
            .font(.system(size: max(9, theme.textSize - 3.5), weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.top, first ? 2 : 0).padding(.bottom, 1)
            .accessibilityIdentifier("row.menu.\(item.id).section")
    }

    @ViewBuilder
    private func line(_ item: CardMenu) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                label(item)
                Spacer(minLength: 8)
                switch item.style {
                case .levels?:
                    Picker("", selection: Binding(
                        get: { item.selected ?? "" },
                        set: { send(.choose(row: row, menu: item.id, option: $0)) }
                    )) {
                        ForEach(item.options, id: \.id) { option in Text(option.text).tag(option.id) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                    .accessibilityIdentifier("row.menu.\(item.id)")
                case .switch?:
                    Toggle("", isOn: Binding(
                        get: { item.selected != nil && item.selected == item.options.first?.id },
                        set: { on in
                            guard item.options.count >= 2 else { return }
                            send(.choose(row: row, menu: item.id, option: on ? item.options[0].id : item.options[1].id))
                        }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.mini)
                    .accessibilityIdentifier("row.menu.\(item.id)")
                case nil:
                    Button { expanded = expanded == item.id ? nil : item.id } label: {
                        HStack(spacing: 4) {
                            Text(item.options.first { $0.id == item.selected }?.text ?? "")
                                .lineLimit(1).truncationMode(.tail)
                            Image(systemName: expanded == item.id ? "chevron.up" : "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .font(theme.smallFont)
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("row.menu.\(item.id)")
                }
                if let pinned = item.pin {
                    Button { send(.press(id: "pin:" + item.id)) } label: {
                        Image(systemName: pinned ? "pin.fill" : "pin")
                            .font(.system(size: 10))
                            .foregroundStyle(pinned ? Color.accentColor : theme.muted)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(strings(pinned ? .menuPanelUnpin : .menuPanelPin))
                    .accessibilityIdentifier("row.menu.\(item.id).pin")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(expanded == item.id ? theme.subtleFill : Color.clear))
            if item.style == nil, expanded == item.id {
                // The row's options in a box of their own, under its name:
                // where the choice begins and ends is seen (the operator,
                // 11-28: «все сливается»).
                OptionList(options: item.options, selected: item.selected, note: item.note, prefix: "row.menu.\(item.id)",
                           theme: theme, press: { send(.press(id: $0)) }, headings: item.groups,
                           act: { expanded = nil; send(.press(id: $0)) }) { option in
                    expanded = nil
                    send(.choose(row: row, menu: item.id, option: option))
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.recess))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
                .padding(.leading, 28).padding(.trailing, 8).padding(.top, 2).padding(.bottom, 6)
            }
        }
    }

    private func label(_ item: CardMenu) -> some View {
        HStack(spacing: 6) {
            if let icon = item.icon { BarStyle.icon(icon) }
            Text(item.text).lineLimit(1)
        }
        .font(.system(size: 13))
    }
}

/// What a paste brings for a field that takes files: the files copied in the
/// Finder, or a picture — a screenshot copied to the clipboard — written to a
/// file of its own. Nil for anything else: that paste is text, the field's.
@MainActor
enum PastedFiles {
    static func take(from pasteboard: NSPasteboard) -> [URL]? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls
        }
        let types = pasteboard.types ?? []
        // Text with a picture in it (a web page, a document) pastes as text.
        guard !types.contains(.string), types.contains(.png) || types.contains(.tiff),
              let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff),
              let url = write(picture: data) else { return nil }
        return [url]
    }

    /// Where pasted pictures are written: a folder of uDeck's in the
    /// temporary one, a week's worth kept.
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("uDeck pasted", isDirectory: true)
    }

    static func write(picture data: Data) -> URL? {
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let weekAgo = Date().addingTimeInterval(-7 * 24 * 3600)
        for old in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where ((try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) < weekAgo {
            try? manager.removeItem(at: old)
        }
        guard let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { return nil }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        var url = folder.appendingPathComponent("Pasted \(stamp.string(from: Date())).png")
        var copy = 2
        while manager.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("Pasted \(stamp.string(from: Date())) \(copy).png")
            copy += 1
        }
        return (try? png.write(to: url)) != nil ? url : nil
    }

    /// A picture's own small copy, or the file's icon.
    static func thumbnail(of url: URL) -> NSImage {
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

/// The files the person chooses with 📎, in an Open dialog above the panel —
/// at the panel's own level it opened under it (the folder picker, 0.9.5).
@MainActor
enum FilePicker {
    static func files(prompt: String) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = prompt
        return AboveThePanel.runModal(panel) { panel.runModal() } == .OK ? panel.urls : []
    }
}

/// Whether one of the cards' popovers is open, or closed a moment ago: a
/// click made in one is a choice in uDeck, wherever the popover's window lies
/// and whichever process draws it, and never a click past the panel
/// (`PanelController.handleClickOutside`).
@MainActor
enum PopoverPresence {
    static var closedAt: TimeInterval = 0

    /// A click whose button went down at `wentDown` (system uptime) was made
    /// while a popover was open, or within the moment it takes to close.
    ///
    /// Open is asked of the windows, not counted: a count of appearances and
    /// disappearances stayed above nought once a popover went with the panel
    /// without saying so, and every click past the panel was then taken for
    /// one at a popover — the panel would not close (0.9.8, the operator's
    /// «нажимаю на пустое место, а ничего не происходит»).
    static func holds(at wentDown: TimeInterval) -> Bool {
        isOpen || wentDown - closedAt < 0.8
    }

    /// Whether a popover of uDeck's is on the screen now.
    static var isOpen: Bool {
        NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
    }
}

/// How tall an `OptionList` is: a short one as tall as its options; a long
/// one as tall as they are measured, no taller than `tallest`, where they
/// scroll. Told no height, a scroll view takes almost none, and a list of
/// fourteen options or more — the real claude's models — opened as an empty
/// strip (the operator, 12-04: «Почему у меня тут пусто?»). Until measured,
/// as tall as it may be.
struct ListHeight: ViewModifier {
    let short: Bool
    let measured: CGFloat?
    let tallest: CGFloat

    func body(content: Content) -> some View {
        if short {
            content.fixedSize(horizontal: false, vertical: true)
        } else {
            content.frame(height: min(measured ?? tallest, tallest))
        }
    }
}

/// A menu's options as uDeck draws them in a popover.
struct OptionList: View {
    let options: [MenuOption]
    let selected: String?
    let note: String?
    let prefix: String
    let theme: DeckTheme
    /// An option's button pressed (`MenuOptionButton`): its id, the list left
    /// open. Nil where nothing could be sent — the place menu, uDeck's own.
    var press: ((String) -> Void)? = nil
    /// The headings of the options' groups (0.9.37).
    var headings: [MenuGroup]? = nil
    /// A heading's button or a right-click action (0.9.37): its id, sent as a
    /// press with the list closed. Nil where nothing could be sent.
    var act: ((String) -> Void)? = nil
    /// An option dragged onto a group that takes it (`MenuGroup.drop`,
    /// 0.9.37): the option's id and the group's name; the list stays open.
    var drop: ((String, String) -> Void)? = nil
    /// A group heading dragged onto another group (the release after
    /// 0.9.38): the group moved and the one it goes before.
    var move: ((String, String) -> Void)? = nil
    let choose: (String) -> Void
    /// How tall the options are, measured: a long list scrolls in that much,
    /// up to `tallest`.
    @State private var measured: CGFloat?
    static let tallest: CGFloat = 420
    /// A list this long may not fit: it is given its height (`ListHeight`).
    static let longFrom = 14

    var body: some View {
        let groups = options.reduce(into: [(String?, [MenuOption])]()) { result, option in
            if let last = result.last, last.0 == option.group { result[result.count - 1].1.append(option) }
            else { result.append((option.group, [option])) }
        }
        // Options may be dragged only where some group takes them.
        let dragging = drop != nil && (headings ?? []).contains { $0.drop == true }
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    let heading = group.0.flatMap { title in headings?.first { $0.name == title } }
                    let target = heading?.drop == true ? heading?.name : nil
                    if let title = group.0, !title.isEmpty {
                        GroupHeading(title: title, heading: heading, count: group.1.count,
                                     prefix: prefix, theme: theme, act: act)
                            .modifier(DragOption(id: DropOnGroup.groupMark + title, text: title,
                                                 on: move != nil && target != nil))
                            .modifier(DropOnGroup(group: target, theme: theme, drop: drop, move: move))
                            .padding(.top, index == 0 ? 2 : 8).padding(.bottom, 2)
                    }
                    ForEach(group.1, id: \.id) { option in
                        HStack(spacing: 2) {
                            OptionRow(option: option, chosen: option.id == selected, theme: theme) { choose(option.id) }
                                .accessibilityIdentifier("\(prefix).\(option.id)")
                                .appKitMenu("\(prefix).\(option.id)") { [option, act, dark = theme.colorScheme == .dark] in
                                    act.flatMap { act in ActionsMenu.menu(option.actions, dark: dark, act: act) }
                                }
                                .modifier(DragOption(id: option.id, text: option.text, on: dragging))
                            if let button = option.button, let press {
                                OptionButtonView(button: button, theme: theme) { press(button.id) }
                                    .accessibilityIdentifier("\(prefix).\(option.id).button")
                            }
                        }
                        .modifier(DropOnGroup(group: target, theme: theme, drop: drop, move: move))
                    }
                }
                if let note, !note.isEmpty {
                    Divider().padding(.vertical, 4)
                    Text(note).font(theme.smallFont).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.bottom, 2)
                }
            }
            .padding(6)
            .background(GeometryReader { geometry in
                Color.clear
                    .onAppear { measured = geometry.size.height }
                    .onChange(of: geometry.size.height) { _, height in measured = height }
            })
        }
        .frame(minWidth: 200, maxWidth: 300, maxHeight: Self.tallest)
        .modifier(ListHeight(short: options.count < Self.longFrom, measured: measured, tallest: Self.tallest))
        .onDisappear { PopoverPresence.closedAt = ProcessInfo.processInfo.systemUptime }
    }
}

/// The heading of a menu's group (0.9.37): its name, and with a `MenuGroup` a
/// badge in its colour, the number of its options, a quiet mark, a plain sign
/// at its end — `＋`, no background — and a right-click menu.
private struct GroupHeading: View {
    let title: String
    let heading: MenuGroup?
    let count: Int
    let prefix: String
    let theme: DeckTheme
    let act: ((String) -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            if let badge = heading?.badge, !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, badge.count > 1 ? 3 : 0)
                    .frame(minWidth: 15, minHeight: 15)
                    .background(RoundedRectangle(cornerRadius: 4).fill(BarStyle.color(heading?.color ?? .gray)))
            }
            Text(title)
                .font(heading == nil ? theme.smallFont : theme.smallFont.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if heading?.count == true {
                Text("· \(count)").font(theme.smallFont).foregroundStyle(theme.dim)
            }
            if let mark = heading?.mark, !mark.isEmpty {
                Text(mark).font(.system(size: 10)).foregroundStyle(Color.purple.opacity(0.85)).lineLimit(1)
                    .help(heading?.markNote ?? "")
            }
            Spacer(minLength: 4)
            if let button = heading?.button, let act {
                HeadingButton(button: button, theme: theme) { act(button.id) }
                    .accessibilityIdentifier("\(prefix).group.\(title).button")
            }
        }
        .padding(.leading, 8).padding(.trailing, 4)
        .contentShape(Rectangle())
        .appKitMenu("\(prefix).group.\(title)") { [heading, act, dark = theme.colorScheme == .dark] in
            act.flatMap { act in ActionsMenu.menu(heading?.actions, dark: dark, act: act) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(prefix).group.\(title)")
    }
}

/// An option that can be dragged onto another group (0.9.37): its id goes
/// with it, its text is what is seen moving.
private struct DragOption: ViewModifier {
    let id: String
    let text: String
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content.draggable(id) {
                Text(text).font(.system(size: 13)).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.25)))
            }
        } else {
            content
        }
    }
}

/// A group's heading or option an option may be dropped on (0.9.37): lit
/// while one is over it.
private struct DropOnGroup: ViewModifier {
    let group: String?
    let theme: DeckTheme
    let drop: ((String, String) -> Void)?
    var move: ((String, String) -> Void)? = nil
    @State private var over = false

    /// What a dragged group heading carries before its name: an option's id
    /// never starts with it.
    static let groupMark = "\u{1}group:"

    func body(content: Content) -> some View {
        if let group, let drop {
            content
                .background(RoundedRectangle(cornerRadius: 6).fill(over ? Color.accentColor.opacity(0.16) : Color.clear))
                .dropDestination(for: String.self) { items, _ in
                    guard let id = items.first else { return false }
                    if id.hasPrefix(Self.groupMark) {
                        let moved = String(id.dropFirst(Self.groupMark.count))
                        guard let move, moved != group else { return false }
                        move(moved, group)
                        return true
                    }
                    drop(id, group)
                    return true
                } isTargeted: { over = $0 }
        } else {
            content
        }
    }
}

/// A heading's button: the sign alone, no background — only its colour
/// changes under the pointer.
private struct HeadingButton: View {
    let button: MenuOptionButton
    let theme: DeckTheme
    let press: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: press) {
            Text(button.label)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(hovering ? Color.accentColor : theme.muted)
                .frame(minWidth: 20, minHeight: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(button.note ?? "")
        .accessibilityLabel(button.note ?? button.label)
    }
}

/// A right-click menu of actions (0.9.37): the ones with a `group` gathered
/// into a submenu of that name, where the first of them stands; one that
/// undoes something red, after a line.
struct ActionsMenu: View {
    let actions: [UDeckPluginFormat.MenuAction]
    let act: (String) -> Void

    var body: some View {
        let parts = actions.reduce(into: [(String?, [UDeckPluginFormat.MenuAction])]()) { result, action in
            if let group = action.group, let index = result.firstIndex(where: { $0.0 == group }) {
                result[index].1.append(action)
            } else {
                result.append((action.group, [action]))
            }
        }
        ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
            if let name = part.0 {
                Menu(name) { ForEach(part.1, id: \.id) { item($0) } }
            } else {
                ForEach(part.1, id: \.id) { action in
                    if action.tone == .crit, index > 0 { Divider() }
                    item(action)
                }
            }
        }
    }

    private func item(_ action: UDeckPluginFormat.MenuAction) -> some View {
        Button(role: action.tone == .crit ? .destructive : nil) { act(action.id) } label: { Text(action.text) }
    }
}

/// The small button at an option's end: `✕` to close a session from the list
/// of them. Pressed, it sends `press` and leaves the list open.
private struct OptionButtonView: View {
    let button: MenuOptionButton
    let theme: DeckTheme
    let press: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: press) {
            Text(button.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? theme.text : theme.muted)
                .frame(minWidth: 22, minHeight: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Color.primary.opacity(0.1) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(button.note ?? "")
        .accessibilityLabel(button.note ?? button.label)
    }
}

private struct OptionRow: View {
    let option: MenuOption
    let chosen: Bool
    let theme: DeckTheme
    let choose: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                if let tone = option.tone {
                    Circle().fill(BarStyle.color(tone, theme)).frame(width: 6, height: 6)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.text).lineLimit(1).truncationMode(.tail)
                    if let note = option.note, !note.isEmpty {
                        Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if chosen { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.accentColor) }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(chosen ? Color.accentColor.opacity(0.18)
                : hovering ? Color.primary.opacity(0.08) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct BarButtonView: View {
    let button: BarButton
    let row: String
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Button {
            if let options = button.options, !options.isEmpty { open.toggle() } else { send(.press(id: button.id)) }
        } label: { face }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(button.note ?? "")
            .accessibilityIdentifier("row.button.\(button.id)")
            .popover(isPresented: $open, arrowEdge: .bottom) {
                OptionList(options: button.options ?? [], selected: nil, note: button.note,
                           prefix: "row.button.\(button.id)", theme: theme, press: { send(.press(id: $0)) },
                           act: { open = false; send(.press(id: $0)) }) { option in
                    open = false
                    send(.choose(row: row, menu: button.id, option: option))
                }
            }
    }

    /// A button named in words is drawn as one, a filled shape, so that
    /// «Сжать» does not read as a plain word beside the text around it (the
    /// operator's mock-up, 11-28); an icon or a sign — «✕» — stays bare, as
    /// on a title bar.
    private var worded: Bool { button.icon == nil && (button.label?.contains(where: \.isLetter) ?? false) }

    private var face: some View {
        HStack(spacing: 4) {
            if let icon = button.icon { BarStyle.icon(icon, 12) }
            if let label = button.label { Text(label).lineLimit(1) }
        }
        .font(theme.smallFont)
        .foregroundStyle(worded ? theme.text : theme.muted)
        .padding(.horizontal, worded ? 9 : 0)
        .frame(minWidth: 24, minHeight: 24)
        .background(RoundedRectangle(cornerRadius: 6).fill(fill))
        .overlay { if worded { RoundedRectangle(cornerRadius: 6).strokeBorder(theme.line) } }
        .contentShape(Rectangle())
    }

    private var fill: Color {
        if open { return worded ? theme.hoverFill(pressed: true) : theme.subtleFill }
        guard worded else { return .clear }
        return hovering ? theme.hoverFill(pressed: false) : theme.subtleFill
    }
}

extension Card {
    /// A bar the card opens with: drawn as the window's title line, in place
    /// of the name, so a card that names itself does not spend a line on it.
    var leadingBar: BarRow? {
        if case .bar(let bar)? = rows.first { bar } else { nil }
    }

    /// Whether the card holds a conversation, which takes the window's room.
    var hasFeed: Bool {
        rows.contains { if case .feed = $0 { true } else { false } }
    }
}

/// A scroll view that starts at its bottom, and otherwise lays out as any:
/// where the system can say so (macOS 15), for the first offset only.
private struct StartsAtTheBottom: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.defaultScrollAnchor(.bottom, for: .initialOffset)
        } else {
            content
        }
    }
}
