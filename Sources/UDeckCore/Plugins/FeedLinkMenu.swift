import Foundation

/// A feed link's menu on a right-click (the operator's «1» to Q205 and Q207):
/// what the link is, and what the menu offers for it. Pure, so that it is
/// tested here rather than through the panel.
///
/// A file or a folder is the plugin's to open, as a click on it is — a plain
/// click opens a file in the editor at its line and a folder in Finder, ⌘
/// shows it in Finder, ⌥ in Quick Look (uDeck 0.9.27) — so those items send
/// the same `link` event with the same keys. Copying, and putting the path in
/// the card's field, are uDeck's own; a site opens in the browser.
public enum FeedLinkMenu {
    public enum Kind: Equatable, Sendable {
        /// A file, and the line the link points at (`#L12`).
        case file(path: String, line: Int?)
        case folder(path: String)
        /// A web page or a mail address: what the system opens.
        case site(String)
        /// Anything else a plugin linked: its own to open.
        case other(String)
    }

    public enum Action: Equatable, Sendable {
        /// The `link` event to the plugin, as a click with these keys held.
        case open(keys: [String])
        case openInBrowser
        /// A page — a site's, or an `.html` file's — in a window of uDeck's.
        case openInWindow
        case copy(String)
        /// Put in the card's field, after what is written there.
        case putInTheField(String)
    }

    public struct Item: Equatable, Sendable {
        public let phrase: Phrase
        public let action: Action

        public init(_ phrase: Phrase, _ action: Action) {
            self.phrase = phrase
            self.action = action
        }
    }

    /// What `url` is: a `file:` link a file or a folder, as `isDirectory`
    /// says of its path; `http`, `https` and `mailto` a site.
    public static func kind(of url: URL, isDirectory: (String) -> Bool) -> Kind {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto":
            return .site(url.absoluteString)
        case "file":
            let path = url.path
            if isDirectory(path) { return .folder(path: path) }
            return .file(path: path, line: line(of: url))
        default:
            return .other(url.absoluteString)
        }
    }

    /// The line in a link's fragment: `L12`, or `L12-L20` from its first.
    static func line(of url: URL) -> Int? {
        guard let fragment = url.fragment, fragment.hasPrefix("L") else { return nil }
        let digits = fragment.dropFirst().prefix { $0.isNumber }
        return Int(digits)
    }

    /// The menu for a link of `kind`; putting it in the field only when the
    /// card has one.
    public static func items(for kind: Kind, hasField: Bool) -> [Item] {
        switch kind {
        case .file(let path, _):
            let page = ["html", "htm"].contains((path as NSString).pathExtension.lowercased())
            return (page ? [Item(.feedLinkOpenInWindow, .openInWindow), Item(.feedLinkOpenInBrowser, .openInBrowser)] : [])
                + [Item(.feedLinkOpenInEditor, .open(keys: [])),
                   Item(.feedLinkQuickLook, .open(keys: ["option"])),
                   Item(.feedLinkShowInFinder, .open(keys: ["command"])),
                   Item(.feedLinkCopyPath, .copy(path))]
                + (hasField ? [Item(.feedLinkPutInTheField, .putInTheField(path))] : [])
        case .folder(let path):
            return [Item(.feedLinkOpenInFinder, .open(keys: [])),
                    Item(.feedLinkCopyPath, .copy(path))]
                + (hasField ? [Item(.feedLinkPutInTheField, .putInTheField(path))] : [])
        case .site(let address):
            // A mail address is no page.
            let page = address.lowercased().hasPrefix("http")
            return [Item(.feedLinkOpenInBrowser, .openInBrowser)]
                + (page ? [Item(.feedLinkOpenInWindow, .openInWindow)] : [])
                + [Item(.feedLinkCopyAddress, .copy(address))]
        case .other(let address):
            return [Item(.feedLinkOpen, .open(keys: [])),
                    Item(.feedLinkCopyAddress, .copy(address))]
        }
    }

    /// What is in a field once `path` is put in it: after a space, unless the
    /// field is empty or already ends in one.
    public static func put(_ path: String, after text: String) -> String {
        guard !text.isEmpty else { return path }
        return text.last?.isWhitespace == true ? text + path : text + " " + path
    }
}
