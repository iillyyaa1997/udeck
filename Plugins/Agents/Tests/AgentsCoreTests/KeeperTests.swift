import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// `claude` under a keeper (11-29, Q236 «1»): it goes on while Agents lets go
/// of it, and the next Agents attaches to it — the turn, the question nobody
/// answered and the models are told again.
@Suite("Keeper", .serialized)
@MainActor
struct KeeperTests {
    /// The `agents` binary `swift test` built beside the tests.
    let agents = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/debug/agents")

    func session(_ folder: URL, resume: String? = nil) -> ChatSession {
        ChatSession(folder: folder, account: ChatAccount(name: "main", configDir: nil), resumeID: resume)
    }

    @Test("claude goes on while Agents lets go, a question is asked again, the next one attaches and ends it")
    func keeps() async throws {
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "build the agents product first")
        let home = URL(fileURLWithPath: "/tmp/kp-" + UUID().uuidString.prefix(8), isDirectory: true)
        let folder = home.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { endKept(in: home) }

        let channel = try await Keeper.start(keeper: agents, claude: URL(fileURLWithPath: "/usr/bin/python3"),
                                             arguments: [fakeClaude.path, "--replay-user-messages"],
                                             environment: ["PATH": "/usr/bin:/bin", "FAKE_CLAUDE_DELAY": "0"],
                                             directory: folder, home: home)
        let first = session(folder)
        first.kept = channel
        await first.start(channel: channel)
        try await until("idle") { first.state == .idle }
        #expect(!first.models.isEmpty, "initialize answered through the keeper")
        let claudePid = channel.processIdentifier
        first.send("[rich] hello")
        // The [rich] turn is long: on a loaded machine (load average ~200) over 10 s.
        try await until("answered") { first.state == .idle && first.sessionID != nil }
        let id = try #require(first.sessionID)
        let record = try #require(Keeper.live(sessionID: id, home: home), "the keeper knows its session")
        #expect(record.claudePid == claudePid)

        // A question asked, then Agents lets go before anyone answers.
        first.send("hello")
        try await until("the question") { !first.asks.isEmpty }
        first.detach()
        try await Task.sleep(for: .milliseconds(500))
        #expect(Keeper.alive(record.pid) && Keeper.alive(claudePid), "claude goes on without Agents")

        // The next Agents: attached, told the turn and the question again.
        let again = try await KeptChannel.connect(path: Keeper.socket(Keeper.folder(home: home), record.id),
                                                  claudePid: record.claudePid)
        let second = session(folder, resume: id)
        second.kept = again
        await second.start(channel: again, reattached: true)
        try await until("told again") { !second.asks.isEmpty && second.state == .working }
        // The context asked again at once, mid-turn: the card has it before the turn ends (12-06).
        try await until("the context asked again") { second.context != nil }
        #expect(!second.models.isEmpty, "the models as initialize answered them")
        #expect(second.sessionID == id)
        let ask = try #require(second.asks.first)
        second.answer(ask, with: .allow)
        try await until("the turn ends") { second.state == .idle }
        #expect(again.processIdentifier == claudePid, "the same claude")

