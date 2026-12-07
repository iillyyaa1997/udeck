import AppKit

/// The menu of the board's free space, shown by AppKit at the right-click.
///
/// The grid offers it while the pointer is over the grid — a fresh offer at
/// every move, holding where the pointer is and where the cards are — and
/// takes it back when the pointer leaves. A right-click (or a control-click)
/// then gets the menu made at that moment, once: SwiftUI's own context menu is
/// made again each time its view is drawn again, and the panel is drawn again
/// all the time while chats work, so an open submenu of it closed and opened
/// under the pointer (12-07). Over a card the offer makes no menu, and the
/// click goes on to the card's own.
@MainActor
enum FreeSpaceMenu {
    private static var owner: UUID?
    private static var make: (() -> NSMenu?)?
    private static var monitor: Any?
    /// Where on the screen the pointer was at the offer, and the window under
    /// it: a right-click anywhere else is not on the grid — the grid may be
    /// gone without hearing the pointer leave — and is left alone.
    private static var at = NSPoint.zero
    private static var window = 0

    /// The grid of the tab with `owner` is under the pointer: its menu is `make`.
    static func offer(_ owner: UUID, _ make: @escaping () -> NSMenu?) {
        self.owner = owner
        self.make = make
        at = NSEvent.mouseLocation
        window = NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0)
        watch()
    }

    /// Whether `event` is where the last offer was made: the same window, the
    /// same place give or take a point or two.
    static func isWhereOffered(_ event: NSEvent) -> Bool {
        guard let eventWindow = event.window, eventWindow.windowNumber == window else { return false }
        let point = eventWindow.convertPoint(toScreen: event.locationInWindow)
        return abs(point.x - at.x) <= 3 && abs(point.y - at.y) <= 3
    }

    /// The pointer left the grid of the tab with `owner`: no menu of its any more.
    static func withdraw(_ owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        make = nil
    }

    private static func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            guard LinkMenuView.asksForAMenu(event), let make, isWhereOffered(event),
                  let view = event.window?.contentView, let menu = make() else { return event }
            NSMenu.popUpContextMenu(menu, with: event, for: view)
            return nil
        }
    }
}
