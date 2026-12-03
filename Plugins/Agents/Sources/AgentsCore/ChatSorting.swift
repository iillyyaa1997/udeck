import Foundation
import UDeckAgents

/// What a chat is for, in a few lines: what the open chats are sorted into
/// groups by, all in one request (Q276 «1», Q281). Asked about them one at a
/// time, Haiku gave 19 chats 16 groups (12-03): a group is seen only among
/// the others.
struct ChatGist: Equatable, Sendable {
    var name: String
    /// The projects it works in, the most worked on first.
    var places: [String] = []
    var began = ""
    var about = ""
    var last = ""
    var answered = ""
    /// What the chat itself watches, and how many of its turns each began — a
    /// bot's inbox, a build — and how many the person did.
    var watches: [String: Int] = [:]
    var typed = 0

    /// `name`'s gist by its transcript: the projects whose files it has
    /// spoken of lately, how it began, what its last summary says it is for,
    /// and what the person asked last.
    static func read(_ file: URL?, name: String, folder: String, home: String, finder: PlaceFinder) -> ChatGist {
        var gist = ChatGist(name: name)
        guard let file, let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return gist }
        let lately = data.suffix(lately)
        let lines = lately.split(separator: 0x0A)
        gist.places = places(in: lately, folder: folder, home: home, finder: finder)
        gist.began = said(in: data.prefix(atFirst).split(separator: 0x0A)) { $0.count >= 20 }.map { String($0.prefix(200)) } ?? ""
        gist.about = summary(in: data.suffix(longAgo)).map { String(purpose(of: $0).prefix(240)) } ?? ""
        gist.last = said(in: lines.reversed()) { $0.count >= 25 }.map { String($0.prefix(140)) } ?? ""
        gist.answered = answer(in: lines).map { String($0.prefix(200)) } ?? ""
        gist.countTurns(in: data.suffix(turns))
        return gist
    }

    /// The last thing it answered that says something, on one line.
    private static func answer(in lines: [Data]) -> String? {
        for line in lines.reversed() where line.range(of: answerMark) != nil {
            for case .assistant(let message, _) in ClaudeTranscript(contents: String(decoding: line, as: UTF8.self)).entries {
                let words = message.blocks.compactMap { block -> String? in
                    if case .text(let text) = block { return text }
                    return nil
                }.joined(separator: " ").replacingOccurrences(of: "*", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if words.count >= 40, !words.hasPrefix("API Error") { return words }
            }
        }
        return nil
    }

    /// Whose word began its turns: a task's own note, or the person's. Found
    /// by the marks alone: forty megabytes of lines are not read for a count.
    private mutating func countTurns(in data: Data) {
        var from = data.startIndex
        while let at = data.range(of: Self.userMark, in: from..<data.endIndex) {
            from = at.upperBound
            let words = data[from...].prefix(400).prefix { $0 != 0x0A }
            if let note = words.range(of: Self.noteMark) {
                let said = String(decoding: data[note.upperBound...].prefix(1500), as: UTF8.self)
                guard let what = said.firstMatch(of: /<summary>(?:Monitor event:|Background command) \\"(.+?)\\"/) else { continue }
                watches[String(what.1.prefix(80)), default: 0] += 1
            } else if !Self.notThePerson.contains(where: { words.range(of: $0) != nil }) {
                typed += 1
            }
        }
    }

    private static let atFirst = 2_000_000, lately = 6_000_000, turns = 40_000_000, longAgo = 80_000_000

    /// The first message the person typed that will do, on one line.
    private static func said(in lines: some Sequence<Data>, _ willDo: (String) -> Bool) -> String? {
        for line in lines {
            guard line.range(of: userMark) != nil, line.range(of: toolMark) == nil, line.range(of: summaryMark) == nil else { continue }
            for case .userText(let text, _) in ClaudeTranscript(contents: String(decoding: line, as: UTF8.self)).entries {
                guard case .said(let said) = SessionHistory.spoken(text),
                      !AgentsApp.revivalLeads.contains(where: said.hasPrefix), !said.hasPrefix("[Request interrupted")
                else { continue }
                let words = said.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if willDo(words) { return words }
            }
        }
        return nil
    }

    private static let userMark = Data(#""type":"user""#.utf8)
    private static let toolMark = Data(#""tool_use_id""#.utf8)
    private static let summaryMark = Data(#""isCompactSummary":true"#.utf8)
    /// After the mark of a line that is put in as the person's and is not.
    private static let notThePerson = ([#""tool_use_id""#, #""isMeta":true"#, "Another Claude session sent", "<cross-session-message",
                                        "This session is being continued", "<system-reminder>", "<local-command"]
        + AgentsApp.revivalLeads).map { Data($0.utf8) }
    private static let noteMark = Data("<task-notification>".utf8)
    private static let answerMark = Data(#""type":"assistant""#.utf8)

    /// The last summary a compaction wrote.
    private static func summary(in data: Data) -> String? {
        guard let at = data.range(of: summaryMark, options: .backwards) else { return nil }
        let start = data[..<at.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
        let end = data[at.upperBound...].firstIndex(of: 0x0A) ?? data.endIndex
        guard let line = JSONValue.line(Substring(decoding: data[start..<end], as: UTF8.self)) else { return nil }
        return SessionHistory.userText(line)
    }

    /// The two projects whose files are spoken of most, each more than in passing.
    private static func places(in data: Data, folder: String, home: String, finder: PlaceFinder) -> [String] {
        var folders: [String: Int] = [:]
        for root in [home + "/", "/tmp/", "/private/tmp/"] {
            let mark = Data(root.utf8)
            var from = data.startIndex
            while let at = data.range(of: mark, in: from..<data.endIndex) {
                let end = data[at.upperBound...].prefix(300).firstIndex { " \t\"'`\\;|&<>()=,:*\n".utf8.contains($0) } ?? at.upperBound
                from = max(end, at.upperBound)
                let path = String(decoding: data[at.lowerBound..<end], as: UTF8.self) as NSString
                folders[path.pathExtension.isEmpty ? path as String : path.deletingLastPathComponent, default: 0] += 1
            }
        }
        var counted: [String: Int] = [:]
        // The folder it runs in, and those over it, say nothing.
        for (path, times) in folders where !(folder + "/").hasPrefix((path as NSString).standardizingPath + "/") {
            guard let place = WorkPlace.of(path, folder: folder, home: home, isDirectory: finder.isDirectory,
                                           gitRoot: finder.gitRoot, project: finder.project) else { continue }
            counted[place.name, default: 0] += times
        }
        // What is spoken of in passing is spoken of less than a tenth as often.
        let most = counted.values.max() ?? 0
        return counted.filter { $0.value >= 25 && $0.value * 10 >= most }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(2).map(\.key)
    }

    /// The first paragraph of a summary's «Primary Request and Intent», or of the summary.
    static func purpose(of summary: String) -> String {
        var text = Substring(summary)
        if let title = summary.range(of: "Primary Request and Intent") {
            text = summary[title.upperBound...].drop { $0 == ":" || $0 == "*" || $0.isWhitespace }
        }
        let end = text.range(of: "\n\n")?.lowerBound ?? text.endIndex
        return text[..<end].replacingOccurrences(of: "**", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The chats as they are told of: numbered, from 1.
    static func list(_ gists: [ChatGist]) -> String {
        // What many of them watch — a limit, a plugin's own — says nothing of any.
        let shared = Dictionary(gists.flatMap(\.watches.keys).map { ($0, 1) }, uniquingKeysWith: +).filter { $0.value >= 3 }
        return gists.enumerated().map { index, gist in
            let own = gist.watches.filter { shared[$0.key] == nil }
            let begun = own.values.reduce(0, +)
            let most = own.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? ""
            let itself = begun >= 20 && begun >= 3 * gist.typed
                ? "\n   works by itself: \(begun) of \(begun + gist.typed) turns were begun by what it watches, mostly «\(most)»" : ""
            return """
                \(index + 1). \(gist.name)
                   repositories: \(gist.places.isEmpty ? "unknown" : gist.places.joined(separator: ", "))\(itself)
                   began: \(gist.began)
                   about: \(gist.about)
                   last: \(gist.last)
                   answered: \(gist.answered)
                """
        }.joined(separator: "\n")
    }

    /// The group of each of `count` chats in the answer, in their order; nil when any is missing.
    static func groups(in answer: String, count: Int) -> [String]? {
        var found: [Int: String] = [:]
        for line in answer.split(whereSeparator: \.isNewline) {
            let parts = line.split(maxSplits: 1) { $0 == ":" || $0 == "." }
            guard parts.count == 2, let number = Int(parts[0].trimmingCharacters(in: .whitespaces)) else { continue }
            let group = parts[1].trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "«»\"*.")))
            if !group.isEmpty, group.count <= 40 { found[number] = group }
        }
        let groups = (1...max(count, 1)).compactMap { found[$0] }
        return groups.count == count ? groups : nil
    }

    /// The answer the others agree with most: of every two chats, whether they
    /// are in one group. One answer in five put a chat or two elsewhere (12-03).
    static func agreed(_ answers: [[String]]) -> [String]? {
        func together(_ groups: [String], _ one: Int, _ other: Int) -> Bool {
            SessionGroups.key(groups[one]) == SessionGroups.key(groups[other])
        }
        func agreement(_ a: [String], _ b: [String]) -> Int {
            a.indices.reduce(0) { sum, one in sum + (one..<a.count).filter { together(a, one, $0) == together(b, one, $0) }.count }
        }
        return answers.max { a, b in
            answers.reduce(0) { $0 + agreement(a, $1) } < answers.reduce(0) { $0 + agreement(b, $1) }
        }
    }

    /// What Haiku is asked of `count` chats. Nothing in it is of one person:
    /// tried on the chats of eight — a student, a designer, a developer, a
    /// bakery, a researcher… —, of the pairs that belong together it put 96 of
    /// 100 together, and of those that do not 97 of 100 apart (12-03).
    static func instructions(count: Int) -> String {
        """
        You sort a person's open chats with AI agents into groups, as that person would. You know nothing of them but these chats: let the groups come from what is in them.
        Read all the chats first. Then make the groups in this order:
        1. The same thing. Chats about one thing — a product, a client, a course, a piece of research, a trip, a house — are one group, whatever part of it each is about, named as the thing is.
        2. Helpers. Chats left that work by themselves to answer people elsewhere — behind a bot, a mailbox or a channel — are one group of helpers, whatever each is for. Waiting for one's own builds or tests is not that.
        3. A thing of its own. A chat left about something with a name that the person makes or runs for the long run or with others — an app, a site, a company, a book — is a group of its own, named as the thing is, even when no other chat is about it. It is never put under work or projects.
        4. The rest are matters of life. Put each with the others of its kind — studies, looking for a job, papers and claims, the home, health, games and whatever is made for them, servers — so that a group of one chat is rare.
        There must be \(max(2, (count + 2) / 5)) to \(max(3, (count * 6 + 9) / 10)) groups in all: when there are more, join the ones nearest to each other, never the things of their own.
        A group's name is one or two words in the language most of the chats are named in, never a tool's, a skill's, a folder's or a single chat's.
        Each chat is its number and its name, how it began and what its summary says — what it is for. The rest are hints, for a chat may turn to something else for a while: the repositories it touched, whether it works by itself, what the person asked last and what was answered. Any of them may be missing. Reply with one line per chat and nothing else: its number, a colon, the group.
        """
    }
}

extension AgentsApp {
    /// Every open chat in a group, once by the rules of now: all of them in
    /// one request, whoever placed them before; after that a new chat is put
    /// in a group as it is named, and what the person moves stays moved. False
    /// when Haiku gave no whole answer: nothing is changed, and it may be asked again.
    @discardableResult
    public func sortIntoGroups() async -> Bool {
        guard groupsHaikuEnabled else { return true }
        guard sessionGroups.sortedBy != SessionGroups.haikuRules else {
            await placeTheUnplaced()
            return true
        }
        let chats = conversations.compactMap { conversation -> (key: String, file: URL?, name: String, folder: String)? in
            guard let session = conversation.claude, let key = conversation.first.nameKey else { return nil }
            let file = session.sessionID.flatMap { SessionHistory.transcript(ofSession: $0, config: session.account.folder(home: home)) }
            return (key, file, conversation.title, conversation.folder.path)
        }
        guard !chats.isEmpty else { return true }
        let homePath = home.path
        let list = await Task.detached(priority: .utility) {
            let finder = PlaceFinder()
            return ChatGist.list(chats.map { ChatGist.read($0.file, name: $0.name, folder: $0.folder, home: homePath, finder: finder) })
        }.value
        let account = autoPick()?.account ?? account
        let instructions = ChatGist.instructions(count: chats.count)
        async let first = nameByClaude(list, account: account, instructions: instructions, asksAgain: false)
        async let second = nameByClaude(list, account: account, instructions: instructions, asksAgain: false)
        async let third = nameByClaude(list, account: account, instructions: instructions, asksAgain: false)
        let answers = await [first, second, third].compactMap { $0 }.compactMap { ChatGist.groups(in: $0, count: chats.count) }
        guard let groups = ChatGist.agreed(answers) else {
            log.say("sorting \(chats.count) chats into groups: no whole answer")
            return false
        }
        sessionGroups.sort(zip(chats.map(\.key), groups).map { ($0, $1) })
        sessionGroups.save(home: home)
        log.say("sorted \(chats.count) chats into \(Set(groups).count) groups: " + Set(groups).sorted().joined(separator: ", "))
        render()
        return true
    }
}