        // Closed by the person: claude ends, and the keeper with it.
        await second.close(grace: .seconds(3))
        try await until("the keeper gone") { !Keeper.alive(record.pid) }
        #expect(Keeper.live(sessionID: id, home: home) == nil)
        #expect(!FileManager.default.fileExists(atPath: Keeper.socket(Keeper.folder(home: home), record.id)))
    }

    @Test("a turn claude began on its own — a background task's notice — is told to the next Agents as under way")
    func ownTurn() async throws {
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "build the agents product first")
        let home = URL(fileURLWithPath: "/tmp/kp-" + UUID().uuidString.prefix(8), isDirectory: true)
        let folder = home.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { endKept(in: home) }

        let channel = try await Keeper.start(keeper: agents, claude: URL(fileURLWithPath: "/usr/bin/python3"),
                                             arguments: [fakeClaude.path, "--replay-user-messages"],
                                             environment: ["PATH": "/usr/bin:/bin", "FAKE_CLAUDE_DELAY": "0"],
                                             directory: folder, home: home)
        let first = session(folder)
        first.kept = channel
        await first.start(channel: channel)
        try await until("idle") { first.state == .idle }
        first.send("[rich] [notice-later] hello")
        // The [rich] turn comes first: on a loaded runner over 10 s (CI 46664342283).
        try await until("its own turn begun") {
            first.state == .working && first.items.contains { if case .note(_, let text) = $0 { text.hasPrefix("task:") } else { false } }
        }
        let id = try #require(first.sessionID)
        let record = try #require(Keeper.live(sessionID: id, home: home))
        first.detach()
        try await Task.sleep(for: .milliseconds(300))

        let again = try await KeptChannel.connect(path: Keeper.socket(Keeper.folder(home: home), record.id),
                                                  claudePid: record.claudePid)
        let second = session(folder, resume: id)
        second.kept = again
        await second.start(channel: again, reattached: true)
        try await until("told the turn is under way") { second.state == .working }
        second.interrupt()
        try await until("the turn ends") { second.state == .idle }
        await second.close(grace: .seconds(3))
        try await until("the keeper gone") { !Keeper.alive(record.pid) }
    }

    @Test("a keeper whose claude ended tells the next client so, and goes")
    func endedWhileAway() async throws {
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "build the agents product first")
        let home = URL(fileURLWithPath: "/tmp/kp-" + UUID().uuidString.prefix(8), isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { endKept(in: home) }
        let channel = try await Keeper.start(keeper: agents, claude: URL(fileURLWithPath: "/bin/sh"),
                                             arguments: ["-c", "read line; echo '{\"type\":\"result\"}'; exit 3"],
                                             environment: ["PATH": "/usr/bin:/bin"], directory: home, home: home)
        let records = Keeper.records(home: home)
        #expect(records.count == 1)
        channel.detach()
        try await Task.sleep(for: .milliseconds(200))
        let again = try await KeptChannel.connect(path: Keeper.socket(Keeper.folder(home: home), records[0].id),
                                                  claudePid: records[0].claudePid)
        try again.write(line: "{}")
        let exit = await again.exit()
        #expect(exit.status == 3)
        try await until("the keeper gone") { !Keeper.alive(records[0].pid) }
    }

    final class Awake: SleepHolding {
        func hold(named name: String) -> Bool { true }
        func release() {}
        func others() -> [String] { [] }
        var hasALid: Bool { false }
    }

    @Test("Agents stopping lets its claude go on; the next Agents continuing the session attaches to the same claude")
    func throughAgentsRestart() async throws {
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "build the agents product first")
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = URL(fileURLWithPath: "/tmp/kp-" + UUID().uuidString.prefix(8), isDirectory: true)
        let folder = home.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent(".fake-unique-session").path, contents: Data())
        defer { endKept(in: home) }

        let before = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        before.keeperExecutable = agents
        await before.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await before.newConversation(in: folder, provider: .claude)
        let first = try #require(before.conversations.first?.claude)
        try await until("idle") { first.state == .idle }
        #expect(first.kept != nil, "started under a keeper")
        await before.handle(#"{"event":"submit","row":"message","text":"[rich] hello"}"#)
        try await until("answered") { first.state == .idle && first.sessionID != nil }
        let id = try #require(first.sessionID)
        let claudePid = try #require(first.kept?.processIdentifier)
        await before.closeAll()
        try await Task.sleep(for: .milliseconds(300))
        #expect(Keeper.alive(claudePid), "claude goes on after Agents stopped")

        let after = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        after.keeperExecutable = agents
        let continued = ChatSession(folder: folder, account: ChatAccount(name: "main", configDir: nil), resumeID: id)
        await after.startClaude(continued, resume: id)
        #expect(continued.kept?.processIdentifier == claudePid, "attached to the same claude")
        try await until("idle again") { continued.state == .idle }
        continued.send("[rich] again")
        try await until("answered again") { continued.state == .idle && continued.items.contains { if case .assistant = $0 { true } else { false } } }
        await continued.close(grace: .seconds(3))
        try await until("claude gone") { !Keeper.alive(claudePid) }
    }

    @Test("a chat kept through Agents' restart is not started again when the sign-ins come: it runs from the folder that holds already",
          arguments: [true, false])
    func keptWhereItRuns(keeperSaysWhere: Bool) async throws {
        try #require(FileManager.default.isExecutableFile(atPath: agents.path), "build the agents product first")
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let manager = FileManager.default
        let home = URL(fileURLWithPath: "/tmp/kp-" + UUID().uuidString.prefix(8), isDirectory: true)
        defer { endKept(in: home) }
        let folder = home.appendingPathComponent("work")
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        manager.createFile(atPath: folder.appendingPathComponent(".fake-unique-session").path, contents: Data())
        // One account in two folders: its own, whose sign-in ends, and one signed in longer.
        let main = home.appendingPathComponent(".claude")
        try manager.createDirectory(at: main.appendingPathComponent("projects/work"), withIntermediateDirectories: true)
        let signedIn = #"{"oauthAccount": {"accountUuid": "acc-B", "organizationUuid": "org-B"}}"#
        let soon = ISO8601DateFormatter().string(from: Date().addingTimeInterval(30 * 60))
        let later = ISO8601DateFormatter().string(from: Date().addingTimeInterval(30 * 86400))
        for (name, ends, merged) in [("two", soon, false), ("twin", later, true)] {
            let config = home.appendingPathComponent(".claude-" + name)
            try manager.createDirectory(at: config, withIntermediateDirectories: true)
            try Data(signedIn.utf8).write(to: config.appendingPathComponent(".claude.json"))
            try manager.createSymbolicLink(at: config.appendingPathComponent("projects"),
                                           withDestinationURL: main.appendingPathComponent("projects"))
            try Data(#"{"loginExpiresAt": "\#(ends)", "email": "b@x"}"#.utf8).write(to: config.appendingPathComponent("fake-auth.json"))
            if merged { try manager.createDirectory(at: config.appendingPathComponent("projects.before-merge-x"), withIntermediateDirectories: true) }
        }

        // Moved to the folder that holds, as on the operator's Mac since 12-01.
        let before = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        before.keeperExecutable = agents
        await before.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"en"}"#)
        await before.handle(#"{"event":"choose","row":"message","menu":"account","option":"two"}"#)
        await before.newConversation(in: folder, provider: .claude)
        let first = try #require(before.conversations.first?.claude)
        try await until("idle") { first.state == .idle }
        first.send("[rich] hello")
        try await until("answered") { first.state == .idle && first.sessionID != nil }
        await before.refreshSignIns()
        try await until("from the other folder") {
            first.account.configDir?.lastPathComponent == ".claude-twin" && first.state == .idle
        }
        let id = try #require(first.sessionID)
        let claudePid = try #require(first.kept?.processIdentifier)
        let record = try #require(Keeper.live(sessionID: id, home: home))
        #expect(record.config?.hasSuffix(".claude-twin") == true, "the keeper says where its claude runs from")
        await before.closeAll()
        if !keeperSaysWhere {
            // As the keepers on the operator's Mac on 12-03: they wrote no folder.
            let file = Keeper.recordFile(Keeper.folder(home: home), record.id)
            var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            json["config"] = nil
            try JSONSerialization.data(withJSONObject: json).write(to: file)
        }
        let line = #"{"type":"user","entrypoint":"sdk-cli","cwd":"\#(folder.path)","sessionId":"\#(id)","message":{"role":"user","content":"hello"}}"#
        try Data((line + "\n").utf8).write(to: main.appendingPathComponent("projects/work/\(id).jsonl"))

        // The next Agents has read no sign-in yet when it attaches; then they come.
        let after = AgentsApp(home: home, emit: { _ in }, keepAwake: KeepAwake(holder: Awake()))
        after.keeperExecutable = agents
        after.restore(#"{"account":"two","claude":"\#(id)","folder":"\#(folder.path)"}"#)
        let second = try #require(after.conversations.first?.claude)
        try await until("attached") { second.kept?.processIdentifier == claudePid && second.state == .idle }
        await after.refreshSignIns()
        try await Task.sleep(for: .seconds(2))
        #expect(Keeper.alive(claudePid), "its claude goes on, its background tasks with it")
        #expect(second.kept?.processIdentifier == claudePid)
        #expect(!keeperSaysWhere || second.account.configDir?.lastPathComponent == ".claude-twin", "said as it is")
        await second.close(grace: .seconds(3))
    }
}
