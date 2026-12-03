import CoreGraphics
import Foundation

/// A web page on this Mac an answer speaks of (`FeedEntry.pages`, Q270 «1»):
/// what its card says and where its window goes. Pure, tested here.
public enum LocalPage {
    /// «~/Workspace/udeck/report.html · 2 min ago».
    public static func line(path: String, home: String, modified: Date?, now: Date, language: Language) -> String {
        let shown = path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        guard let modified else { return shown }
        let format = RelativeDateTimeFormatter()
        format.locale = Locale(identifier: language.rawValue)
        format.unitsStyle = .short
        // A file written this second is not «in 0 seconds».
        return shown + " · " + format.localizedString(for: min(modified, now.addingTimeInterval(-1)), relativeTo: now)
    }

    /// What a page in its live window may not load from its own folder — the
    /// only one it reads: a content rule list. The page has scripts and the
    /// network, and a model wrote it, maybe with somebody else's words in it.
    /// WebKit gives it no file's text, but runs any file as a script and
    /// applies it as a style, and `token = "…"` of a `.toml` or an `.env` is a
    /// script that works (lab 47082165642: both came out of such a page). So
    /// scripts and styles are `.js`, `.mjs` and `.css` files, and nothing hidden
    /// is loaded at all.
    public static func rules(folder: URL) -> String {
        func rule(_ filter: String, _ action: String, types: String = "") -> String {
            let escaped = filter.replacingOccurrences(of: "\\", with: "\\\\")
            return #"{"trigger":{"url-filter":"\#(escaped)"\#(types)},"action":{"type":"\#(action)"}}"#
        }
        // The folder's own path may have hidden parts; what is in it may not.
        let inside = "^" + folder.absoluteString.map { $0.isLetter || $0.isNumber || "/:%_-".contains($0) ? String($0) : "\\" + String($0) }
            .joined()
        let web = ["js", "mjs", "css"].flatMap { ["^file:[^?#]*\\.\($0)$", "^file:[^?#]*\\.\($0)[?#]"] }
        let hidden = ["\\.", "%2e"].flatMap { [inside + $0, inside + ".*/" + $0] }
        return "[" + ([rule("^file:", "block", types: #","resource-type":["script","style-sheet"]"#)]
            + web.map { rule($0, "ignore-previous-rules") } + hidden.map { rule($0, "block") }).joined(separator: ",") + "]"
    }

    /// Where a page's window opens on `screen`, beside what it was opened
    /// from: to its right, to its left, or — with no room on either side —
    /// over it, against the screen's right edge. AppKit's coordinates.
    public static func frame(beside from: CGRect, on screen: CGRect) -> CGRect {
        let gap: CGFloat = 12
        let least: CGFloat = 380
        let height = min(max(from.height, 560), screen.height - 2 * gap)
        let y = min(max(from.maxY - height, screen.minY + gap), screen.maxY - gap - height)
        let right = screen.maxX - from.maxX - 2 * gap
        let left = from.minX - screen.minX - 2 * gap
        let wanted: CGFloat = 720
        if right >= least { return CGRect(x: from.maxX + gap, y: y, width: min(wanted, right), height: height) }
        if left >= least {
            let width = min(wanted, left)
            return CGRect(x: from.minX - gap - width, y: y, width: width, height: height)
        }
        let width = min(wanted, screen.width - 2 * gap)
        return CGRect(x: screen.maxX - gap - width, y: y, width: width, height: height)
    }
}
