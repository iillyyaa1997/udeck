import Foundation
import UDeckAgents

/// Names of sessions (11-25). A session is called, in order: what the person
/// named it here (`/rename Name` in the field), its own name — Claude Code's
/// `custom-title`, Codex's thread name — a name a model made up after its
/// first answer, and until then the first words said in it.
///
/// The model is the session's own agent, so it is there for whoever has the
/// session: a Claude session is named by Haiku under the session's account,
/// a Codex one by its model at the lowest effort. A short run of its own, no
/// tools, no transcript, none of the person's hooks; a bit of the
/// subscription's limit, no money. Once a session, after a finished turn;
/// setting `name_chats` switches it off.
extension AgentsApp {
    /// Whether a model makes up names (setting `name_chats`, on until
    /// switched off).
    var nameChatsEnabled: Bool {
        settings.bool("name_chats", true)
    }

    /// What the model is told; the folder and the conversation's start are
    /// the message. Tried on the operator's own sessions (11-25): «2 to 6
    /// words, what it is about» gave «Продолжение handoff 009»; the rules and
    /// the bad → good pairs below, with one more try for a name that still
    /// starts with continuing (`namingAgain`), gave eight of eight that say
    /// what the work is.
    static let namingInstructions = """
        You name conversations for a list of chats, the way an email has a subject. The message gives the folder \
        the conversation runs in and its start: what the person said and the agent's first answer.
        Write the name that tells the person, weeks later, which conversation this was:
        - at most 5 words, in the language the person writes in; one subject, no second clause after a colon;
        - the subject itself: what is being made, fixed or decided, and in what — a project, a device, a service. \
        Good: «Уведомления Plane в Telegram», «Кнопка обновления не работает», «Шафл-коробка для принтера», \
        «Flaky login test»;
        - never start with continuing or helping — not «Продолжение», «Продолжаем», «Помощь», «Работа над», \
        «Continue», «Help with». When the person continues earlier work, name that work, taking it from the \
        agent's answer if the person only points at a handoff;
        - leave out the agent's or a skill's name, ticket numbers, file paths and the words handoff, prompt, session.
        Bad → good: «Продолжение работы над ботом: команды» → «Команды бота»; «Помощь с настройкой роутера» → \
        «Настройка роутера»; «Continue the release notes: v2» → «Release notes v2».
        \(letters)
        \(soundRules)
        Reply with three lines: the name — no quotes, no full stop — then «Letters: » with the two letters, then «Sound: » with the sound as JSON on one line. Nothing else.
        """

    /// The two letters of a chat's square in the side rail (Q246: «чтобы
    /// буквы так же называл хайку чтобы попадал в название»).
    static let letters = """
        The chat is also drawn as a small square with two letters on it, in a list of many: give the two letters \
        that bring this name to mind at a glance — the first two of its main word, in its alphabet («Кондиционер» → \
        «Ко», «Plane» → «Pl»), or the first letters of two of its words when that tells it apart better \
        («Release notes» → «RN»).
        """

    /// The chat's own sound (Q256 «1»): the rules the samples were made by
    /// (planning-workflow 74-sounds, approach 1), and the other open chats'
    /// sounds in the message to differ from. No sound for an example: on the
    /// real Haiku (12-01, 76-chat-sounds) the example's motif came back in 5
    /// of 12 chats; without it, and asked for a mode and a motif none of the
    /// others has, 11 motifs of 12 were different.
    static let soundRules = """
        The chat also has a sound of its own, heard when it is done or waits for the person: a short motif uDeck \
        plays. Choose it by what the name means, as a sound logo:
        - mode: major_pent (bright, plain), minor_pent (focused, playful), major (solid), lydian (airy: a home, \
        a space, a map), dorian (businesslike: builds, servers, documents), mixolydian (lively), minor (serious, calm);
        - root: the tonic, C4 to C5 mostly — «D4», «F4», «Bb4»;
        - motif: 2 to 4 steps of the mode, counted from 1, the tonic, one past the mode being the octave above — \
        rising for making or starting something, falling for something arriving, a message, steady steps for order;
        - timbre: marimba (wood: parts, boxes, building), kalimba (warm: a home, play), felt (a soft piano: papers, \
        trust, calm), musicbox (a small bell: mail, messages), softsynth (games, the digital), pluck (a string: \
        tools, steady work);
        - tempo: 96 to 160 beats a minute, calmer slower;
        - rhythm: only for a swing, each step's length in beats — [1.5, 0.5, 1].
        When the message lists the other open chats' sounds, make this one easy to tell from all of them by ear: a mode \
        and a motif none of them has if you can, a timbre few of them have. Use the whole range — every mode, timbre, \
        root and tempo above fits some chat.
        The sound as JSON on one line, with these fields: {"mode": …, "root": …, "motif": […], "timbre": …, "tempo": …}.
        """

