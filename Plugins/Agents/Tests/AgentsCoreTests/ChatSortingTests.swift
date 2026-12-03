import Foundation
import Testing
@testable import AgentsCore

@Suite("The open chats sorted into groups at once (Q281)")
struct ChatSortingTests {
    func transcript(_ lines: [String]) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    func said(_ text: String, summary: Bool = false) -> String {
        let data = try? JSONSerialization.data(withJSONObject: ["content": text, "role": "user"], options: .withoutEscapingSlashes)
        return #"{"type":"user","isSidechain":false,"message":"# + String(decoding: data ?? Data(), as: UTF8.self)
            + (summary ? #","isCompactSummary":true"# : "") + #","uuid":"1"}"#
    }

    @Test("a chat's gist: how it began, its last summary's purpose, what was asked last — not a «1», a tool's answer or uDeck's own note")
    func gist() throws {
        let file = try transcript([
            said("1"),
            said("Разберись, почему не открывается панель под вырезом"),
            #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"a long answer of a tool, not words"}]}}"#,
            said("This session is being continued from a previous conversation that ran out of context.\n\n1. Primary Request and Intent:\n   **Fix** the panel under the notch.\n\n2. Files", summary: true),
            said("Теперь сделай вкладкам свой размер окна"),
            said("Эту сессию перезапустили — uDeck или Агенты обновились, — и её фоновые задачи остановились:\n— a"),
            #"{"type":"assistant","isSidechain":false,"message":{"role":"assistant","id":"m1","model":"x","content":[{"type":"text","text":"**Готово**: у каждой вкладки теперь свой размер окна, проверил"}]}}"#,
            #"{"type":"assistant","isSidechain":false,"message":{"role":"assistant","id":"m2","model":"x","content":[{"type":"text","text":"No response requested."}]}}"#,
            said("да"),
        ])
        defer { try? FileManager.default.removeItem(at: file) }
        let gist = ChatGist.read(file, name: "Панель", folder: "/Users/me/work", home: "/Users/me", finder: PlaceFinder())
        #expect(gist.began == "Разберись, почему не открывается панель под вырезом")
        #expect(gist.about == "Fix the panel under the notch.")
        #expect(gist.last == "Теперь сделай вкладкам свой размер окна")
        #expect(gist.answered == "Готово: у каждой вкладки теперь свой размер окна, проверил")
        #expect(gist.watches.isEmpty && gist.typed == 4)
        #expect(gist.places == [])
        #expect(ChatGist.read(nil, name: "Панель", folder: "/", home: "/", finder: PlaceFinder()) == ChatGist(name: "Панель"))
        let list = ChatGist.list([gist, ChatGist(name: "Игра")])
        #expect(list.hasPrefix("1. Панель\n   repositories: unknown\n   began: Разберись") && list.contains("\n2. Игра\n"))
    }

    @Test("a chat that mostly answers what it watches says so; what many of them watch — a limit — and a build waited for now and then do not count")
    func byItself() throws {
        let note = { (what: String) in
            self.said("<task-notification>\n<task-id>b1</task-id>\n<summary>Monitor event: \"\(what)\"</summary>\n</task-notification>")
        }
        let file = try transcript((0..<30).map { _ in note("shop bot inbox") } + [note("limit watcher"), said("Отвечай покупателям в боте магазина")])
        defer { try? FileManager.default.removeItem(at: file) }
        let bot = ChatGist.read(file, name: "Бот", folder: "/Users/me/work", home: "/Users/me", finder: PlaceFinder())
        #expect(bot.watches == ["shop bot inbox": 30, "limit watcher": 1] && bot.typed == 1)
        var other = ChatGist(name: "Сайт"), third = ChatGist(name: "Игра")
        other.watches = ["limit watcher": 40, "build": 6]
        third.watches = ["limit watcher": 25]
        let list = ChatGist.list([bot, other, third])
        #expect(list.contains("works by itself: 30 of 31 turns were begun by what it watches, mostly «shop bot inbox»"))
        #expect(list.components(separatedBy: "works by itself").count == 2, "only the bot's chat")
    }

    @Test("the projects it speaks of: by the repository's origin, a worktree and a copy in /tmp with them; its own folder and a word in passing are none")
    func places() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("sorting-" + UUID().uuidString)
        let home = root.appendingPathComponent("home"), work = home.appendingPathComponent("work")
        let store = home.appendingPathComponent("src/warren/.git")
        let tree = home.appendingPathComponent("src/warren/.worktrees/linux")
        for folder in [store, tree, work.appendingPathComponent("notes")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: root) }
        try "[core]\n\tbare = false\n[remote \"origin\"]\n\turl = git@example.com:apps/warren-vpn.git\n".write(
            to: store.appendingPathComponent("config"), atomically: true, encoding: .utf8)
        try "gitdir: \(store.path)/worktrees/linux\n".write(to: tree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        let finder = PlaceFinder()
        #expect(finder.project(home.appendingPathComponent("src/warren").path) == "warren-vpn")
        #expect(finder.project(tree.path) == "warren-vpn", "a worktree is its repository")
        #expect(finder.project(work.path) == nil)

        var lines = (0..<30).map { said("cd \(tree.path)/cp && ls \(work.path) # \($0)") }
        lines += (0..<3).map { said("cat \(home.path)/other/readme.md # \($0)") }
        let file = try transcript(lines)
        defer { try? FileManager.default.removeItem(at: file) }
        let gist = ChatGist.read(file, name: "Linux", folder: work.path, home: home.path, finder: finder)
        #expect(gist.places == ["warren-vpn"])
    }

