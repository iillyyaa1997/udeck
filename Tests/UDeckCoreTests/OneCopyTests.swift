import Foundation
import Testing
@testable import UDeckCore

@Suite("One uDeck at a time")
struct OneCopyTests {
    @Test("what uDeck was started with: its own, a default for the launch, the Finder's; anything else opens nothing")
    func arguments() {
        #expect(LaunchArguments.read([]) == .run)
        #expect(LaunchArguments.read(["-HeldPanelLeaveDefault", "stays", "-AppleLanguages", "(ru)"]) == .run)
        #expect(LaunchArguments.read(["-psn_0_12345"]) == .run)
        #expect(LaunchArguments.read(["-Debug", "YES", "--version"]) == .version)
        #expect(LaunchArguments.read(["--help"]) == .unknown("--help"))
        #expect(LaunchArguments.read(["status"]) == .unknown("status"))
        #expect(LaunchArguments.read(["-Debug", "YES", "status"]) == .unknown("status"))
    }

    @Test("the lock: one holds it, the next gets it once that one is gone; a folder that cannot be written to holds nobody back")
    func lock() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("udeck-lock-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        var first = CopyLock(in: root)
        #expect(first != nil)
        #expect(CopyLock(in: root) == nil)
        first = nil
        #expect(CopyLock(in: root) != nil)
        #expect(CopyLock(in: URL(fileURLWithPath: "/dev/null/none")) != nil)
    }
}
