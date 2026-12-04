import Foundation
import Testing
@testable import AgentsCore

/// The plugin's own log, kept to a quarter of a megabyte.
@Suite("The plugin's log")
struct AgentsLogTests {
    @Test("cut to its newer half, it starts at a line, whole letters — not in the middle of one (12-04)")
    func cutAtALine() throws {
        let home = testHome("agents-log")
        defer { try? FileManager.default.removeItem(at: home) }
        let log = AgentsLog(home: home)
        let file = home.appendingPathComponent(".udeck/agents/agents.log")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Lines of Cyrillic, two bytes a letter, an odd number of bytes each.
        let line = "статус чата «Выпуск» напомнил x\n"
        try Data(String(repeating: line, count: AgentsLog.most / line.utf8.count + 50).utf8).write(to: file)
        log.say("последняя")
        let data = try Data(contentsOf: file)
        #expect(data.count <= AgentsLog.most / 2 + 200)
        let text = try #require(String(data: data, encoding: .utf8), "the whole log reads as UTF-8")
        #expect(text.hasPrefix(line))
        #expect(text.hasSuffix(" последняя\n"))
    }
}