    /// The last line of `namingInstructions`, and what stands there when the
    /// same call also puts the session in a group (setting `groups_haiku`,
    /// Q223: «чтобы хайку собирал» — no request of its own).
    static let nameOnly = "Reply with three lines: the name — no quotes, no full stop — then «Letters: » with the two letters, then «Sound: » with the sound as JSON on one line. Nothing else."

    static func namingInstructions(groups: [GroupSketch], current: String? = nil) -> String {
        namingInstructions.replacingOccurrences(of: nameOnly, with: """
            \(groupRules(groups: groups, current: current))
            Leave the group's name out of the chat's name: the list shows the group beside it.
            Reply with four lines: the name — no quotes, no full stop — then «Group: » with the group, then \
            «Letters: » with the two letters, then «Sound: » with the sound as JSON on one line. Nothing else.
            """)
    }

    /// A group as Haiku is shown it: its name and some of its open chats —
    /// what it is about, not only what it is called (12-06: «Agents», uDeck's
    /// own plugin, was made a group of its own beside «uDeck»).
    struct GroupSketch: Equatable, Sendable {
        var name: String
        var chats: [String] = []
    }

    /// How one chat's group is chosen, as all of them are at once
    /// (`ChatGist.instructions`, tried on the real chats on 12-03): the same
    /// thing whatever part of it, helpers, a thing of its own, matters of
    /// life — the groups shown with their chats, and the group it is in kept
    /// unless it is now another's (12-06, the operator: «Напиши более
    /// адекватный, который будет хорошо работать для всего»).
    static func groupRules(groups: [GroupSketch], current: String?) -> String {
        let listed = groups.map { group in
            "- " + group.name + ": " + (group.chats.isEmpty ? "no other open chats" : group.chats.joined(separator: "; "))
        }
        var lines = [groups.isEmpty
            ? "The person has no groups of chats yet."
            : "The person keeps chats in groups. The groups now, each with some of its open chats:\n" + listed.joined(separator: "\n")]
        lines.append("""
            Put this chat in a group as the person would, by these steps in order:
            1. The same thing. A chat about a thing a group is about — a product, a client, a course, a piece of research, \
            a trip, a house — goes in that group, whatever part of it the chat is about: a plugin, a module, a page, a \
            release, a bug, its builds or its servers. The places the message says it works in name that thing most \
            surely: a group named as one of them is its group.
            2. Helpers. A chat that works by itself to answer people elsewhere — behind a bot, a mailbox or a channel — \
            goes with the helpers. Waiting for one's own builds or tests is not that.
            3. A thing of its own. A chat about something with a name that the person makes or runs for the long run or \
            with others — an app, a site, a company, a book — that no group is about gets a new group, named as the \
            thing is. It is never put under work or projects.
            4. The rest are matters of life: it goes with others of its kind — studies, looking for a job, papers and \
            claims, the home, health, games and whatever is made for them, servers — in a group of them, or a new one \
            named so.
            A group may have parts, written «Group › Part»: one part of its thing — a plugin, the builds, the site, the \
            phones' lab — that chats of it are about. Put the chat in a part when it is about one: a part there is when \
            one fits, else a new part named as that part of the thing is — never named after this chat alone.
            """)
        if let current {
            lines.append("It is in «\(current)» now: keep it there, unless it is now about another group's thing "
                         + "or «\(current)» is itself a part of another group's thing.")
        }
        lines.append("A new group's name is one or two words in the language "
                     + (groups.isEmpty ? "the person writes in" : "the groups are in")
                     + ", never a tool's, a skill's, a folder's or a single chat's: the group is what the work is for.")
        return lines.joined(separator: "\n")
    }

    /// What Haiku is told to put a chat already named in a group, and no more:
    /// its name, letters and sound stay as they are.
    static func placingInstructions(groups: [GroupSketch], current: String? = nil) -> String {
        """
        You sort a person's chats with AI agents into groups. \(groupRules(groups: groups, current: current))
        Reply with one line: «Group: » and the group. Nothing else.
        """
    }

    /// The name and the group in an answer to `namingInstructions(groups:)`.
    nonisolated static func nameAndGroup(_ answer: String) -> (name: String, group: String?) {
        let read = named(answer)
        return (read.name, read.group)
    }

