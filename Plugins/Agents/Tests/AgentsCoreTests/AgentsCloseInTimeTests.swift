import Foundation
import Testing
import UDeckAgents
@testable import AgentsCore

/// A CLI that will not go when its stdin closes is stopped after the grace,
/// not waited for: Agents held uDeck's update 21 s waiting for one (11-27).
@Suite("Closing within the grace")
struct AgentsCloseInTimeTests {
    @Test("close(grace:) returns within the grace and the 3 s of SIGTERM, the CLI gone")
    func lingering() async throws {
        let folder = testHome("agents-linger")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let process = try AgentProcess(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: [fakeClaude.path],
                                       environment: ["PATH": "/usr/bin:/bin", "FAKE_CLAUDE_LINGER": "60"], directory: folder)
        let connection = ClaudeCodeConnection(channel: process)
        await connection.start()
        let started = ContinuousClock.now
        _ = await connection.close(grace: .milliseconds(500))
        let took = ContinuousClock.now - started
        #expect(took < .seconds(15), "SIGTERM ends the fake at once, not after its 60 s: \(took)")
        #expect(!process.isRunning)
    }

    @Test("exit(within:) gives nil after the limit while the program runs, its exit once it ends")
    func within() async throws {
        let sleeper = try AgentProcess(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"],
                                       environment: [:], directory: FileManager.default.temporaryDirectory)
        let started = ContinuousClock.now
        let none = await sleeper.exit(within: .milliseconds(300))
        #expect(none == nil)
        // Not until the work ends — 30 s, or never: a busy runner took 2.4 s (CI 47026663891).
        #expect(ContinuousClock.now - started < .seconds(15))
        _ = await sleeper.terminate(grace: .seconds(1))
        let quick = try AgentProcess(executable: URL(fileURLWithPath: "/usr/bin/true"), arguments: [],
                                     environment: [:], directory: FileManager.default.temporaryDirectory)
        #expect(await quick.exit(within: .seconds(5)) != nil)
    }

    @Test("Names.within: nil after the limit even when the work never ends")
    func namesWithin() async {
        let started = ContinuousClock.now
        let answer = await AgentsApp.within(.milliseconds(200)) {
            await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in }
            return "never"
        }
        #expect(answer == nil)
        // Not until the work ends — 30 s, or never: a busy runner took 2.4 s (CI 47026663891).
        #expect(ContinuousClock.now - started < .seconds(15))
    }
}

