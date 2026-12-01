import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// A chat's own sound (Q256 «1», Q252 «1»): its key's hash's until a model
/// names it, the model's then — chosen in the call that names it, in its
/// first hour, kept with its name; on every «Готово» and «Ждёт ответа».
@Suite("A chat's own sound", .serialized)
@MainActor
struct ChatSoundTests {
    // MARK: - The sound itself

    @Test("the hash's sound is make_sounds.py's, byte for byte, of the key trimmed and lowercased")
    func hashed() {
        // As `hashed` in planning-workflow 74-sounds/make_sounds.py gives them (Python's hashlib).
        #expect(ChatSound.hashed("Карта умного дома")
            == ChatSound(mode: "major_pent", root: "C4", motif: [1, 6, 4, 6], timbre: "kalimba", tempo: 128))
        #expect(ChatSound.hashed("Сертификаты")
            == ChatSound(mode: "major_pent", root: "A4", motif: [1, 4, 6], timbre: "musicbox", tempo: 128))
        #expect(ChatSound.hashed("claude:fake-session-1")
            == ChatSound(mode: "minor_pent", root: "D5", motif: [1, 5, 3, 6], timbre: "pluck", tempo: 128))
        #expect(ChatSound.hashed("  CODEX:Thread-X ")
            == ChatSound(mode: "minor_pent", root: "C5", motif: [1, 4], timbre: "kalimba", tempo: 144))
        #expect(ChatSound.hashed("codex:thread-x") == ChatSound.hashed("  CODEX:Thread-X "))
    }

    @Test("a model's sound is taken only whole: any field uDeck would not play as it is, and it is none")
    func strict() throws {
        let good: JSONValue = ["mode": "lydian", "root": "F4", "motif": [1, 3, 5], "timbre": "kalimba", "tempo": 120]
        #expect(ChatSound.strict(good) == ChatSound(mode: "lydian", root: "F4", motif: [1, 3, 5], timbre: "kalimba", tempo: 120))
        let swung = try #require(ChatSound.strict(["mode": "mixolydian", "root": "Bb4", "motif": [1, 3, 2],
                                                   "rhythm": [1.5, 0.5, 1], "timbre": "marimba", "tempo": 132]))
        #expect(swung.rhythm == [1.5, 0.5, 1])
        func with(_ key: String, _ value: JSONValue?) -> JSONValue {
            guard case .object(var fields) = good else { return good }
            fields[key] = value
            return .object(fields)
        }
        let bad: [(String, JSONValue?)] = [
            ("timbre", "glass"), ("timbre", nil), ("mode", "blues"), ("root", "H4"), ("root", "C7"), ("root", "C1"),
            ("root", 4), ("motif", [1]), ("motif", [1, 2, 3, 4, 5]), ("motif", [1, 20]), ("motif", [1, 1.5]),
            ("motif", "1 3 5"), ("tempo", 300), ("tempo", "fast"), ("rhythm", [1, 1]), ("rhythm", [1, 1, 5]),
        ]
        for (key, value) in bad {
            #expect(ChatSound.strict(with(key, value)) == nil, "\(key): \(String(describing: value))")
        }
        #expect(ChatSound.strict(with("rhythm", .null)) != nil, "no rhythm: one beat each")
    }

    @Test("Haiku's answer: the sound line read; one that will not do is none, and the name is as ever")
    func read() {
        let line = #"Sound: {"mode": "lydian", "root": "F4", "motif": [1, 3, 5], "timbre": "kalimba", "tempo": 120}"#
        let read = AgentsApp.named("Карта умного дома\nGroup: Дом\nLetters: Ка\n" + line)
        #expect(read.name == "Карта умного дома" && read.group == "Дом" && read.letters == "Ка")
        #expect(read.sound == ChatSound(mode: "lydian", root: "F4", motif: [1, 3, 5], timbre: "kalimba", tempo: 120))
        #expect(AgentsApp.named("Карта\nЗвук: `" + line.dropFirst("Sound: ".count) + "`").sound?.timbre == "kalimba")
        let broken = AgentsApp.named("Карта умного дома\nLetters: Ка\nSound: {\"mode\": \"lydian\", \"root\"")
        #expect(broken.sound == nil && broken.name == "Карта умного дома" && broken.letters == "Ка")
        #expect(AgentsApp.named("Карта\n" + line.replacingOccurrences(of: "kalimba", with: "glass")).sound == nil)
        #expect(AgentsApp.named("Карта").sound == nil)
    }

    @Test("the name is the lines before the first label; a sound's JSON is read whole wherever it is put, and none of it reaches the name")
    func readSpread() {
        let want = ChatSound(mode: "lydian", root: "F4", motif: [1, 3, 5], timbre: "kalimba", tempo: 120)
        let json = #"{"mode": "lydian", "root": "F4", "motif": [1, 3, 5], "timbre": "kalimba", "tempo": 120}"#
        let spread = """
            {
              "mode": "lydian",
              "root": "F4",
              "motif": [1, 3, 5],
              "timbre": "kalimba",
              "tempo": 120
            }
            """
        let answers = [
            "one line": "Карта умного дома\nLetters: Ка\nSound: " + json,
            "many lines": "Карта умного дома\nLetters: Ка\nSound: " + spread,
            "fenced": "Карта умного дома\nLetters: Ка\nSound:\n```json\n" + spread + "\n```",
            "below its label": "Карта умного дома\nLetters: Ка\nSound:\n" + json,
            "fenced, then a label": "Карта умного дома\nSound:\n```json\n" + spread + "\n```\nLetters: Ка",
            "in bold": "Карта умного дома\n**Letters:** Ка\n**Sound:** `" + json + "`",
            "in Russian": "Карта умного дома\nБуквы: Ка\nЗвук: " + spread,
        ]
        for (what, answer) in answers {
            let read = AgentsApp.named(answer)
            #expect(read.name == "Карта умного дома", "\(what): \(read.name)")
            #expect(read.letters == "Ка", "\(what)")
            #expect(read.sound == want, "\(what)")
        }
        for garbage in ["Sound: кажется, что-то лёгкое", "Sound: {mode: lydian}", "Sound:\n```json\n{\"mode\": \"lydian\",\n```",
                        "Sound:"] {
            let read = AgentsApp.named("Карта умного дома\nLetters: Ка\n" + garbage)
            #expect(read.name == "Карта умного дома" && read.letters == "Ка" && read.sound == nil, "\(garbage)")
        }
        // Lines after a label are no part of the name, whatever they say.
        let stray = AgentsApp.named("Карта умного дома\nGroup: Дом\nи ещё строка\nLetters: Ка")
        #expect(stray.name == "Карта умного дома" && stray.group == "Дом" && stray.letters == "Ка")
        #expect(AgentsApp.named("Карта умного дома\nLetters:\nКа").letters == "Ка", "the value on the line below")
    }

    @Test("the sound's rules: no sound for an example, a mode and a motif none of the others has, the whole range, the JSON's fields")
    func rules() {
        for instructions in [AgentsApp.namingInstructions, AgentsApp.namingInstructions(groups: ["Warren"])] {
            #expect(instructions.contains("a mode and a motif none of them has if you can, a timbre few of them have"))
            #expect(instructions.contains("Use the whole range"))
            #expect(instructions.contains(#"The sound as JSON on one line, with these fields: {"mode": …, "root": …, "motif": […], "timbre": …, "tempo": …}"#))
            #expect(!instructions.contains("For example: {"), "an example's motif came back in 5 chats of 12")
            #expect(!instructions.contains(#""motif": [1"#))
            #expect(instructions.contains("«Sound: »"))
        }
        #expect(!AgentsApp.suggestInstructions.contains("none of them has"), "«Предложить имя» asks for names only")
    }

    @Test("told apart: another open chat's timbre and motif both — the next timbre none of them has; the same every time")
    func distinct() {
        let sound = ChatSound(mode: "lydian", root: "F4", motif: [1, 3, 5], timbre: "kalimba", tempo: 120)
        var same = sound
        same.root = "C5"
        #expect(sound.distinct(from: [same]).timbre == "felt")
        var felt = same
        felt.timbre = "felt"
        #expect(sound.distinct(from: [same, felt]).timbre == "musicbox")
        var other = same
        other.motif = [1, 2]
        #expect(sound.distinct(from: [other]) == sound, "another motif: told apart already")
        var pluck = sound
        pluck.timbre = "pluck"
        #expect(pluck.distinct(from: [pluck]).timbre == "marimba", "round to the first")
        #expect(sound.distinct(from: [same, felt]) == sound.distinct(from: [felt, same]))
    }

    @Test("as a notice carries it: the fields and the ending")
    func notice() {
        let sound = ChatSound(mode: "mixolydian", root: "Bb4", motif: [1, 3, 2], rhythm: [1.5, 0.5, 1], timbre: "marimba",
                              tempo: 132)
        #expect(sound.notice("done") == ["mode": "mixolydian", "root": "Bb4", "motif": [1, 3, 2], "rhythm": [1.5, 0.5, 1],
                                          "timbre": "marimba", "tempo": 132, "state": "done"])
        #expect(ChatSound.hashed("x").notice("waiting")["state"] == "waiting")
        #expect(ChatSound.hashed("x").notice("waiting")["rhythm"] == nil)
    }

    @Test("names.json keeps a chat's sound with its name; a sound that cannot be read loses only itself")
    func kept() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-sound-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        var names = ChatNames()
        let sound = ChatSound(mode: "dorian", root: "G4", motif: [1, 4, 5], timbre: "pluck", tempo: 132)
        names.sound("claude:a", sound)
        names.name("claude:a", "Сборка", byPerson: false)
        #expect(names.entries["claude:a"]?.sound == sound, "a new name keeps the sound")
        names.save(home: home)
        #expect(ChatNames.load(home: home).entries["claude:a"]?.sound == sound)

        let file = ChatNames.file(home: home)
        let text = try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "\"pluck\"", with: "[]")
        try Data(text.utf8).write(to: file)
        let loaded = ChatNames.load(home: home).entries["claude:a"]
        #expect(loaded?.name == "Сборка" && loaded?.sound == nil)
    }
}

