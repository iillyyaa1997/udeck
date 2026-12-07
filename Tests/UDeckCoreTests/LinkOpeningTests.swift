import Foundation
import Testing
@testable import UDeckCore

@Suite("Where a site from a card opens: uDeck's browser always, the person's with leave (Q306)")
struct LinkOpeningTests {
    private func url(_ text: String) -> URL { URL(string: text)! }

    @Test("a site opens in uDeck; ⌘-click or «В моём браузере» asks; a site let always goes to the person's browser")
    func routes() {
        let none: [String] = []
        #expect(LinkRouting.route(url("https://github.com/a/b"), mode: .udeck, sites: none) == .udeck)
        #expect(LinkRouting.route(url("https://github.com/a/b"), mode: .udeck, sites: none, toMine: true) == .ask)
        #expect(LinkRouting.route(url("https://github.com/a/b"), mode: .udeck, sites: ["github.com"]) == .mine)
        #expect(LinkRouting.route(url("https://github.com/a/b"), mode: .udeck, sites: ["github.com"], toMine: true) == .mine,
                "let always: not asked again")
        #expect(LinkRouting.route(url("https://gist.github.com/x"), mode: .udeck, sites: ["github.com"]) == .mine, "a part of it")
        #expect(LinkRouting.route(url("https://notgithub.com/x"), mode: .udeck, sites: ["github.com"]) == .udeck, "not a part of it")
        #expect(LinkRouting.route(url("https://www.github.com/x"), mode: .udeck, sites: ["github.com"]) == .mine, "www. is the site")
    }

    @Test("«Мой браузер — спрашивать» asks for every site; a site that refuses a sign-in in an app asks by itself")
    func asks() {
        #expect(LinkRouting.route(url("https://example.com"), mode: .askForMine, sites: []) == .ask)
        #expect(LinkRouting.route(url("https://accounts.google.com/signin"), mode: .udeck, sites: []) == .ask)
    }

    @Test("what is not a site is the Mac's own: mail, a phone, a site with no name")
    func system() {
        for text in ["mailto:a@b.test", "tel:123", "ftp://x.test/a", "https:///nohost"] {
            #expect(LinkRouting.route(url(text), mode: .udeck, sites: []) == .system, "\(text)")
        }
    }

    @Test("a site let always is kept once, by its name")
    func allowing() {
        #expect(LinkRouting.site(of: url("https://WWW.GitHub.com/a")) == "github.com")
        #expect(LinkRouting.allowing("github.com", in: ["github.com"]) == ["github.com"])
        #expect(LinkRouting.allowing("plane.unicorns.place", in: ["github.com"]) == ["github.com", "plane.unicorns.place"])
    }

    @Test("the choice and the sites are kept in the settings, and an unknown choice reads as none")
    func kept() throws {
        var settings = AppSettings()
        settings.linkOpening = .askForMine
        settings.sitesInMyBrowser = ["github.com"]
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(again.linkOpening == .askForMine && again.sitesInMyBrowser == ["github.com"])
        let later = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"linkOpening": "someday"}"#.utf8))
        #expect(later.linkOpening == nil)
    }
}