    /// The name, the group, the square's two letters and the sound in an
    /// answer — the sound nil when it will not do (`ChatSound.strict`).
    ///
    /// The name is the lines before the first labelled one (Group, Letters,
    /// Sound — «Группа», «Буквы», «Звук»); a label's value is the rest of its
    /// line, or the lines after it up to the next label: a sound's JSON spread
    /// over lines, fenced in ```json or on the line below its label is read
    /// whole, and nothing of it reaches the name.
    nonisolated static func named(_ answer: String) -> (name: String, group: String?, letters: String?, sound: ChatSound?) {
        let labels = ["group": ["group", "группа"], "letters": ["letters", "буквы"], "sound": ["sound", "звук"]]
        var name: [String] = []
        var values: [String: [String]] = [:]
        var current: String?
        for raw in answer.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            // A label, perhaps in bold or after a list's dash: «**Sound:** {…}».
            let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: "*_#->• "))
            let lower = bare.lowercased()
            if let (key, word) = labels.lazy.flatMap({ key, words in words.map { (key, $0) } })
                .first(where: { lower.hasPrefix($0.1 + ":") || lower.hasPrefix($0.1 + " :") }) {
                current = key
                let rest = bare.dropFirst(word.count).drop { $0 == " " || $0 == ":" || $0 == "*" || $0 == "_" }
                values[key, default: []] = [String(rest)]
                continue
            }
            if let current {
                values[current, default: []].append(String(raw))
            } else if !line.isEmpty {
                name.append(line)
            }
        }
        func value(_ key: String) -> String? {
            let text = (values[key] ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
            return text
        }
        var group: String?
        if let text = value("group") {
            let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " «»\"'."))
            if !trimmed.isEmpty, trimmed.count <= 40 { group = trimmed }
        }
        let letters = value("letters").flatMap { squareLetters($0) }
        let sound = values["sound"].flatMap { soundJSON($0) }.flatMap { JSONValue.line(Substring($0)) }
            .flatMap(ChatSound.strict)
        return (name.joined(separator: " "), group, letters, sound)
    }

    /// The JSON of a sound's lines: its fences (```json, ```) and backticks
    /// taken off, what is around its braces left out.
    nonisolated static func soundJSON(_ lines: [String]) -> String? {
        let kept = lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
        var text = kept.joined(separator: "\n").replacingOccurrences(of: "`", with: "")
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close else { return nil }
        text = String(text[open...close])
        return text
    }

    /// Two letters or digits, the first a capital — or none.
    nonisolated static func squareLetters(_ text: String) -> String? {
        let kept = text.filter { $0.isLetter || $0.isNumber }
        guard kept.count == 2, let first = kept.first, let second = kept.last else { return nil }
        return String(first).uppercased() + String(second)
    }

    /// What the model is told once more, about a name that will not do.
    nonisolated static func namingAgain(_ name: String) -> String {
        "«\(name)» does not do: a name says what the work is about, in at most 5 words, with no colon, and never "
            + "starts with continuing or helping. Give your answer again, in the lines you were asked for."
    }

    // MARK: - Known names

    /// The session's name as kept here, and that it is this plugin's; a name
    /// the person gave before the session had an id is kept now.
    func applyKnownName(_ conversation: Conversation) {
        let agent = conversation.first
        guard let key = agent.nameKey else { return }
        var changed = names.mark(key)
        if agent.titleSource == .person, names.entries[key]?.byPerson != true {
            names.name(key, agent.title, byPerson: true)
            changed = true
        } else if let (name, source) = names.entries[key]?.named {
            agent.name(name, from: source)
        } else if agent.titleSource == .model {
            // A model's name it came with — «Новый с итогом» carries the old
            // one's — kept, so it is the name again after a restart.
            names.name(key, agent.title, byPerson: false)
            changed = true
        }
        if changed { names.save(home: home) }
    }

    /// A saved Claude session's name, with the names kept here.
    func name(of saved: SavedSession) -> String {
        let (name, source) = saved.named
        if let (kept, keptSource) = names.entries[ChatNames.key(.claude, saved.sessionID)]?.named, keptSource >= source {
            return kept
        }
        return name
    }

    /// A saved Codex thread's name, with the names kept here.
    func name(of saved: CodexSaved) -> String {
        if let (kept, keptSource) = names.entries[ChatNames.key(.codex, saved.id)]?.named, keptSource >= saved.source {
            return kept
        }
        return saved.title
    }

    /// Whether the history lists a saved session: one a person started, in
    /// a terminal or here — not one a program ran.
    func listsInHistory(_ saved: SavedSession) -> Bool {
        !saved.byAProgram || names.entries[ChatNames.key(.claude, saved.sessionID)] != nil
    }

    // MARK: - After a turn

    /// A turn finished: the session's own name read again — a hook or the
    /// terminal may have given it one — and, with none, one made up.
    func nameAfterTurn(_ conversation: Conversation) {
        applyKnownName(conversation)
        let agent = conversation.first
        guard let key = agent.nameKey else { return }
        guard case .claude(let session) = agent, let id = session.sessionID else {
            if names.entries[key]?.born == nil {
                names.born(key, startedHere.contains(conversation.id) ? Date() : .distantPast)
                names.save(home: home)
            }
            if let reason = namingReason(conversation, key: key) { makeUpName(conversation, key: key, reason: reason) }
            return
        }
        let config = session.account.folder(home: home)
        Task {
            let (own, created) = await Task.detached(priority: .utility) { () -> (String?, Date?) in
                guard let file = SessionHistory.transcript(ofSession: id, config: config) else { return (nil, nil) }
                let created = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.creationDate] as? Date
                return (SessionHistory.glance(file).customTitle, created)
            }.value
            if let own, session.name(own, from: .own) { render() }
            // When it began: its transcript's, the first time it is asked.
            if names.entries[key]?.born == nil {
                names.born(key, created ?? (startedHere.contains(conversation.id) ? Date() : .distantPast))
                names.save(home: home)
            }
            if let reason = namingReason(conversation, key: key) { makeUpName(conversation, key: key, reason: reason) }
        }
    }

    /// How long Haiku may name a chat again after each answer (Q252 «1»):
    /// its first hour; then its name, group, letters and sound stay.
    static let namingHour: TimeInterval = 3600

    /// Whether the chat is in its first hour.
    func isYoung(_ key: String, now: Date = Date()) -> Bool {
        guard let born = names.entries[key]?.born else { return false }
        return now.timeIntervalSince(born) < Self.namingHour
    }

    /// Why a session is named now, if it is (Q252 «1»): in its first hour,
    /// after each answer, by what it is about now — the summary a new chat
    /// carries the first time; one with no name a model or the person gave
    /// gets one; one named before the letters came gets its letters and,
    /// with no group, a group — its name kept. The person's name, or the
    /// session's own, is never touched.
    func namingReason(_ conversation: Conversation, key: String, now: Date = Date()) -> NamingReason? {
        let source = conversation.first.titleSource
        let carried = carriedForNaming.removeValue(forKey: conversation.id)
        if isYoung(key, now: now), source != .person, source != .own {
            if source < .model, carried == nil { return .start }
            return .milestone(carried ?? "")
        }
        if source < .model { return .start }
        // The pass, tried as many times as a name is: a model that gives no
        // letters is not asked after every turn for ever. A chat named before
        // its sound came gets it so too (Q256): once — the answer keeps a
        // sound whatever it says, its hash's when the model's will not do.
        if names.entries[key]?.code == nil || names.entries[key]?.sound == nil,
           namingTries["pass:" + key, default: 0] < Self.namingTries {
            namingTries["pass:" + key, default: 0] += 1
            return .pass
        }
        // In no group of Haiku's or the person's (Q276 «1»): Haiku puts it in
        // one by what it is about — once, a few tries — and nothing else.
        if needsPlacing(conversation, key: key), namingTries["place:" + key, default: 0] < Self.namingTries {
            namingTries["place:" + key, default: 0] += 1
            return .place
        }
        return nil
    }

    /// Whether Haiku is to put the chat in a group: a Claude chat, with
    /// `groups_haiku` on, that neither Haiku nor the person has placed.
    func needsPlacing(_ conversation: Conversation, key: String) -> Bool {
        groupsHaikuEnabled && conversation.first.provider == .claude && sessionGroups.placed[key] == nil
    }

    /// Every open chat Haiku has yet to put in a group, one after another —
    /// when Agents starts, its placements by older rules let go
    /// (`SessionGroups.haikuRules`).
    public func placeTheUnplaced() async {
        if sessionGroups.forgetOldHaikuPlacements() { sessionGroups.save(home: home) }
        for conversation in conversations {
            guard let key = conversation.first.nameKey, needsPlacing(conversation, key: key),
                  namingTries["place:" + key, default: 0] < Self.namingTries else { continue }
            namingTries["place:" + key, default: 0] += 1
            await makeUpName(conversation, key: key, reason: .place)?.value
        }
        render()
    }

    /// Tries at making a name up a session gets in a run: one that fails —
    /// the account out of its limit, no answer in time — is tried again after
    /// the next turn.
    static let namingTries = 3

    /// A name made up by the session's own agent — for one with nothing
    /// better than its first words, once it answers or `namingTries` times;
    /// again at a milestone; or, in the one pass, only its group and letters.
    @discardableResult
    func makeUpName(_ conversation: Conversation, key: String, reason: NamingReason = .start) -> Task<Void, Never>? {
        if reason == .place { return placeInGroup(conversation, key: key) }
        let agent = conversation.first
        // One at a time: an answer while it is named is named after.
        guard nameChatsEnabled, !namingNow.contains(key) else { return nil }
        let renames: Bool
        var excerpt = "Folder: " + conversation.folder.lastPathComponent + "\n\n"
        switch reason {
        case .start:
            guard agent.titleSource < .model, namingTries[key, default: 0] < Self.namingTries,
                  let start = Self.excerpt(agent.items) else { return nil }
            namingTries[key, default: 0] += 1
            renames = true
            excerpt += start
        case .milestone(let summary):
            // The person's name, or the session's own, is never touched.
            guard agent.titleSource != .person, agent.titleSource != .own else { return nil }
            renames = true
            let began = summary.isEmpty ? Self.excerpt(agent.items).map { "How it began:\n" + $0 + "\n\n" } ?? "" : ""
            excerpt += Self.milestoneNote + "\n\n" + began + Self.nowExcerpt(summary, agent.items)
        case .pass:
            guard let start = Self.excerpt(agent.items) else { return nil }
            renames = agent.titleSource < .model
            let summary = conversation.claude?.contextTrack.compactions.last?.summary
            excerpt += summary.map { Self.nowExcerpt($0, agent.items) } ?? start
        case .place:
            // Taken by `placeInGroup` above.
            return nil
        }
        // A name that stays is what its sound is chosen by.
        if !renames { excerpt = "The chat is called «\(agent.title)»: keep that name, and choose its sound by it.\n\n" + excerpt }
        excerpt += otherSoundsNote(besides: conversation)
        // Haiku puts it in a group with the same call — not a session the
        // person placed, nor a Codex one, whose model names it.
        let grouping = groupsHaikuEnabled && agent.provider == .claude && sessionGroups.placed[key]?.by != .person
            && (reason != .pass || sessionGroups.placed[key] == nil)
        var instructions = Self.namingInstructions
        if grouping {
            let tally = groupTally(conversation)
            let places = tally.weights.sorted { $0.value > $1.value }.prefix(4).compactMap { tally.names[$0.key] }
            if !places.isEmpty { excerpt = "Places it works in: " + places.joined(separator: ", ") + "\n" + excerpt }
            excerpt = worksByItself(conversation) + excerpt
            instructions = Self.namingInstructions(groups: groupSketches(besides: conversation),
                                                   current: group(of: conversation).map { groupPath($0.key) })
        }
        namingNow.insert(key)
        return Task {
            defer { namingNow.remove(key) }
            let answer: String? = switch agent {
            case .claude(let session): await nameByClaude(excerpt, account: session.account, instructions: instructions)
            case .codex(let session): await nameByCodex(excerpt, like: session)
            }
            guard let answer else { return }
            if reason == .start { namingTries[key] = Self.namingTries }
            let read = Self.named(answer)
            if grouping, let group = read.group {
                sessionGroups.placeByHaiku(key, in: group)
                sessionGroups.save(home: home)
            }
            if let letters = read.letters { names.letters(key, letters) }
            // Its sound, told apart from the other open chats' — its hash's
            // when the model's will not do; the name is taken as ever.
            names.sound(key, (read.sound ?? ChatSound.hashed(key)).distinct(from: otherSounds(besides: conversation)))
            names.save(home: home)
            log.say("named \(key) (\(reason.word)): \(renames ? "name, " : "")\(read.group == nil ? "" : "group, ")"
                    + "\(read.letters == nil ? "no letters" : "letters"), \(read.sound == nil ? "the hash's sound" : "a sound")")
            guard renames, let name = ChatNames.cleaned(read.name) else {
                render()
                return
            }
            names.name(key, name, byPerson: false)
            names.save(home: home)
            guard agent.name(name, from: .model) else {
                render()
                return
            }
            if case .codex(let session) = agent { await session.setName(name) }
            render()
        }
    }

    /// Haiku puts a chat in a group by what it is about (Q276 «1») — its
    /// name, letters and sound left as they are; the chat's name, the places
    /// it works in and how it began, or what it is about now, are what it
    /// goes by.
    func placeInGroup(_ conversation: Conversation, key: String) -> Task<Void, Never>? {
        let agent = conversation.first
        guard case .claude(let session) = agent, !namingNow.contains(key), let start = Self.excerpt(agent.items)
        else { return nil }
        var excerpt = "The chat is called «\(agent.title)». Folder: " + conversation.folder.lastPathComponent + "\n\n"
        let tally = groupTally(conversation)
        let places = tally.weights.sorted { $0.value > $1.value }.prefix(4).compactMap { tally.names[$0.key] }
        if !places.isEmpty { excerpt += "Places it works in: " + places.joined(separator: ", ") + "\n\n" }
        excerpt += worksByItself(conversation)
        let summary = conversation.claude?.contextTrack.compactions.last?.summary
        excerpt += summary.map { Self.nowExcerpt($0, agent.items) } ?? start
        let instructions = Self.placingInstructions(groups: groupSketches(besides: conversation),
                                                    current: group(of: conversation).map { groupPath($0.key) })
        namingNow.insert(key)
        return Task {
            defer { namingNow.remove(key) }
            let answer = await nameByClaude(excerpt, account: session.account, instructions: instructions,
                                            asksAgain: false)
            guard let answer, let group = Self.named(answer).group else {
                log.say("placed \(key): no group in the answer")
                return
            }
            sessionGroups.placeByHaiku(key, in: group)
            sessionGroups.save(home: home)
            log.say("placed \(key) in «\(group)»")
            render()
        }
    }

    /// A line saying the chat works by itself behind what it watches — a
    /// bot's inbox — when Agents has found that out (`lookAfterListeners`),
    /// as the sorting of all of them says it (`ChatGist.list`): the helpers'
    /// group is known by it. Empty when not known.
    func worksByItself(_ conversation: Conversation) -> String {
        guard let id = conversation.claude?.sessionID, case .some(.some(let what)) = listeners[id]?.listensTo else { return "" }
        return "It works by itself: most of its turns are begun by what it watches, as «\(what)».\n\n"
    }

    /// What a conversation is named by again, in its first hour.
    static let milestoneNote = "Name this conversation by what it is about now, which may have moved on from how it began."

    /// What a conversation is about now: the summary it was compacted to or
    /// carried — its end, the newest — and the last things said in it.
    nonisolated static func nowExcerpt(_ summary: String, _ items: [FeedItem]) -> String {
        var parts: [String] = []
        let summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty { parts.append("What it is about now:\n" + String(summary.suffix(3000))) }
        var said: String?
        var answer: String?
        for item in items.reversed() {
            switch item {
            case .user(_, let text) where said == nil:
                if let words = ChatNames.substance(text) { said = String(words.prefix(600)) }
            case .assistant(_, let text, _) where answer == nil && !text.isEmpty:
                answer = String(text.prefix(600))
            default:
                continue
            }
            if said != nil, answer != nil { break }
        }
        if let said { parts.append("Person, last: " + said) }
        if let answer { parts.append("Agent, last: " + answer) }
        return parts.joined(separator: "\n\n")
    }

    /// What the model names a session by: the first things the person said
    /// that say anything — a pasted prompt included, which is often the whole
    /// of the task — and the first answer, a few hundred characters of each. Nil while the person has said nothing of the kind.
    nonisolated static func excerpt(_ items: [FeedItem]) -> String? {
        var said: [String] = []
        var answer: String?
        for item in items {
            switch item {
            case .user(_, let text) where said.count < 3:
                if let words = ChatNames.substance(text) { said.append(String(words.prefix(600))) }
            case .assistant(_, let text, _) where answer == nil && !said.isEmpty && !text.isEmpty:
                answer = String(text.prefix(600))
            default:
                continue
            }
            if said.count == 3, answer != nil { break }
        }
        guard !said.isEmpty else { return nil }
        return (said.map { "Person: " + $0 } + (answer.map { ["Agent: " + $0] } ?? [])).joined(separator: "\n\n")
    }

    // MARK: - Sounds

    /// The chat's sound: the one kept with its name, else its key's hash's —
    /// a chat not yet named sounds as its hash says (Q256).
    func sound(of conversation: Conversation) -> ChatSound {
        let key = conversation.first.nameKey
        if let key, let kept = names.entries[key]?.sound { return kept }
        return ChatSound.hashed(key ?? conversation.id.uuidString)
    }

    /// The other open chats' sounds — those kept with their names: a chat not
    /// yet named sounds as its hash says only for now, and is no sound to
    /// differ from (it gets its own, told apart, when it is named).
    func otherSounds(besides conversation: Conversation) -> [ChatSound] {
        conversations.filter { $0.id != conversation.id }.compactMap { other in
            other.first.nameKey.flatMap { names.entries[$0]?.sound }
        }
    }

    /// The other open chats' sounds, for the model to differ from — without
    /// their names, which are no part of this chat's.
    func otherSoundsNote(besides conversation: Conversation) -> String {
        let lines = otherSounds(besides: conversation).prefix(12).compactMap { try? $0.json.encodedLine() }
        guard !lines.isEmpty else { return "" }
        return "\n\nThe other open chats' sounds:\n" + lines.joined(separator: "\n")
    }

    // MARK: - The history's names

    /// The history's sessions with no name a model made or the person gave,
    /// named one at a time — once a run each — on an account with room in
    /// its limits: a status line's `custom-title` is no name (the operator,
    /// 11-25: «1»). About two thousand tokens a session, once.
    func nameHistory() {
        guard nameChatsEnabled, historyNaming == nil else { return }
        let waiting = history.filter { saved in
            let key = ChatNames.key(.claude, saved.sessionID)
            return names.entries[key]?.name == nil && namingTries[key, default: 0] == 0
        }
        guard !waiting.isEmpty else { return }
        historyNaming = Task { [weak self] in
            for saved in waiting {
                guard let self else { return }
                await self.nameSaved(saved)
            }
            self?.historyNaming = nil
        }
    }

    /// A saved session named by its opening, once.
    func nameSaved(_ saved: SavedSession) async {
        let key = ChatNames.key(.claude, saved.sessionID)
        guard names.entries[key]?.name == nil, namingTries[key, default: 0] == 0 else { return }
        namingTries[key] = Self.namingTries
        let file = saved.file
        let items = await Task.detached(priority: .utility) { SessionHistory.opening(of: file) }.value
        guard let start = Self.excerpt(items) else { return }
        let excerpt = "Folder: " + (saved.folderName ?? "") + "\n\n" + start
        guard let answer = await nameByClaude(excerpt, account: autoPick()?.account ?? account) else { return }
        let read = Self.named(answer)
        if let letters = read.letters { names.letters(key, letters) }
        names.sound(key, read.sound ?? ChatSound.hashed(key))
        guard let name = ChatNames.cleaned(read.name) else { return }
        names.name(key, name, byPerson: false)
        names.save(home: home)
        conversations.first { $0.claude?.sessionID == saved.sessionID }?.first.name(name, from: .model)
        render()
    }

    // MARK: - The person's own name

    /// `/rename Name` typed in the field: the session is called that, over
    /// any other name; in Codex too. True when the text was that.
    func renameFromTheField(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased() == "/rename" || trimmed.lowercased().hasPrefix("/rename ") else { return false }
        guard let conversation = selected else { return true }
        guard let name = ChatNames.own(String(trimmed.dropFirst("/rename".count))) else {
            conversation.current.note("rename-how")
            return true
        }
        let agent = conversation.first
        agent.name(name, from: .person)
        if let key = agent.nameKey {
            names.name(key, name, byPerson: true)
            names.save(home: home)
        }
        conversation.current.note("renamed:" + name)
        if case .codex(let session) = agent { Task { await session.setName(name) } }
        return true
    }

    // MARK: - The runs that make a name up

    /// A folder of its own for the runs: no project of the person's, so no
    /// project settings and no CLAUDE.md of one.
    private func namingFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agents-name", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Haiku's name for `excerpt`, under `account`: `claude` without the
    /// person's settings (their hooks would run for it), tools, MCP servers
    /// or a transcript.
    func nameByClaude(_ excerpt: String, account: ChatAccount, instructions: String = namingInstructions,
                      asksAgain: Bool = true) async -> String? {
        // From the account's folder whose sign-in holds: asked from one that is
        // signed out, Haiku says nothing (12-03, three times at once).
        let environment = runnable(account).environment(from: await environment())
        guard let (executable, prefix) = program("claude", setting: "UDECK_SETTING_CLAUDE", path: environment["PATH"] ?? "")
        else { return nil }
        let arguments = prefix + ClaudeOutbound.arguments(model: "haiku")
            + ["--setting-sources", "project", "--no-session-persistence", "--tools", "", "--strict-mcp-config",
               "--system-prompt", instructions]
        guard let process = try? AgentProcess(executable: executable, arguments: arguments, environment: environment,
                                              directory: namingFolder()) else { return nil }
        let connection = ClaudeCodeConnection(channel: process)
        await connection.start()
        defer { Task { _ = await connection.close(grace: .seconds(2)) } }
        guard (try? await connection.request({ ClaudeOutbound.initialize(id: $0) }, timeout: .seconds(30))) != nil,
              (try? await connection.send(ClaudeOutbound.userMessage(excerpt))) != nil else { return nil }
        let events = connection.events
        return await Self.within(.seconds(90)) {
            var triedAgain = false
            for await event in events {
                switch event {
                case .turnFinished(let result, _):
                    guard !result.isError else { return nil }
                    if asksAgain, !triedAgain, ChatNames.willNotDo(Self.nameAndGroup(result.result).name) {
                        triedAgain = true
                        try? await connection.send(ClaudeOutbound.userMessage(Self.namingAgain(result.result)))
                        continue
                    }
                    return result.result
                case .rateLimit(let limit, _) where limit.status == "rejected":
                    // Out of its limit: the CLI would wait hours to try again.
                    return nil
                case .system("api_retry", _):
                    return nil
                case .request(let request):
                    // Nothing to run for a name.
                    try? await connection.send(ClaudeOutbound.deny(request.requestID, message: "Only a name is wanted."))
                default:
                    continue
                }
            }
            return nil
        }
    }

    /// Codex's name for `excerpt`, by the model `session` runs with at its
    /// lowest effort: a thread of its own that is not saved.
    func nameByCodex(_ excerpt: String, like session: CodexSession) async -> String? {
        let environment = await environment()
        guard let (executable, prefix) = program("codex", setting: "UDECK_SETTING_CODEX", path: environment["PATH"] ?? ""),
              let connection = try? CodexConnection(executable: executable, arguments: prefix + ["app-server"],
                                                    environment: environment, directory: namingFolder())
        else { return nil }
        await connection.start()
        defer { Task { _ = await connection.close(grace: .seconds(2)) } }
        let events = connection.events
        let model = session.chosenModel ?? session.model
        var thread: [String: JSONValue] = ["cwd": .string(namingFolder().path), "ephemeral": true,
                                           "developerInstructions": .string(Self.namingInstructions)]
        if let model { thread["model"] = .string(model) }
        guard (try? await connection.handshake(client: "udeck-agents", version: "0.1.0")) != nil,
              let started = try? await connection.request("thread/start", .object(thread), timeout: .seconds(30)),
              let threadID = started["thread"]?["id"]?.string else { return nil }
        var turn: [String: JSONValue] = ["threadId": .string(threadID),
                                         "input": [["type": "text", "text": .string(excerpt)]]]
        if let effort = Self.lowestEffort(of: session.models.first { $0.value == model }?.efforts ?? []) {
            turn["effort"] = .string(effort)
        }
        guard (try? await connection.request("turn/start", .object(turn), timeout: .seconds(30))) != nil else { return nil }
        let effort = turn["effort"]
        return await Self.within(.seconds(90)) {
            var answer: String?
            var triedAgain = false
            for await event in events {
                if let approval = event.approval {
                    try? await connection.send(CodexOutbound.decide(approval, "decline"))
                    continue
                }
                if let reply = CodexOutbound.refusal(event) {
                    try? await connection.send(reply)
                    continue
                }
                guard case .notification(let method, let params) = event,
                      params["threadId"]?.string == threadID else { continue }
                if method == "item/completed", params["item"]?["type"]?.string == "agentMessage",
                   let text = params["item"]?["text"]?.string, !text.isEmpty {
                    answer = text
                }
                guard method == "turn/completed" else { continue }
                if !triedAgain, let named = answer, ChatNames.willNotDo(named) {
                    triedAgain = true
                    var again: [String: JSONValue] = ["threadId": .string(threadID),
                                                      "input": [["type": "text", "text": .string(Self.namingAgain(named))]]]
                    if let effort { again["effort"] = effort }
                    _ = try? await connection.request("turn/start", .object(again), timeout: .seconds(30))
                    continue
                }
                return answer
            }
            return answer
        }
    }

    /// The lowest of a model's efforts: a name needs no thinking.
    nonisolated static func lowestEffort(of efforts: [String]) -> String? {
        ["none", "minimal", "low", "medium", "high", "xhigh", "max"].first { efforts.contains($0) }
    }

    /// `work`'s answer, or nil when it takes longer than `limit` — really
    /// then: a task group waits for `work` to end however it is cancelled.
    nonisolated static func within(_ limit: Duration, _ work: @escaping @Sendable () async -> String?) async -> String? {
        let once = OnceAnswer()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            Task { once.finish(await work()) }
            Task {
                try? await Task.sleep(for: limit)
                once.finish(nil)
            }
        }
    }
}

/// A continuation resumed once, whichever answers first.
final class OnceAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?

    func set(_ continuation: CheckedContinuation<String?, Never>) {
        lock.withLock { self.continuation = continuation }
    }

    func finish(_ value: String?) {
        let waiting = lock.withLock { () -> CheckedContinuation<String?, Never>? in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(returning: value)
    }
}

/// What a naming call is for (Q252): a new chat's first name; again, in its
/// first hour, by what it is about now — the summary a new chat carries the
/// first time — the name, the group and the letters chosen again; or the one
/// pass over a chat named before the letters came, for its letters and, with
/// none, a group.
enum NamingReason: Equatable {
    case start
    case milestone(String)
    case pass
    /// Only put in a group, by Haiku (Q276 «1»): its name, letters and sound
    /// stay.
    case place

    var word: String {
        switch self {
        case .start: "start"
        case .milestone: "milestone"
        case .pass: "pass"
        case .place: "place"
        }
    }
}
