import Foundation
import Testing
@testable import UDeckCore
import UDeckPluginFormatFixtures

@Suite("Feed log")
struct FeedLogTests {
    private let said = "feed grew shorter from 4645 pt: 60 entries, 600 pt tall, scrolled 4197 in 539, following true"

    @Test("a line: the moment to the millisecond in the Mac's zone, which uDeck, what the feed said — on one line")
    func entry() throws {
        let time = Date(timeIntervalSince1970: 1_796_500_000.25)
        let zone = try #require(TimeZone(identifier: "Europe/Belgrade"))
        #expect(FeedLog.entry(said, at: time, version: "0.9.50", timeZone: zone)
                == "2026-12-05T20:46:40.250+01:00 0.9.50 \(said)\n")
        #expect(FeedLog.entry("one\ntwo\r\nthree", at: time, version: "0.9.50", timeZone: zone)
                == "2026-12-05T20:46:40.250+01:00 0.9.50 one two three\n")
    }

    @Test("in feed.log in uDeck's folder, made with its folder, each line after the one before")
    func appends() throws {
        let udeck = TemporaryDirectory()
        let root = udeck.url.appendingPathComponent("not-made-yet", isDirectory: true)
        let log = FeedLog(root: root)
        #expect(log.file.path == root.appendingPathComponent("feed.log").path)
        try log.append("one\n")
        try log.append("two\n")
        #expect(try String(contentsOf: log.file, encoding: .utf8) == "one\ntwo\n")
        #expect(!FileManager.default.fileExists(atPath: log.previous.path))
    }

    @Test("past its size it is turned over: feed.log.1 the one before, replaced the next time")
    func turnsOver() throws {
        let udeck = TemporaryDirectory()
        let log = FeedLog(root: udeck.url)
        #expect(log.previous.lastPathComponent == "feed.log.1")
        try log.append("aaaa\n", maximumBytes: 12)
        try log.append("bbbb\n", maximumBytes: 12)
        // 10 bytes and 5 more: past 12, turned over first.
        try log.append("cccc\n", maximumBytes: 12)
        #expect(try String(contentsOf: log.previous, encoding: .utf8) == "aaaa\nbbbb\n")
        #expect(try String(contentsOf: log.file, encoding: .utf8) == "cccc\n")
        try log.append("dddd\n", maximumBytes: 12)
        try log.append("eeee\n", maximumBytes: 12)
        #expect(try String(contentsOf: log.previous, encoding: .utf8) == "cccc\ndddd\n")
        #expect(try String(contentsOf: log.file, encoding: .utf8) == "eeee\n")
        // A first line longer than the size still goes in: nothing to turn over.
        let other = FeedLog(root: udeck.url.appendingPathComponent("other", isDirectory: true))
        try other.append(String(repeating: "x", count: 40) + "\n", maximumBytes: 12)
        #expect(try String(contentsOf: other.file, encoding: .utf8).count == 41)
    }

    @Test("a link at its place is not written through")
    func notThroughALink() throws {
        let udeck = TemporaryDirectory()
        let elsewhere = udeck.url.appendingPathComponent("elsewhere.txt")
        try "kept\n".write(to: elsewhere, atomically: true, encoding: .utf8)
        let log = FeedLog(root: udeck.url)
        try FileManager.default.createSymbolicLink(at: log.file, withDestinationURL: elsewhere)
        #expect(throws: RunLog.Refusal.self) { try log.append("one\n") }
        #expect(try String(contentsOf: elsewhere, encoding: .utf8) == "kept\n")
    }

    @Test("the writer: nowhere until told the folder, then each line in order, off the caller's thread")
    func writer() async throws {
        let udeck = TemporaryDirectory()
        let writer = FeedLogWriter()
        let time = Date(timeIntervalSince1970: 1_796_500_000)
        writer.write("before it was told", at: time, version: "0.9.50")
        await writer.drain()
        #expect(!FileManager.default.fileExists(atPath: FeedLog(root: udeck.url).file.path))
        writer.keep(in: udeck.url)
        for number in 1...50 { writer.write("line \(number)", at: time, version: "0.9.50") }
        await writer.drain()
        let lines = try String(contentsOf: FeedLog(root: udeck.url).file, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 50)
        #expect(lines.first?.hasSuffix(" 0.9.50 line 1") == true)
        #expect(lines.last?.hasSuffix(" 0.9.50 line 50") == true)
    }
}
