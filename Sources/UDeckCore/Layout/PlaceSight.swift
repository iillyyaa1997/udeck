import Foundation

/// Whether what a plugin's notice is about is in front of the person now —
/// the places it names (`PluginNotice.views`) on the screen, and the person
/// at it. Then the notice is silent: a chat's sound only when he does not look
/// at that chat (the operator's Q257 «1»).
public enum PlaceSight {
    /// No key pressed and the pointer still this long: the person is away,
    /// whatever the screen shows.
    public static let away: TimeInterval = 60

    /// Whether one of `views` is on the screen: a card on its cell while the
    /// panel shows its tab and no whole tab over it, a whole tab while the
    /// panel shows it, a window of its own or a mini window that `onScreen`
    /// says is seen.
    public static func inFront(_ views: [String], layout: DeckLayout, panelVisible: Bool, tabShown: UUID?,
                               onScreen: (UUID) -> Bool) -> Bool {
        views.compactMap(UUID.init(uuidString:)).contains { id in
            guard let found = layout.window(withID: id) else { return false }
            switch found.window.place {
            case .card: return panelVisible && tabShown == nil && layout.selectedTabID == found.tabID
            case .tab: return panelVisible && tabShown == id
            case .window, .mini: return onScreen(id)
            }
        }
    }

    /// Whether a notice about `views` is silent: the person at the screen —
    /// at the keyboard or the pointer within `away` — and one of them in front.
    public static func silent(_ views: [String], idle: TimeInterval, layout: DeckLayout, panelVisible: Bool,
                              tabShown: UUID?, onScreen: (UUID) -> Bool) -> Bool {
        !views.isEmpty && idle < away
            && inFront(views, layout: layout, panelVisible: panelVisible, tabShown: tabShown, onScreen: onScreen)
    }
}
