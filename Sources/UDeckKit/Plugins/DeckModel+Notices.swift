import Foundation
import UDeckCore

extension DeckModel {
    /// Whether a plugin's notice is to be silent: a place showing what it is
    /// about is in front of the person, who is at the screen (Q257 «1»: a
    /// chat's sound only when he does not look at that chat).
    public func noticeIsSilent(_ notice: PluginNotice) -> Bool {
        guard !notice.views.isEmpty else { return false }
        let idle = personIdle()
        return PlaceSight.silent(notice.views, idle: idle.isFinite ? idle : .infinity, layout: layout,
                                 panelVisible: panelIsVisible, tabShown: tabShown, onScreen: placeOnScreen)
    }
}
