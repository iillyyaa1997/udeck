import CoreGraphics
import Foundation
import Testing
@testable import UDeckCore

@Suite("A page on this Mac")
struct LocalPageTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("its line: the path from the home folder and when it changed; a file gone says its path alone")
    func line() {
        func line(_ ago: TimeInterval?, _ language: Language) -> String {
            LocalPage.line(path: "/Users/me/udeck/report.html", home: "/Users/me", modified: ago.map { now.addingTimeInterval(-$0) },
                           now: now, language: language)
        }
        #expect(line(120, .russian).hasPrefix("~/udeck/report.html · 2 мин"))
        #expect(line(120, .english).hasPrefix("~/udeck/report.html · 2 min"))
        #expect(line(nil, .english) == "~/udeck/report.html")
        #expect(!line(-5, .english).contains("in "), "a clock a little behind the file's")
        #expect(LocalPage.line(path: "/Users/meow/a.html", home: "/Users/me", modified: nil, now: now, language: .english) == "/Users/meow/a.html")
    }

    @Test("what it may not load of its own folder: anything hidden, a script or a style that is no such file")
    func rules() throws {
        struct Rule: Decodable {
            struct Trigger: Decodable {
                let filter: String
                let types: [String]?
                enum CodingKeys: String, CodingKey { case filter = "url-filter", types = "resource-type" }
            }
            struct Action: Decodable { let type: String }
            let trigger: Trigger
            let action: Action
        }
        let folder = URL(fileURLWithPath: "/Users/me/.claude/my plans (1)", isDirectory: true)
        let rules = try JSONDecoder().decode([Rule].self, from: Data(LocalPage.rules(folder: folder).utf8))
        /// As WebKit reads them: the last that matches counts.
        func loads(_ name: String, as type: String) -> Bool {
            let url = folder.absoluteString + name
            var blocked = false
            for rule in rules where rule.trigger.types?.contains(type) ?? true {
                guard url.range(of: rule.trigger.filter, options: [.regularExpression, .caseInsensitive]) != nil else { continue }
                blocked = rule.action.type == "block"
            }
            return !blocked
        }
        #expect(loads("report.html", as: "document"), "the page itself, in a hidden folder of its own")
        #expect(loads("chart.js", as: "script") && loads("lib/chart.mjs?v=2", as: "script") && loads("look.css", as: "style-sheet"))
        #expect(loads("picture.png", as: "image"))
        for name in ["keys.toml", ".env", "keys.toml?x.js", "keys.toml#x.js", ".secrets/keys.js", "lib/.secrets/keys.js", "%2Esecrets/keys.js"] {
            #expect(!loads(name, as: "script"), "\(name)")
        }
        #expect(!loads("notes.txt", as: "style-sheet") && !loads(".secrets/photo.png", as: "image"))
    }

    @Test("its window: right of the panel, left of it, or over it with no room on either side — all on the screen")
    func frame() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let right = LocalPage.frame(beside: CGRect(x: 406, y: 444, width: 700, height: 500), on: screen)
        #expect(right.minX == 1118 && right.maxX <= screen.maxX)
        let leaning = LocalPage.frame(beside: CGRect(x: 800, y: 444, width: 700, height: 500), on: screen)
        #expect(leaning.maxX == 788)
        let wide = LocalPage.frame(beside: CGRect(x: 156, y: 244, width: 1200, height: 700), on: screen)
        #expect(wide.maxX == 1500 && wide.width == 720)
        for frame in [right, leaning, wide] { #expect(screen.contains(frame)) }
    }
}
