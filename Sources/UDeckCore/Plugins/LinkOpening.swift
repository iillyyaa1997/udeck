import Foundation

/// Where a site from a card opens (12-06, Q306): in uDeck's own browser
/// always, the panel staying; in the person's own browser only with their
/// leave, asked «Открыть в твоём браузере?» — once, or always for a site.
public enum LinkOpening: String, Codable, CaseIterable, Sendable {
    /// In a window of uDeck's own beside the panel; the person's browser
    /// asked for by «В моём браузере» or ⌘-click.
    case udeck
    /// Every site asks first: in the person's browser, or in uDeck's.
    case askForMine

    /// What uDeck does when nobody chose.
    public static let standard = LinkOpening.udeck
}

/// Where one link goes.
public enum LinkRoute: Equatable, Sendable {
    /// A window of uDeck's own.
    case udeck
    /// The person asked first: «Только сейчас» / «Всегда для <сайт>» / «Нет, в uDeck».
    case ask
    /// Their browser, as they let it for this site always.
    case mine
    /// Not a site — `mailto:` and the like: the Mac's own app for it.
    case system
}

public enum LinkRouting {
    /// Sites that do not let one sign in inside an app's page: they ask for
    /// the person's browser by themselves, as «В моём браузере» does. Google
    /// says so of an app's web view («This browser or app may not be
    /// secure») — to be measured in the lab before it is relied on.
    public static let refuseInsideAnApp: Set<String> = ["accounts.google.com"]

    /// A site's name as it is kept and compared: lowercased, no `www.`.
    public static func site(of url: URL) -> String? {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Whether `url` is on a site the person let open in their browser
    /// always — the site itself or a part of it (`gist.github.com` of `github.com`).
    public static func isAllowed(_ url: URL, in sites: [String]) -> Bool {
        guard let site = site(of: url) else { return false }
        return sites.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    /// Where `url` goes: `toMine` when the person asked for their browser —
    /// ⌘-click, «В моём браузере», a link menu's «Открыть в моём браузере».
    public static func route(_ url: URL, mode: LinkOpening, sites: [String], toMine: Bool = false) -> LinkRoute {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), site(of: url) != nil else {
            return .system
        }
        if isAllowed(url, in: sites) { return .mine }
        if toMine || mode == .askForMine { return .ask }
        if let site = site(of: url), refuseInsideAnApp.contains(site) { return .ask }
        return .udeck
    }

    /// The sites with `site` let open always — once, in the order they came.
    public static func allowing(_ site: String, in sites: [String]) -> [String] {
        let site = site.lowercased()
        return sites.contains(site) ? sites : sites + [site]
    }
}
