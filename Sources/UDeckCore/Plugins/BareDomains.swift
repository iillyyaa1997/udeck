import Foundation

/// A site named without `https://` — «Войдёшь на nexusmods.com?» — is a link
/// too (the operator, 11-29: the domain was not highlighted). Only names
/// ending in a zone people visit, and not ones a file ends in: `notes.md`,
/// `main.rs`, `Xcode.app` stay text, unless written `www.` or followed by a
/// path. Not inside a path (`~/x/site.com`), an address (`me@site.com`) or a
/// longer name (`site.com.au`).
public enum BareDomains {
    /// Zones read as a site whenever they end a name.
    static let zones: Set<String> = [
        "com", "org", "net", "io", "dev", "ai", "co", "ru", "me", "gg", "tv", "info", "place", "uk", "de", "fr",
        "eu", "us", "ca", "xyz", "site", "online", "tech", "cloud", "ly", "to", "fm", "it", "nl", "se", "fi",
        "cz", "ua", "kz", "jp", "cn", "es", "ch", "at", "be", "dk", "gov", "edu", "biz", "su", "shop", "store",
    ]
    /// Zones that are also what files end in: a site only as `www.…` or with a path after it.
    static let fileLike: Set<String> = ["rs", "md", "sh", "py", "ts", "js", "pl", "so", "go", "rb", "app", "page", "cc"]

    private static let pattern: NSRegularExpression = {
        let label = "[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"
        // Not after a letter, a digit, `@`, `/`, `.`, `-`, `:` or `\`; the name, then a path or none;
        // not before more of a name.
        let expression = "(?<![\\w@/.\\-:\\\\])((?:\(label)\\.)+([A-Za-z]{2,10}))(/[^\\s<>()\\[\\]\"'`]*)?(?!\\.?[\\w\\-])"
        // A fixed expression: it compiles.
        return try! NSRegularExpression(pattern: expression)
    }()

    /// The sites named in `text`, each with where it is and where it goes.
    public static func find(in text: String) -> [(range: Range<String.Index>, url: URL)] {
        let whole = NSRange(text.startIndex..., in: text)
        return pattern.matches(in: text, range: whole).compactMap { match in
            guard let nameRange = Range(match.range(at: 1), in: text), let zoneRange = Range(match.range(at: 2), in: text)
            else { return nil }
            let name = text[nameRange], zone = text[zoneRange].lowercased()
            var path = Range(match.range(at: 3), in: text).map { String(text[$0]) } ?? ""
            // A sentence's end is not part of the path.
            while let last = path.last, ".,:;!?".contains(last) { path.removeLast() }
            let isSite = zones.contains(zone)
                || (fileLike.contains(zone) && (name.lowercased().hasPrefix("www.") || !path.isEmpty))
            guard isSite, let url = URL(string: "https://" + name + path) else { return nil }
            return (nameRange.lowerBound ..< text.index(nameRange.upperBound, offsetBy: path.count), url)
        }
    }
}
