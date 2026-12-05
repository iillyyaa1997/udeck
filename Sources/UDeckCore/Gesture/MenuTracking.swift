import Foundation

/// Whether a menu is open, for the gesture's guard.
///
/// The word comes from the system — a menu begun, a menu ended — and an end
/// can fail to come: on 12-05 a begin at 22:06:33 had no end until 22:09:43,
/// and for three minutes every push at the top of the screen was turned away
/// as «menuTracking» with no menu anywhere (the operator: «я не мог открыть
/// чат, наведя мышку на остров, много раз»). So past a moment the word is
/// held against the screen: a menu open is a menu's window on it, at the
/// pop-up menu level — measured on macOS 27: one window at 101 while an
/// `NSMenu` tracks, none before.
public enum MenuTracking {
    /// How long a menu said begun is believed with no window of it on screen:
    /// its window comes a moment after the word, and goes a moment after the
    /// end (on 27, still on screen right after the menu closed).
    public static let grace: TimeInterval = 1

    /// Open: said begun and not ended — and, past `grace`, a menu's window on
    /// screen as well. `menuOnScreen` is asked only then.
    public static func isOpen(said: Bool, since: TimeInterval?, now: TimeInterval, menuOnScreen: () -> Bool) -> Bool {
        guard said else { return false }
        guard let since, now - since >= grace else { return true }
        return menuOnScreen()
    }

    /// Whether any of the windows on screen, by their levels, is a menu's.
    public static func anyMenu(layers: [Int], menuLevel: Int) -> Bool {
        layers.contains(menuLevel)
    }
}
