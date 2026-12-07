import AppKit
import SwiftUI
import UDeckCore

/// What a feed link's menu does with the card it is in (`FeedLinkMenu`): the
/// plugin told of a link opened with keys held, as a click is, and the
/// card's field, when it has one.
struct FeedLinkActions {
    let open: (URL, [String]) -> Void
    let put: ((String) -> Void)?
    /// A page in a window of uDeck's.
    let openPage: (URL) -> Void
}

extension EnvironmentValues {
    /// Set for a card's feed; nil elsewhere — no menu on a link there.
    @Entry var feedLinkActions: FeedLinkActions? = nil
}

/// A feed's text whose links have a menu on a right-click (Q205 «1», Q207
/// «1»): open, Quick Look, Finder, copy, put in the field; a site's open in
/// the browser and copy.
///
/// SwiftUI says nothing of which link a click is on, and a feed's text is
/// selectable, which it draws itself: no text view of AppKit's under the
/// pointer to ask (lab 46788418401), no renderer of ours called
/// (46789798667), no link in the accessibility at that point. So the text
/// is laid out again here, as wide, in the same font and with the same room
/// between lines, to find the character under a right-click (46796541058,
/// a link on a paragraph's third line); a right-click on a link is taken before
/// anything else sees it (`LinkMenuView.watch`), and every other click —
/// a link opened, text selected, the text's own menu elsewhere — goes on.
struct LinkedText: View {
    let text: AttributedString
    let theme: DeckTheme
    /// The text's size and weight, as its font: the body's unless said.
    var size: CGFloat?
    var weight: NSFont.Weight = .regular
    @Environment(\.feedLinkActions) private var actions
    @Environment(\.lineSpacing) private var lineSpacing
    @Environment(\.strings) private var strings

    var body: some View {
        if let actions, text.runs.contains(where: { $0.link != nil }) {
            Text(text)
                .overlay(LinkMenuCatcher(text: text, size: size ?? theme.textSize, weight: weight, lineSpacing: lineSpacing,
                                         actions: actions, strings: strings, dark: theme.colorScheme == .dark))
        } else {
            Text(text)
        }
    }
}

/// A view over the text, there to know the text's place and what it says.
private struct LinkMenuCatcher: NSViewRepresentable {
    let text: AttributedString
    let size: CGFloat
    let weight: NSFont.Weight
    let lineSpacing: CGFloat
    let actions: FeedLinkActions
    let strings: Strings
    let dark: Bool

    func makeNSView(context: Context) -> LinkMenuView { LinkMenuView() }

    func updateNSView(_ view: LinkMenuView, context: Context) {
        view.text = text
        view.size = size
        view.weight = weight
        view.lineSpacing = lineSpacing
        view.actions = actions
        view.strings = strings
        view.dark = dark
    }
}

final class LinkMenuView: NSView {
    var text = AttributedString()
    var size: CGFloat = 13
    var weight: NSFont.Weight = .regular
    var lineSpacing: CGFloat = 0
    var actions: FeedLinkActions?
    var strings: Strings?
    var dark = true

