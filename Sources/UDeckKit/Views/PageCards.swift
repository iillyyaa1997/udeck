import AppKit
import SwiftUI
import UDeckCore
@preconcurrency import WebKit

/// The pages an answer speaks of (`FeedEntry.pages`), each a card under it:
/// its picture — made from the file, nothing fetched — its title, path and
/// when it changed. A click opens it in a window of uDeck's, ⌘ in the
/// browser (Q270 «1»).
struct PageCards: View {
    let paths: [String]
    let theme: DeckTheme
    let entryID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(paths.enumerated()), id: \.element) { index, path in
                PageCard(url: URL(fileURLWithPath: path), theme: theme, id: "row.feed.\(entryID).page.\(index)")
            }
        }
        .padding(.top, 4)
    }
}

private struct PageCard: View {
    let url: URL
    let theme: DeckTheme
    let id: String
    @Environment(\.strings) private var strings
    @Environment(\.feedLinkActions) private var links
    @State private var picture: LocalPages.Picture?
    @State private var modified: Date?
    @State private var now = Date()
    @State private var looked = false

    private static let size = CGSize(width: 118, height: 74)

    var body: some View {
        // As tall before its picture is made as after: the feed does not move.
        HStack(alignment: .center, spacing: 10) {
            Group {
                if let image = picture?.image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: gone ? "questionmark.folder" : "doc.richtext").foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.subtleFill)
                }
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(theme.bodyFont.weight(.semibold)).foregroundStyle(theme.text)
                Text(gone ? strings(.pageGone)
                    : LocalPage.line(path: url.path, home: NSHomeDirectory(), modified: modified, now: now, language: strings.language))
                    .font(theme.smallFont).foregroundStyle(theme.muted).truncationMode(.middle)
                HStack(spacing: 6) {
                    Button(strings(.pageOpen)) { open() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier(id + ".open")
                    Button(strings(.pageInBrowser)) { PageWindows.openInBrowser(url) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(id + ".browser")
                }
                .controlSize(.small)
                .disabled(gone)
                // The system draws these: in the panel's appearance, not the Mac's.
                .environment(\.colorScheme, theme.colorScheme)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: 420, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.text.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
        .contentShape(Rectangle())
        .onTapGesture { if !gone { open() } }
        .contextMenu { menu }
        .help(url.path)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
        .task(id: url) { await keep() }
    }

    private var gone: Bool { looked && modified == nil }

    private var title: String {
        let said = picture?.title ?? ""
        return said.isEmpty ? url.lastPathComponent : said
    }

    private func open() {
        if NSEvent.modifierFlags.contains(.command) { return PageWindows.openInBrowser(url) }
        links?.openPage(url)
    }

    @ViewBuilder
    private var menu: some View {
        Button(strings(.feedLinkOpenInWindow)) { links?.openPage(url) }
        Button(strings(.feedLinkOpenInBrowser)) { PageWindows.openInBrowser(url) }
        if let links {
            Button(strings(.feedLinkOpenInEditor)) { links.open(url, []) }
            Button(strings(.feedLinkShowInFinder)) { links.open(url, ["command"]) }
        }
        Button(strings(.feedLinkCopyPath)) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        }
        if let put = links?.put { Button(strings(.feedLinkPutInTheField)) { put(url.path) } }
    }

    /// The picture made, and again when the file changes, while the card shows.
    private func keep() async {
        while !Task.isCancelled {
            let changed = LocalPages.modified(url)
            now = Date()
            if changed != modified || !looked {
                modified = changed
                looked = true
                if changed != nil { picture = await LocalPages.shared.picture(of: url) }
            }
            try? await Task.sleep(for: .seconds(5))
        }
    }
}

/// Pictures of pages on this Mac, one made at a time and kept: the file drawn
/// in a web view of its own with no scripts, and nothing let out to the network.
@MainActor
final class LocalPages {
    static let shared = LocalPages()

    struct Picture {
        let title: String
        let image: NSImage?
    }

    private var made: [String: Picture] = [:]
    private var last: Task<Picture, Never>?

    nonisolated static func modified(_ url: URL) -> Date? {
        guard url.isFileURL else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// The folder the page may read its pictures and styles from.
    static func readable(_ url: URL) -> URL {
        let html = (try? Data(contentsOf: url, options: .mappedIfSafe)).map { String(decoding: $0.prefix(400_000), as: UTF8.self) } ?? ""
        return URL(fileURLWithPath: LocalPage.readable(from: url.path, html: html, home: NSHomeDirectory()), isDirectory: true)
    }

    func picture(of url: URL) async -> Picture {
        let key = url.path + "|" + String(Self.modified(url)?.timeIntervalSince1970 ?? 0)
        if let done = made[key] { return done }
        let before = last
        let task = Task { () -> Picture in
            _ = await before?.value
            return await Self.draw(url)
        }
        last = task
        let picture = await task.value
        if made.count > 60 { made.removeAll() }
        made[key] = picture
        return picture
    }

    private static func draw(_ url: URL) async -> Picture {
        // Without the rules nothing is drawn: a picture is not worth a request.
        guard let rules = await offline() else { return Picture(title: "", image: nil) }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.userContentController.add(rules)
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 960, height: 602), configuration: configuration)
        await PageLoad().load(url, in: view)
        let snapshot = WKSnapshotConfiguration()
        snapshot.snapshotWidth = 236
        let image = try? await view.takeSnapshot(configuration: snapshot)
        return Picture(title: view.title ?? "", image: image)
    }

    private static var rules: WKContentRuleList?

    /// Every load but a file's, blocked.
    private static func offline() async -> WKContentRuleList? {
        if let rules { return rules }
        let blocks = ["^https?://", "^wss?://", "^ftp://"].map { #"{"trigger":{"url-filter":"\#($0)"},"action":{"type":"block"}}"# }
        do {
            rules = try await WKContentRuleListStore.default()
                .compileContentRuleList(forIdentifier: "offline", encodedContentRuleList: "[" + blocks.joined(separator: ",") + "]")
        } catch {
            DeckLog.panel.error("pages: no rules to draw them offline with: \(error.localizedDescription, privacy: .public)")
        }
        return rules
    }
}

/// One page's load, waited for: to its end, or as far as it came in 6 seconds.
@MainActor
private final class PageLoad: NSObject, WKNavigationDelegate {
    private var waiting: CheckedContinuation<Void, Never>?

    func load(_ url: URL, in view: WKWebView) async {
        view.navigationDelegate = self
        await withCheckedContinuation { continuation in
            waiting = continuation
            view.loadFileURL(url, allowingReadAccessTo: LocalPages.readable(url))
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.arrived() }
        }
    }

    private func arrived() {
        waiting?.resume()
        waiting = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { arrived() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { arrived() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { arrived() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { arrived() }
}
