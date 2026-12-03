/// What uDeck was started to do, by the words it was started with.
///
/// `uDeck --version` opened a second uDeck on 12-03: there was no such option,
/// and whatever is not one is to AppKit nothing at all. Two copies then took the
/// plugins from each other, and 15 chats were started again.
public enum LaunchArguments: Equatable, Sendable {
    case run
    case version
    /// Not a word uDeck knows: said, and nothing opened.
    case unknown(String)

    /// `arguments` without the program's own name. A `-Key value` is a default
    /// for this launch, which AppKit reads — the lab starts uDeck with those.
    public static func read(_ arguments: [String]) -> LaunchArguments {
        var rest = arguments[...]
        while let word = rest.popFirst() {
            if word == "--version" { return .version }
            guard word.hasPrefix("-"), !word.hasPrefix("--") else { return .unknown(word) }
            // The Finder's `-psn_0_1` has no value.
            if !word.hasPrefix("-psn_") { _ = rest.popFirst() }
        }
        return .run
    }
}