    /// Clicks are the text's: a right-click on a link is taken before any
    /// view sees it (`watch`), whatever SwiftUI puts on top.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        Self.live.removeAll { $0.view == nil }
        if window != nil, !Self.live.contains(where: { $0.view === self }) { Self.live.append(Weak(view: self)) }
        Self.watch()
    }

    private struct Weak { weak var view: LinkMenuView? }
    private static var live: [Weak] = []
    private static var monitor: Any?

    /// One watch over the application's right-clicks (and control-clicks):
    /// on a link in a feed's text, its menu, and the click goes no further;
    /// anywhere else, on as ever.
    private static func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            guard asksForAMenu(event), let window = event.window else { return event }
            for entry in live {
                guard let view = entry.view, view.window === window else { continue }
                let point = view.convert(event.locationInWindow, from: nil)
                guard view.isUnder(event) else { continue }
                guard let url = Self.link(in: view.text, size: view.size, weight: view.weight, lineSpacing: view.lineSpacing,
                                          within: view.bounds.size, at: point) else { return event }
                view.showMenu(for: event, url: url)
                return nil
            }
            return event
        }
    }

    /// The click is on this text where it shows: inside the part of it its
    /// scroll view does not clip, and nothing else — a popover, the field
    /// a scrolled-away text is under — is what the window has there.
    func isUnder(_ event: NSEvent) -> Bool {
        guard let window, !isHiddenOrHasHiddenAncestor else { return false }
        let point = convert(event.locationInWindow, from: nil)
        // Both: a hosted view's visible rectangle is not always within its bounds (lab 46793573681).
        guard bounds.contains(point), visibleRect.contains(point) else { return false }
        // The content view's superview is the window's frame: its points are the window's.
        guard let scroll = enclosingScrollView, let hit = window.contentView?.hitTest(event.locationInWindow)
        else { return true }
        return hit === scroll || hit.isDescendant(of: scroll)
    }

    static func asksForAMenu(_ event: NSEvent) -> Bool {
        event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
    }

    /// The link at `point` in `text` laid out as wide as `drawn` in the
    /// system font of `size` and `weight` — bold, italic and code as SwiftUI
    /// draws them — with `lineSpacing` between lines: the character there,
    /// its own rectangle, not merely the nearest. SwiftUI's lines are a
    /// little taller than TextKit's (15 points to 14.3 at 12, lab 46795074231),
    /// so the point goes down the laid-out text as far as it is down the drawn.
    static func link(in text: AttributedString, size: CGFloat, weight: NSFont.Weight, lineSpacing: CGFloat,
                     within drawn: CGSize, at point: CGPoint) -> URL? {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let built = NSMutableAttributedString()
        for run in text.runs {
            let intent = run.inlinePresentationIntent ?? []
            var font = intent.contains(.code) ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
                : NSFont.systemFont(ofSize: size, weight: weight)
            if intent.contains(.stronglyEmphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
            if intent.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph]
            if let link = run.link { attributes[.link] = link }
            built.append(NSAttributedString(string: String(text[run.range].characters), attributes: attributes))
        }
        let storage = NSTextStorage(attributedString: built)
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: max(1, drawn.width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        manager.ensureLayout(for: container)
        guard manager.numberOfGlyphs > 0 else { return nil }
        let laidOut = manager.usedRect(for: container).height
        let point = drawn.height > 0 && laidOut > 0 ? CGPoint(x: point.x, y: point.y * laidOut / drawn.height) : point
        var fraction: CGFloat = 0
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: &fraction)
        let rect = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard rect.insetBy(dx: -2, dy: -2).contains(point) else { return nil }
        return storage.attribute(.link, at: manager.characterIndexForGlyph(at: glyph), effectiveRange: nil) as? URL
    }

    func showMenu(for event: NSEvent, url: URL) {
        guard let actions, let strings else { return }
        let kind = FeedLinkMenu.kind(of: url) { path in
            var folder: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
        }
        let menu = NSMenu()
        // In the panel's appearance, not the Mac's: a dark panel's menu dark.
        menu.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for item in FeedLinkMenu.items(for: kind, hasField: actions.put != nil) {
            let action = item.action
            menu.addItem(ActionMenuItem(title: strings(item.phrase), identifier: Self.identifier(action)) {
                Self.run(action, url: url, actions: actions)
            })
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    /// What the lab reads a menu's item by.
    static func identifier(_ action: FeedLinkMenu.Action) -> String {
        switch action {
        case .open(let keys): "feed.link.open" + keys.map { "." + $0 }.joined()
        case .openInBrowser: "feed.link.browser"
        case .openInWindow: "feed.link.window"
        case .copy: "feed.link.copy"
        case .putInTheField: "feed.link.field"
        }
    }

    static func run(_ action: FeedLinkMenu.Action, url: URL, actions: FeedLinkActions) {
        switch action {
        case .open(let keys): actions.open(url, keys)
        case .openInBrowser: PageWindows.openInBrowser(url)
        case .openInWindow: actions.openPage(url)
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .putInTheField(let path): actions.put?(path)
        }
    }
}

/// A menu item that runs a closure.
/// A menu item that runs a closure: the AppKit menus uDeck makes itself.
final class ActionMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, identifier: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        self.identifier = NSUserInterfaceItemIdentifier(identifier)
        setAccessibilityIdentifier(identifier)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not from a nib") }

    @objc private func fire() { run() }
}
