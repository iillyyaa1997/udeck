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

    /// The folder a page may read from: its own, or as far above it as its
    /// own links go (`../style.css`) — never the home folder or above it.
    public static func readable(from path: String, html: String, home: String) -> String {
        var folder = (path as NSString).deletingLastPathComponent
        var up = 0
        while up < 8, html.contains("=\"" + String(repeating: "../", count: up + 1))
            || html.contains("='" + String(repeating: "../", count: up + 1)) { up += 1 }
        for _ in 0..<up {
            let above = (folder as NSString).deletingLastPathComponent
            guard above.hasPrefix(home + "/") else { break }
            folder = above
        }
        return folder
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
