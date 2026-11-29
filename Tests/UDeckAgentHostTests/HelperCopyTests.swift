import Foundation
import Testing
@testable import UDeckAgentHost

/// The helper run from a copy of itself (11-29): an update must not replace
/// the running helper's file.
@Suite("The helper's copy")
struct HelperCopyTests {
    @Test("a build gets a folder of its own by its content; the copy is the file, runnable; other builds' go")
    func copies() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("helper-copy-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let bundle = home.appendingPathComponent("uDeck.app/Contents/Helpers")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        let helper = bundle.appendingPathComponent("udeck-agentd")
        try Data("build one".utf8).write(to: helper)

        let first = try HelperCopy.prepare(executable: helper, appIdentifier: "place.unicorns.udeck", home: home)
        #expect(first.path.hasPrefix(home.path + "/Library/Application Support/place.unicorns.udeck/agentd/"))
        #expect(first.lastPathComponent == "udeck-agentd")
        #expect(try Data(contentsOf: first) == Data("build one".utf8))
        #expect(FileManager.default.isExecutableFile(atPath: first.path))
        let written = try FileManager.default.attributesOfItem(atPath: first.path)[.modificationDate] as? Date

        // The same build again: the same copy, not written anew.
        Thread.sleep(forTimeInterval: 0.05)
        #expect(try HelperCopy.prepare(executable: helper, appIdentifier: "place.unicorns.udeck", home: home) == first)
        #expect(try FileManager.default.attributesOfItem(atPath: first.path)[.modificationDate] as? Date == written)

        // An update: the bundle's file replaced — the copy of the build before
        // is untouched until a helper of the new build starts.
        try Data("build two".utf8).write(to: helper)
        #expect(try Data(contentsOf: first) == Data("build one".utf8))
        let second = try HelperCopy.prepare(executable: helper, appIdentifier: "place.unicorns.udeck", home: home)
        #expect(second != first)
        #expect(try Data(contentsOf: second) == Data("build two".utf8))
        #expect(!FileManager.default.fileExists(atPath: first.path), "the build before's folder goes once the new one runs")
        let folders = try FileManager.default.contentsOfDirectory(atPath: HelperCopy.folder(appIdentifier: "place.unicorns.udeck",
                                                                                              home: home).path)
        #expect(folders == [HelperCopy.name(of: Data("build two".utf8))])
    }
}
