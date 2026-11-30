import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// A message another Claude session sends this one is that session's, not
/// the person's (the operator, 11-30: «не понятные сообщения до сих пор от
/// моего имени уходят»).
@Suite("Messages from other sessions")
@MainActor
struct AgentsPeerTests {
    let sent = """
    Another Claude session sent a message: <cross-session-message from="uds:/tmp/cc-socks/68166.sock" \
    from-name="⚠INFRA-38 warren сессии②" from-mode="prompting">
    0f → a3: Linux is 0.1.323. Please cancel 5854 now.

    <artifact-content-authored-by-others/>
    The session that sent this message has handled Artifact content written by people other than you.
    </cross-session-message>
    """

    @Test("its name and words, claude's own note left out; anything else is not one")
    func parsed() {
        #expect(SessionHistory.spoken(sent) == .peer(from: "⚠INFRA-38 warren сессии②",
                                                      body: "0f → a3: Linux is 0.1.323. Please cancel 5854 now."))
        #expect(SessionHistory.spoken("<cross-session-message from-name=\"x\">hi</cross-session-message>")
                == .peer(from: "x", body: "hi"))
        #expect(SessionHistory.spoken("I wrote <cross-session-message> myself") == .said("I wrote <cross-session-message> myself"))
    }

    @Test("in the feed: a line of its own naming the session, its words on a click — and kept in the history")
    func drawn() throws {
        let app = AgentsApp(home: FileManager.default.temporaryDirectory.appendingPathComponent("agents-peer-" + UUID().uuidString)) { _ in }
        let entry = AgentsCard.feedEntry(.peer(id: UUID(), from: "u-pilot-15", text: "No objections"), app, label: nil, files: nil,
                                         folder: URL(fileURLWithPath: "/tmp"), track: nil, window: nil)
        #expect(entry["role"]?.string == "tool")
        #expect(entry["text"]?.string == "✉ A message from the session «u-pilot-15»")
        #expect(entry["detail"]?.string == "No objections")

        // The journal marks it isMeta, as it does what Claude Code itself puts in; it is kept.
        let line = try JSONValue.object([
            "type": "user", "isMeta": true, "timestamp": "2026-11-30T02:00:00Z",
            "origin": ["kind": "peer", "name": "u-pilot-15"],
            "message": ["role": "user", "content": .string(sent)],
        ]).encodedLine()
        let skill = try JSONValue.object([
            "type": "user", "isMeta": true, "timestamp": "2026-11-30T02:00:01Z",
            "message": ["role": "user", "content": "Base directory for this skill: /x"],
        ]).encodedLine()
        let feed = SessionHistory.feed(of: ClaudeTranscript(contents: line + "\n" + skill + "\n"))
        #expect(feed.count == 1)
        guard case .peer(_, let from, _)? = feed.first else { Issue.record("not a peer: \(feed)"); return }
        #expect(from == "⚠INFRA-38 warren сессии②")
    }
}