/// The chats' sounds in the app — in the names' suite: a test there switches
/// naming off for the whole process while it runs (`name_chats`), and a naming
/// that falls in that while would never come.
extension AgentsNamesTests {
    final class SoundSaid {
        var lines: [String] = []
        var notices: [JSONValue] { lines.compactMap { JSONValue.line(Substring($0))?["notify"] } }
    }

    func soundApp() async throws -> (AgentsApp, URL, SoundSaid) {
        setenv("UDECK_SETTING_CLAUDE", "\"\(fakeClaude.path)\"", 1)
        setenv("UDECK_SETTING_CODEX", "\"\(fakeCodex.path)\"", 1)
        setenv("FAKE_CLAUDE_DELAY", "0", 1)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-sound-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try Data().write(to: home.appendingPathComponent(".claude/fake-claude-log"))
        FileManager.default.createFile(atPath: home.appendingPathComponent(".fake-unique-session").path, contents: Data())
        let said = SoundSaid()
        let app = AgentsApp(home: home, emit: { said.lines.append($0) }, keepAwake: KeepAwake(holder: Awake()))
        await app.handle(#"{"event":"hello","size":{"columns":8,"rows":8},"language":"ru"}"#)
        return (app, home, said)
    }

    func namingRuns(_ home: URL) throws -> Int {
        try String(contentsOf: home.appendingPathComponent(".claude/fake-claude-log"), encoding: .utf8).split(separator: "\n")
            .compactMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }
            .filter { $0.contains("--no-session-persistence") && $0.contains("--tools") }.count
    }