/// What the CLI puts in as a user message itself — a background task's
/// notice — is a quiet note, not the person's bubble (the operator, 11-27).
@Suite("The CLI's own messages")
@MainActor
struct AgentsMachineMessagesTests {
    @Test("a task notice replayed is a note with its summary; the person's words stay a bubble")
    func taskNotice() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await until("idle") { session.state == .idle }
        let notice = """
        <task-notification>
        <task-id>bug3s3zwy</task-id>
        <status>completed</status>
        <summary>Background command "Записать работу uDeck" completed (exit code 0)</summary>
        </task-notification>
        """
        session.receive(.userEcho(text: notice, raw: .null))
        #expect(!session.items.contains { if case .user = $0 { true } else { false } }, "no bubble of the person's")
        #expect(session.items.contains {
            if case .note(_, let text) = $0 { text == "task:Background command \"Записать работу uDeck\" completed (exit code 0)" } else { false }
        })
        session.receive(.userEcho(text: "<system-reminder>x</system-reminder>", raw: .null))
        #expect(!session.items.contains { if case .user = $0 { true } else { false } }, "a reminder is nothing at all")
        session.receive(.userEcho(text: "Посмотри логи", raw: .null))
        #expect(session.items.contains { if case .user(_, "Посмотри логи") = $0 { true } else { false } })
        let app = AgentsApp(home: folder) { _ in }
        #expect(AgentsCard.noteText("task:", app) == "A background task ended")
        await session.close()
    }
    @Test("a turn under way it did not see begin — what the CLI says in it shows it: the session works until its result")
    func turnSeenUnderWay() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await until("idle") { session.state == .idle }
        // A built-in command's answer is no turn.
        session.receive(ClaudeInbound(["type": "assistant", "session_id": "fake-session-0001", "parent_tool_use_id": nil,
                                       "message": ["role": "assistant", "content": [["type": "text", "text": "<local-command-stdout>ok</local-command-stdout>"]]]]))
        // An answer, after Agents attached in the middle of a turn: the session works.
        session.receive(ClaudeInbound(["type": "assistant", "session_id": "fake-session-0001", "parent_tool_use_id": nil,
                                       "message": ["role": "assistant", "content": [["type": "tool_use", "id": "toolu_x", "name": "Bash",
                                                                                     "input": ["command": "ls"]]]]]))
        #expect(session.state == .working && session.inTurn)
        #expect(session.turnStartedAt != nil, "its clock runs")
        session.receive(ClaudeInbound(["type": "result", "subtype": "success", "is_error": false, "num_turns": 3,
                                       "result": "done", "session_id": "fake-session-0001"]))
        #expect(session.state == .idle)
        // A tool's result seen first does the same.
        session.receive(ClaudeInbound(["type": "user", "session_id": "fake-session-0001", "parent_tool_use_id": nil,
                                       "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "toolu_y",
                                                                                "content": "x", "is_error": false]]]]))
        #expect(session.state == .working)
        await session.close()
    }

    /// `/compact` in the operator's chat (11-27): «Отправляет запрос» for the
    /// 104 s it took, «Работает» after it, and the context at 79% until the
    /// next turn ended.
    @Test("/cost and /compact end their turns; compacting is said; the context is asked again; nothing twice")
    func builtInCommands() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await until("idle") { session.state == .idle }
        try await until("the context") { session.context?.percent == 14 }
        let answer = "You are currently using your subscription to power your Claude Code usage"
        let answers = { session.items.filter { if case .assistant(_, answer, _) = $0 { true } else { false } }.count }

        session.send("/cost")
        try await until("/cost answered") { answers() == 1 }
        try await until("idle after /cost") { session.state == .idle }

        session.send("/compact")
        try await until("compacting said") { session.activity == .compacting }
        let app = AgentsApp(home: folder) { _ in }
        let live = AgentsCard.liveRow(Conversation(.claude(session)), app).map { "\($0)" } ?? ""
        #expect(live.contains("Compacting"), "the live line: \(live)")
        try await until("idle after /compact") { session.state == .idle }
        try await until("the context after it") { session.context?.percent == 2 }
        #expect(answers() == 1, "the output /compact says again is not drawn twice")
        #expect(session.items.filter { if case .note(_, let text) = $0 { text.hasPrefix("compacted") } else { false } }.count == 1)
        #expect(session.items.filter { if case .user(_, "/compact") = $0 { true } else { false } }.count == 1)
        await session.close()
    }

    /// 12-01: «Работает 36:12» after «/planning-workflow если есть вопросы
    /// задавай» — the CLI gave the command back in its own form, which never
    /// matched what was sent, and the session worked on through every turn.
    @Test("a skill's command with words is taken from the CLI's form of it: the turn ends idle, the command shown once")
    func skillCommand() async throws {
        let (session, folder) = try await startFake()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await until("idle") { session.state == .idle }
        session.send("/planning-workflow если есть вопросы задавай")
        try await until("the turn ends") {
            for ask in session.asks { session.answer(ask, with: .allow) }
            return session.state == .idle && session.lastAnswer.isEmpty == false
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(session.state == .idle, "nothing left untaken")
        let users = session.items.compactMap { if case .user(_, let text) = $0 { text } else { nil } }
        #expect(users == ["/planning-workflow если есть вопросы задавай"], "shown once, as typed")
        await session.close()
    }
}