    @Test("what Haiku is asked names nothing of one person, and how many groups there may be goes by the chats")
    func asked() {
        #expect(ChatGist.instructions(count: 20).contains("There must be 4 to 12 groups"))
        #expect(ChatGist.instructions(count: 3).contains("There must be 2 to 3 groups"))
        #expect(ChatGist.instructions(count: 20).contains("It is never put under work or projects"))
    }

    @Test("an answer is taken whole or not at all; of several, the one the others agree with")
    func answers() {
        #expect(ChatGist.groups(in: "1: Warren\n2: «Игры»\n3. uDeck.\nsomething", count: 3) == ["Warren", "Игры", "uDeck"])
        #expect(ChatGist.groups(in: "1: Warren\n3: uDeck", count: 3) == nil)
        #expect(ChatGist.groups(in: "I cannot do that: sorry", count: 1) == nil)
        let one = ["Warren", "Warren", "Игры", "Игры"], same = ["Варрен", "Варрен", "Games", "Games"], other = ["A", "B", "A", "B"]
        #expect(ChatGist.agreed([other, one, same]) == one || ChatGist.agreed([other, one, same]) == same)
        #expect(ChatGist.agreed([]) == nil)
        #expect(ChatGist.agreed([other]) == other)
    }

    @Test("sorted at once: the placements of before go, a coloured, a renamed and a dissolved group stay; then only new chats are placed")
    func sorted() {
        var groups = SessionGroups()
        groups.place("claude:a", in: "assistant", name: "Assistant")
        groups.placeByHaiku("claude:b", in: "Session-log")
        groups.groups["warren"] = .init(name: "Варрен")
        groups.groups["home"] = .init(name: "home", color: "green")
        groups.groups["old"] = .init(name: "old", dissolved: true)
        groups.sort([("claude:a", "uDeck"), ("claude:b", "Warren"), ("claude:c", "Old")])
        #expect(groups.placed["claude:a"] == .init(group: "udeck", by: .haiku, rules: SessionGroups.haikuRules))
        #expect(groups.placed["claude:b"]?.group == "warren" && groups.groups["warren"]?.name == "Варрен")
        #expect(groups.placed["claude:c"] == nil, "a dissolved group gathers no one")
        #expect(groups.groups["assistant"] == nil && groups.groups["session-log"] == nil && groups.groups["home"]?.color == "green")
        #expect(groups.sortedBy == SessionGroups.haikuRules)
    }
}