    static let haikusSound = ChatSound(mode: "lydian", root: "F4", motif: [1, 3, 5], timbre: "kalimba", tempo: 120)

    @Test("until named, a chat sounds as its key's hash says; Haiku's sound then, kept with its name; «Ждёт ответа» waiting, «Готово» done")
    func soundNamed() async throws {
        let (app, home, said) = try await soundApp()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        try await until("idle") { conversation.current.state == .idle }
        try await turn("Посмотри заметки в папке [name-me]", in: conversation, app)
        let key = try #require(conversation.first.nameKey)
        let hash = ChatSound.hashed(key)
        let first = said.notices.filter { $0["id"]?.string == conversation.id.uuidString }
        let waiting = try #require(first.first { $0["title"]?.string?.hasPrefix("Ждёт ответа — ") == true })
        let done = try #require(first.first { $0["title"]?.string?.hasPrefix("Готово — ") == true })
        #expect(waiting["sound"] == hash.notice("waiting"), "not yet named: the hash's")
        #expect(done["sound"] == hash.notice("done"))

        try await until("the name") { conversation.title == "Осмотр папки с заметками" }
        try await until("the sound") { app.names.entries[key]?.sound == Self.haikusSound }
        #expect(ChatNames.load(home: home).entries[key]?.sound == Self.haikusSound, "on disk with its name")
        let before = said.notices.count
        try await turn("и ещё", in: conversation, app)
        let later = said.notices.dropFirst(before).filter { $0["id"]?.string == conversation.id.uuidString }
        #expect(later.contains { $0["sound"] == Self.haikusSound.notice("waiting") })
        #expect(later.contains { $0["sound"] == Self.haikusSound.notice("done") })
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("after its first hour the sound stays; a chat named before sounds came is asked once, by its name, its name kept")
    func soundFrozen() async throws {
        let (app, home, _) = try await soundApp()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        try await until("idle") { conversation.current.state == .idle }
        try await turn("Посмотри заметки в папке [name-me]", in: conversation, app)
        let key = try #require(conversation.first.nameKey)
        try await until("named") { app.names.entries[key]?.sound != nil && app.names.entries[key]?.code != nil }
        try await until("no naming run left") { !app.namingNow.contains(key) }
        let runs = try namingRuns(home)

        // Past its first hour: nothing asked, the sound it has stays.
        app.names.entries[key]?.born = .distantPast
        let kept = ChatSound.hashed("kept")
        app.names.sound(key, kept)
        try await turn("[name-me] ещё", in: conversation, app)
        try await Task.sleep(for: .milliseconds(500))
        #expect(try namingRuns(home) == runs)
        #expect(app.names.entries[key]?.sound == kept)

        // Named before sounds came: one call, by its name — which stays — then none.
        conversation.first.name("Мой чат", from: .person)
        app.names.name(key, "Мой чат", byPerson: true)
        app.names.entries[key]?.sound = nil
        try await turn("[name-me] и ещё", in: conversation, app)
        try await until("its sound") { app.names.entries[key]?.sound == Self.haikusSound }
        try await until("no naming run left") { !app.namingNow.contains(key) }
        #expect(try namingRuns(home) == runs + 1)
        #expect(conversation.title == "Мой чат" && app.names.entries[key]?.name == "Мой чат")
        try await turn("[name-me] и снова", in: conversation, app)
        try await Task.sleep(for: .milliseconds(500))
        #expect(try namingRuns(home) == runs + 1, "once")
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("a sound Haiku gives that will not do: the hash's kept, the name taken as ever")
    func soundBad() async throws {
        let (app, home, _) = try await soundApp()
        defer { try? FileManager.default.removeItem(at: home) }
        await app.newConversation(in: home, provider: .claude)
        let conversation = try #require(app.conversations.first)
        try await until("idle") { conversation.current.state == .idle }
        try await turn("Посмотри заметки в папке [name-me] [sound-bad]", in: conversation, app)
        let key = try #require(conversation.first.nameKey)
        try await until("the name") { conversation.title == "Осмотр папки с заметками" }
        try await until("a sound") { app.names.entries[key]?.sound != nil }
        #expect(app.names.entries[key]?.sound == ChatSound.hashed(key))
        for agent in conversation.agents.values { await agent.close() }
    }

    @Test("two chats Haiku gives one sound: the one named later told apart; the model is shown the others' sounds")
    func soundToldApart() async throws {
        let (app, home, _) = try await soundApp()
        defer { try? FileManager.default.removeItem(at: home) }
        var chats: [Conversation] = []
        for text in ["Посмотри заметки в папке [name-me]", "Посмотри ещё раз заметки [name-me]"] {
            await app.newConversation(in: home, provider: .claude)
            let conversation = try #require(app.conversations.last)
            try await until("idle") { conversation.current.state == .idle }
            try await turn(text, in: conversation, app)
            let key = try #require(conversation.first.nameKey)
            try await until("its sound") { app.names.entries[key]?.sound != nil }
            chats.append(conversation)
        }
        #expect(app.sound(of: chats[0]) == Self.haikusSound)
        var apart = Self.haikusSound
        apart.timbre = "felt"
        #expect(app.sound(of: chats[1]) == apart)

        let note = app.otherSoundsNote(besides: chats[0])
        #expect(note.contains("The other open chats' sounds:"))
        #expect(note.hasSuffix("\n" + (try apart.json.encodedLine())))
        #expect(!note.contains("«"), "the sounds, not the other chats' names")
        for conversation in chats { for agent in conversation.agents.values { await agent.close() } }
    }

    @Test("a chat not yet named is no sound to differ from: neither told apart from nor shown to the model; once named it is")
    func soundOnlyKept() async throws {
        let (app, home, _) = try await soundApp()
        defer { try? FileManager.default.removeItem(at: home) }
        // A Codex chat has its key — the thread's id — before anything is said in it.
        await app.newConversation(in: home, provider: .codex)
        let unnamed = try #require(app.conversations.last)
        try await until("idle") { unnamed.current.state == .idle }
        let unnamedKey = try #require(unnamed.first.nameKey)
        #expect(app.names.entries[unnamedKey]?.sound == nil)
        await app.newConversation(in: home, provider: .claude)
        let named = try #require(app.conversations.last)
        try await until("idle") { named.current.state == .idle }
        try await turn("Посмотри заметки в папке [name-me]", in: named, app)
        let key = try #require(named.first.nameKey)
        try await until("its sound") { app.names.entries[key]?.sound != nil }
        #expect(app.names.entries[key]?.sound == Self.haikusSound, "nothing to be told apart from")
        #expect(app.otherSounds(besides: named).isEmpty, "the unnamed one's hash is for now only")
        #expect(app.otherSoundsNote(besides: named).isEmpty)
        #expect(app.sound(of: unnamed) == ChatSound.hashed(unnamedKey), "it still sounds as its hash says")
        #expect(app.otherSounds(besides: unnamed) == [Self.haikusSound])

        let kept = ChatSound(mode: "dorian", root: "G4", motif: [1, 4, 5], timbre: "pluck", tempo: 132)
        app.names.sound(unnamedKey, kept)
        #expect(app.otherSounds(besides: named) == [kept])
        #expect(app.otherSoundsNote(besides: named).hasSuffix("\n" + (try kept.json.encodedLine())))
        for conversation in app.conversations { for agent in conversation.agents.values { await agent.close() } }
    }

    @Test("a sign-in's notice is no chat's: no sound")
    func soundApart() async throws {
        let (app, home, said) = try await soundApp()
        defer { try? FileManager.default.removeItem(at: home) }
        app.notifyApart(UUID(), title: "Войти снова — pers", body: "Вход кончается", actions: [])
        let notice = try #require(said.notices.last)
        #expect(notice["sound"] == nil)
    }
}
