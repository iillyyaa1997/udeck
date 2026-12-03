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

    @Test("what it reads: its own folder, above it as far as its links go, never the home folder")
    func readable() {
        func readable(_ html: String) -> String { LocalPage.readable(from: "/Users/me/a/b/c.html", html: html, home: "/Users/me") }
        #expect(readable("<img src=\"x.png\">") == "/Users/me/a/b")
        #expect(readable("<link href=\"../x.css\">") == "/Users/me/a")
        #expect(readable("<link href='../../../x.css'>") == "/Users/me/a")
        #expect(LocalPage.readable(from: "/tmp/p/c.html", html: "<img src=\"../x.png\">", home: "/Users/me") == "/tmp/p")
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
