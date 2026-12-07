import AppKit
import SwiftUI
import UDeckPluginFormat

/// Right-click menus made by AppKit at the click, once.
///
/// SwiftUI's context menu is made again each time its view is drawn again, and
/// the panel is drawn again all the time while chats work: an open submenu of
/// it closed and opened under the pointer — the board's «Add plugin ›», then a
/// chats' group's «Вложить в… ›» (12-07: «появляется то исчезает и просто
/// моргает», «Все равно моргает»). A view offers its menu while the pointer is
/// over it — a fresh offer at every move, holding where the pointer is — and
/// takes it back when the pointer leaves. A right-click (or a control-click)
/// then gets the menu of the innermost view offering one there, made at that
/// moment; nothing redraws it while it is open. A view that offers no menu at
/// the point (the board over a card) passes the click on to the next.
@MainActor
enum HoverMenus {
    private struct Offer {
        var make: () -> NSMenu?
        var at: NSPoint
        var window: Int
        /// When the pointer came over the view: an inner view is entered
        /// after the one around it, and is asked first.
        let since: Int
    }

    private static var offers: [String: Offer] = [:]
    private static var entered = 0
    private static var monitor: Any?

    /// The view `owner` is under the pointer: its menu is `make`.
    static func offer(_ owner: String, _ make: @escaping () -> NSMenu?) {
        let at = NSEvent.mouseLocation
        let window = NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0)
        if var offer = offers[owner] {
            offer.make = make
            offer.at = at
            offer.window = window
            offers[owner] = offer
        } else {
            entered += 1
            offers[owner] = Offer(make: make, at: at, window: window, since: entered)
            // Views gone without hearing the pointer leave: the oldest go.
            if offers.count > 64, let oldest = offers.min(by: { $0.value.since < $1.value.since })?.key {
                offers[oldest] = nil
            }
        }
        watch()
    }

    /// The pointer left the view `owner`.
    static func withdraw(_ owner: String) {
        offers[owner] = nil
    }

    /// The offers made where `event` is — the same window, the same place give
    /// or take a point or two — innermost first.
    private static func offers(at event: NSEvent) -> [Offer] {
        guard let window = event.window else { return [] }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        return offers.values
            .filter { $0.window == window.windowNumber && abs($0.at.x - point.x) <= 3 && abs($0.at.y - point.y) <= 3 }
            .sorted { $0.since > $1.since }
    }

    private static func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            guard LinkMenuView.asksForAMenu(event), let view = event.window?.contentView else { return event }
            for offer in offers(at: event) {
                guard let menu = offer.make() else { continue }
                NSMenu.popUpContextMenu(menu, with: event, for: view)
                return nil
            }
            return event
        }
    }
}

extension View {
    /// This view's right-click menu, made by AppKit at the click (`HoverMenus`);
    /// `make` gives none where the view has nothing to offer.
    func appKitMenu(_ owner: String, _ make: @escaping () -> NSMenu?) -> some View {
        onContinuousHover { phase in
            switch phase {
            case .active: HoverMenus.offer(owner, make)
            case .ended: HoverMenus.withdraw(owner)
            }
        }
    }
}

extension ActionsMenu {
    /// A plugin's actions as an AppKit menu, as `ActionsMenu` draws them: the
    /// ones of a group in a submenu named by it, a line before a dangerous one
    /// (not the first part), its words red. Nil for no actions.
    static func menu(_ actions: [UDeckPluginFormat.MenuAction]?, dark: Bool, act: @escaping (String) -> Void) -> NSMenu? {
        guard let actions, !actions.isEmpty else { return nil }
        let parts = actions.reduce(into: [(String?, [UDeckPluginFormat.MenuAction])]()) { result, action in
            if let group = action.group, let index = result.firstIndex(where: { $0.0 == group }) {
                result[index].1.append(action)
            } else {
                result.append((action.group, [action]))
            }
        }
        let menu = NSMenu()
        // In the panel's appearance, not the Mac's: a dark panel's menu dark.
        menu.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for (index, part) in parts.enumerated() {
            if let name = part.0 {
                let list = NSMenu()
                for action in part.1 { list.addItem(item(action, act)) }
                let holder = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                holder.submenu = list
                menu.addItem(holder)
            } else {
                for action in part.1 {
                    if action.tone == .crit, index > 0 { menu.addItem(.separator()) }
                    menu.addItem(item(action, act))
                }
            }
        }
        return menu
    }

    private static func item(_ action: UDeckPluginFormat.MenuAction, _ act: @escaping (String) -> Void) -> NSMenuItem {
        let item = ActionMenuItem(title: action.text, identifier: "menu.action.\(action.id)") { act(action.id) }
        if action.tone == .crit {
            item.attributedTitle = NSAttributedString(string: action.text, attributes: [
                .foregroundColor: NSColor.systemRed, .font: NSFont.menuFont(ofSize: 0),
            ])
        }
        return item
    }
}
