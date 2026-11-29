import Foundation
import Testing
@testable import UDeckCore

/// A site named without `https://` is a link (the operator, 11-29: «Войдёшь
/// на nexusmods.com в Chrome?» — the domain was not highlighted).
@Suite("Sites named without https://")
struct BareDomainsTests {
    func sites(_ text: String) -> [String] { BareDomains.find(in: text).map { String(text[$0.range]) } }
    func urls(_ text: String) -> [String] { BareDomains.find(in: text).map(\.url.absoluteString) }

    @Test("a name ending in a zone people visit, with its path, a sentence's end left out")
    func found() {
        #expect(sites("Войдёшь на nexusmods.com в Chrome?") == ["nexusmods.com"])
        #expect(urls("Войдёшь на nexusmods.com в Chrome?") == ["https://nexusmods.com"])
        #expect(urls("see github.com/iillyyaa1997/udeck.") == ["https://github.com/iillyyaa1997/udeck"])
        #expect(urls("(ha.unicorns.place), docs.anthropic.com and x.ai!") ==
                ["https://ha.unicorns.place", "https://docs.anthropic.com", "https://x.ai"])
        #expect(urls("Nexusmods.COM") == ["https://Nexusmods.COM"])
    }

    @Test("files, paths, addresses, longer names and versions stay text")
    func notFound() {
        for text in ["notes.md", "src/main.rs", "~/Workspace/site.com", "me@unicorns.place", "nexusmods.com.au",
                     "Xcode.app", "Node.js", "Info.plist", "v0.9.39", "e.g. this", "https://nexusmods.com",
                     "Package.swift", "U.S. law", "file:nexusmods.com", "a-b.com-c"] {
            #expect(sites(text).isEmpty, "\(text)")
        }
    }

    @Test("a zone files end in too is a site only as www. or with a path")
    func fileLike() {
        #expect(urls("www.kupujemprodajem.rs") == ["https://www.kupujemprodajem.rs"])
        #expect(urls("kupujemprodajem.rs/oglasi") == ["https://kupujemprodajem.rs/oglasi"])
        #expect(sites("kupujemprodajem.rs").isEmpty)
    }
}
