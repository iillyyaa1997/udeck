import AppKit
import SwiftUI
import UDeckCore
@preconcurrency import WebKit

/// How a page's window is drawn: the panel's look, and the chat it came from.
struct PageLook {
    let theme: DeckTheme
    let strings: Strings
    /// The chat's square, when the card says one.
    let chat: SideItem?
}

/// Web pages in windows of uDeck's own (Q207 «1», Q270 «1»): an answer's
/// `.html` file, live — drawn again whenever the file changes — beside the
/// panel it was opened from; a site, from a link's menu.
@MainActor
public final class PageWindows: NSObject, NSWindowDelegate {
    public static let shared = PageWindows()
    static let dockHolder = "pages"

    private var pages: [(window: NSWindow, page: LivePage)] = []

    /// The page in its window, in front if it has one already — above the
    /// panel while that is out, an ordinary window once it is gone.
    func show(_ url: URL, look: PageLook, beside from: CGRect, overThePanel: Bool) {
        let level = overThePanel ? Self.abovePanel : .normal
        if let open = pages.first(where: { $0.page.url == url }) {
            open.window.level = level
            open.window.orderFrontRegardless()
            return
        }
        let page = LivePage(url: url)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 320, height: 240)
        window.appearance = NSAppearance(named: look.theme.colorScheme == .dark ? .darkAqua : .aqua)
        window.title = url.lastPathComponent
        window.identifier = NSUserInterfaceItemIdentifier("page")
        window.delegate = self
        let content = PageWindowContent(page: page, look: look) { [weak window] in window?.close() }
        window.contentView = NSHostingView(rootView: content)
        // Beside another page's, a step down and left of it.
        let screen = NSScreen.screens.first { $0.frame.intersects(from) } ?? NSScreen.main
        let step = CGFloat(pages.count % 6) * 22
        if let visible = screen?.visibleFrame {
            let place = LocalPage.frame(beside: from, on: visible)
            window.setFrame(place.offsetBy(dx: -step, dy: -step).intersection(visible), display: false)
        }
        window.level = level
        pages.append((window, page))
        inTheDock = true
        DockPresence.hold(Self.dockHolder)
        window.orderFrontRegardless()
    }

    private static var abovePanel: NSWindow.Level { NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1) }

    private var panelIsOut = false
    private var inTheDock = false

    /// The panel came out or went away: the pages opened over it are ordinary
    /// windows then.
    public func panel(isOut: Bool) {
        panelIsOut = isOut
        guard !isOut else { return }
        for (window, _) in pages where window.level != .normal { window.level = .normal }
        letTheDockGo()
    }

    /// With no page open, uDeck is in the Dock for them no more.
    private func letTheDockGo() {
        guard pages.isEmpty, inTheDock else { return }
        inTheDock = false
        DockPresence.release(Self.dockHolder)
    }

    public func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        pages.first { $0.window === closing }?.page.stop()
        pages.removeAll { $0.window === closing }
        // Out of the Dock uDeck gives way to another application, and the panel
        // goes with it: while it is out uDeck stays, and the panel has the
        // keyboard again.
        guard !panelIsOut else {
            NSApp.windows.first { $0 is DeckPanel }?.makeKey()
            return
        }
        letTheDockGo()
    }

    /// In the browser, whatever opens `.html` files otherwise — an editor.
    static func openInBrowser(_ url: URL) {
        guard url.isFileURL, let site = URL(string: "https://example.com"),
              let browser = NSWorkspace.shared.urlForApplication(toOpen: site)
        else {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// A page shown in a window: the view it is drawn in, and the watch on its file.
@MainActor
@Observable
final class LivePage: NSObject, WKNavigationDelegate, WKUIDelegate {
    let url: URL
    private(set) var title = ""
    @ObservationIgnored let view = WKWebView(frame: .zero)
    @ObservationIgnored private var watch: Timer?
    @ObservationIgnored private var titleWatch: NSKeyValueObservation?
    @ObservationIgnored private var seen: Date?
    /// The folder it reads its pictures, scripts and styles from.
    @ObservationIgnored private var reads: URL?
    @ObservationIgnored private var stopped = false

    init(url: URL) {
        self.url = url
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        view.setAccessibilityIdentifier("page.web")
        titleWatch = view.observe(\.title) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.title = view.title ?? "" }
        }
        guard url.isFileURL else {
            load()
            return
        }
        Task {
            // Its folder is read only once what it may not load there is told
            // (`LocalPage.rules`); failing that, the page alone.
            let folder = url.deletingLastPathComponent()
            if let rules = await LocalPages.rules("page", LocalPage.rules(folder: folder)) {
                view.configuration.userContentController.add(rules)
                reads = folder
            }
            guard !stopped else { return }
            load()
            keepUp()
        }
    }

    /// Looked at rather than watched: an editor saves by putting another file
    /// in its place, which ends a watch on the old one.
    private func keepUp() {
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    func load() {
        seen = LocalPages.modified(url)
        if url.isFileURL {
            view.loadFileURL(url, allowingReadAccessTo: reads ?? url)
        } else {
            view.load(URLRequest(url: url))
        }
    }

    func reload() {
        seen = LocalPages.modified(url)
        if view.url == nil { load() } else { view.reload() }
    }

    private func look() {
        guard let now = LocalPages.modified(url), now != seen else { return }
        reload()
    }

    func stop() {
        stopped = true
        watch?.invalidate()
        watch = nil
        view.stopLoading()
    }

    /// A link from a page on this Mac to a site is the browser's, as a link
    /// in the feed is.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard url.isFileURL, action.navigationType == .linkActivated, let to = action.request.url, !to.isFileURL
        else { return .allow }
        NSWorkspace.shared.open(to)
        return .cancel
    }

    /// A link to a new window: the browser's too.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView?
    {
        if let to = action.request.url { PageWindows.openInBrowser(to) }
        return nil
    }
}

/// A page's window: what it is, ⟳, the browser and ✕ over the page itself.
private struct PageWindowContent: View {
    let page: LivePage
    let look: PageLook
    let close: () -> Void

    var body: some View {
        let theme = look.theme
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let chat = look.chat { SideSquare(item: chat, theme: theme, size: 20) }
                Text(page.title.isEmpty ? page.url.lastPathComponent : page.title)
                    .font(theme.bodyFont.weight(.semibold)).foregroundStyle(theme.text)
                    .accessibilityIdentifier("page.title")
                Text(page.url.isFileURL ? page.url.lastPathComponent : page.url.host() ?? "")
                    .font(theme.smallFont).foregroundStyle(theme.dim)
                Spacer(minLength: 8)
                button("arrow.clockwise", .pageReload, "page.reload") { page.reload() }
                Button(look.strings(.pageInBrowser)) { PageWindows.openInBrowser(page.view.url ?? page.url) }
                    .buttonStyle(.bordered).controlSize(.small)
                    .accessibilityIdentifier("page.browser")
                button("xmark", .pageClose, "page.close", action: close)
                    .keyboardShortcut("w", modifiers: .command)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(theme.windowFill)
            WebPage(view: page.view)
        }
        .background(.regularMaterial)
        .environment(\.colorScheme, theme.colorScheme)
        .ignoresSafeArea()
    }

    private func button(_ symbol: String, _ says: Phrase, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(look.theme.smallFont.weight(.semibold)).foregroundStyle(look.theme.muted)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(look.strings(says))
        .accessibilityLabel(look.strings(says))
        .accessibilityIdentifier(id)
    }
}

private struct WebPage: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
