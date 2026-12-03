import Foundation
import UDeckAgents

/// Where what came before a chat's feed in memory is read from.
public enum EarlierSource: Sendable, Equatable {
    /// Claude's transcript, up to this byte of it: where a line begins.
    case file(URL, before: UInt64)
    /// A Codex thread's turns, after this cursor of its server's.
    case turns(cursor: String)
}

/// What the person scrolled up to, read in pages while they are up there and
/// let go once back at the newest (the operator, 11-28: «хочется чтобы чат
/// подгружался, но при этом лишнее выгружалось для экономии»; 12-03: «почему
/// еще нет прогрузки чата всего что было ранее?»).
struct EarlierFeed {
    var items: [FeedItem] = []
    /// Where the next page is, once one was read.
    var next: EarlierSource?
    var begun = false
    var loading = false
}

extension SessionHistory {
    /// A page of a transcript: its items, and the byte its first line begins at.
    public struct Page: Sendable {
        public var items: [FeedItem]
        public var start: UInt64
    }

    /// The last items of `file` before byte `end` — the file's end without
    /// one — at least `count` of them while there are: whole lines, `bytes` of
    /// the file at a time from there back, each parsed once. A chat of weeks is
    /// a hundred megabytes; a page of it is read in the same time as the last.
    public static func page(of file: URL, before end: UInt64? = nil, atLeast count: Int = 60, bytes: Int = 1_000_000) -> Page {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return Page(items: [], start: 0) }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        var start = min(end ?? size, size)
        var entries: [ClaudeTranscript.Entry] = []
        var piece = UInt64(bytes)
        while start > 0 {
            let from = start > piece ? start - piece : 0
            try? handle.seek(toOffset: from)
            guard let data = try? handle.read(upToCount: Int(start - from)), !data.isEmpty else { break }
            // It begins mid-line, unless it is the file's beginning: a line
            // longer than the piece takes a longer one.
            guard let line = from == 0 ? data.startIndex : data.firstIndex(of: 10).map({ $0 + 1 }), line < data.endIndex else {
                piece *= 2
                continue
            }
            piece = UInt64(bytes)
            start = from + UInt64(line - data.startIndex)
            entries = ClaudeTranscript(contents: String(decoding: data[line...], as: UTF8.self)).entries + entries
            let items = feed(of: entries, limit: .max)
            if items.count >= count { return Page(items: items, start: start) }
        }
        return Page(items: feed(of: entries, limit: .max), start: 0)
    }
}

extension FeedItem {
    /// As it is in what came before: its results are read with the page they
    /// are in, so a call without one is not one still running.
    var over: FeedItem {
        guard case .tool(let id, let name, let summary, nil) = self else { return self }
        return .tool(id: id, name: name, summary: summary, result: ToolOutcome(isError: false, preview: ""))
    }
}
