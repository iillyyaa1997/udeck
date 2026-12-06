import CryptoKit
import Foundation
import UDeckAgents

/// Sessions in groups (11-28). The operator: grouped by what each session
/// works on, «а еще давай может добавим галочку, чтобы хайку собирал» and a
/// way to start a chat in a group straight from it (Q223 «1»); a plain «＋»
/// on each group's heading, a right-click menu on it — Новый чат здесь,
/// Переименовать, Цвет, Распустить — and ✦ on the groups Haiku chose (Q224
/// «1», «оставь чистый плюсик, без фона»); and «перетаскивать сессии между
/// группами». Measured then: 11 of his 12 sessions ran from one folder, so a
/// session's folder says nothing — the files it reads and changes do.
///
/// A session's group, in order: where the person put it (dragged, «Перенести
/// в…», `/move-to`), where Haiku put it when it named the session (setting
/// `groups_haiku`), and else where most of the files it touched are
/// (`groups_auto`). Kept in `~/.udeck/agents/groups.json`, with the groups'
/// own names, colours, and the ones dissolved — those no longer gather by
/// themselves.
public struct SessionGroups: Codable, Equatable, Sendable {
    public struct Group: Codable, Equatable, Sendable {
        /// The name shown, as the person or the first finder gave it.
        public var name: String
        /// One of uDeck's menu colours; none: one picked from the group's key.
        public var color: String?
        /// Dissolved by the person: no session gathers into it by itself.
        public var dissolved: Bool?
        /// Pinned on top of the list (Q288 «1»).
        public var pinned: Bool?
        /// The key of the group it is a part of — a subgroup, one level deep
        /// (Q289 «1»): «Agents» in «uDeck».
        public var parent: String?

        public init(name: String, color: String? = nil, dissolved: Bool? = nil, pinned: Bool? = nil, parent: String? = nil) {
            self.name = name
            self.color = color
            self.dissolved = dissolved
            self.pinned = pinned
            self.parent = parent
        }
    }

    public enum By: String, Codable, Sendable {
        case person, haiku
    }

    public struct Placement: Codable, Equatable, Sendable {
        /// The group's key; nil — in none, as the person chose.
        public var group: String?
        public var by: By
        /// The rules Haiku placed it by (`SessionGroups.haikuRules`); none:
        /// the first ones, by the folders it worked in.
        public var rules: Int?
        /// A part of its group Haiku said it is about, waiting for a second
        /// chat of that part to become a subgroup (Q290 «1»: never a
        /// subgroup of one chat).
        public var candidate: String?

        public init(group: String?, by: By, rules: Int? = nil, candidate: String? = nil) {
            self.group = group
            self.by = by
            self.rules = rules
            self.candidate = candidate
        }
    }

    /// The rules Haiku places sessions by. 2 (12-03, the operator's Q276 «1»):
    /// by what the work is about — a project, an area — never by the tool,
    /// the skill or the folder of notes it uses: six chats on six subjects
    /// had gathered in «Planning-workflow», the folder their plans are in.
    /// 3 (12-03, Q281): a project of its own is a group of its own, the rest
    /// are in broad areas; every open chat is sorted at once (`ChatGist`).
    /// A placement by older rules is made again, once.
    public static let haikuRules = 3

    /// By key (`key(_:)` of the name first found).
    public var groups: [String: Group] = [:]
    /// By the session's name key (`ChatNames.key`).
    public var placed: [String: Placement] = [:]
    /// The groups in the person's order, dragged by their headings (11-29);
    /// the rest after them, as their first session comes.
    public var order: [String]? = nil
    /// The rules the open chats were last sorted by, all at once; nil: never.
    public var sortedBy: Int? = nil
    /// Chats pinned on top of their group, in the order pinned (Q288 «1»):
    /// their name keys.
    public var pinnedChats: [String]? = nil

    /// `moved` put before `before`, in `shown` — the order the menu shows now.
    public mutating func move(_ moved: String, before: String, shown: [String]) {
        var keys = shown
        keys.removeAll { $0 == moved }
        let at = keys.firstIndex(of: before) ?? keys.endIndex
        keys.insert(moved, at: at)
        order = keys
    }

    public init(groups: [String: Group] = [:], placed: [String: Placement] = [:]) {
        self.groups = groups
        self.placed = placed
    }

    public static func file(home: URL) -> URL { home.appendingPathComponent(".udeck/agents/groups.json") }

    public static func load(home: URL) -> SessionGroups {
        guard let data = try? Data(contentsOf: file(home: home)),
              let groups = try? JSONDecoder().decode(SessionGroups.self, from: data) else { return SessionGroups() }
        return groups
    }

    public func save(home: URL) {
        let file = Self.file(home: home)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(self) { try? data.write(to: file, options: .atomic) }
    }

    /// A group's key: its name as found, in lower case — «warren» the
    /// repository and «architecture/warren» are one group.
    public static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The key of a group named `name` — by its key, or by the name a group
    /// was given since («Варрен» for «warren»).
    public func key(named name: String) -> String {
        let wanted = Self.key(name)
        if groups[wanted] != nil { return wanted }
        return groups.first { Self.key($0.value.name) == wanted }?.key ?? wanted
    }

    /// The name shown for `key`: the group's own, or `found` with a capital.
    public func name(_ key: String, found: String?) -> String {
        if let name = groups[key]?.name { return name }
        let found = found ?? key
        return found.prefix(1).uppercased() + found.dropFirst()
    }

    public func isDissolved(_ key: String) -> Bool { groups[key]?.dissolved == true }

    /// uDeck's menu colours (0.9.37), gray last: a group gets one of the
    /// others by its key until the person picks one.
    public static let colors = ["blue", "green", "orange", "purple", "pink", "teal", "brown", "red", "gray"]

    public func color(_ key: String) -> String {
        if let color = groups[key]?.color { return color }
        let byte = Array(SHA256.hash(data: Data(key.utf8))).first ?? 0
        return Self.colors[Int(byte) % (Self.colors.count - 1)]
    }

    /// The letter on a group's badge.
    public static func badge(_ name: String) -> String {
        String(name.first { $0.isLetter || $0.isNumber } ?? "•").uppercased()
    }

    /// The person put a session somewhere — a group, or none (`nil`) — and a
    /// group they name is no longer dissolved.
    public mutating func place(_ session: String, in group: String?, name: String? = nil) {
        placed[session] = Placement(group: group, by: .person)
        if let group {
            if groups[group] == nil, let name { groups[group] = Group(name: name) }
            groups[group]?.dissolved = nil
        }
    }

    /// Haiku put a session in `name` — unless the person did already. A
    /// name «Group › Part» is a part of a group (Q290 «1»): its subgroup when
    /// there is one; made when another chat of that group waits for the same
    /// part, both moved into it; else the group, the part remembered.
    public mutating func placeByHaiku(_ session: String, in name: String) {
        guard placed[session]?.by != .person else { return }
        let path = Self.path(name)
        let key = key(named: path.group)
        guard !isDissolved(key) else { return }
        // A part of a part is not made: a group that is a part already takes
        // the chat as it is.
        let top = groups[key]?.parent.flatMap { groups[$0] != nil ? $0 : nil } ?? key
        if groups[key] == nil { groups[key] = Group(name: path.group) }
        guard let part = path.part, top == key else {
            placed[session] = Placement(group: key, by: .haiku, rules: Self.haikuRules)
            return
        }
        if let sub = subgroup(named: part, of: key) {
            placed[session] = Placement(group: sub, by: .haiku, rules: Self.haikuRules)
            return
        }
        let waiting = placed.filter { other in
            other.key != session && other.value.group == key && other.value.by == .haiku
                && other.value.candidate.map(Self.key) == Self.key(part)
        }.keys
        guard !waiting.isEmpty else {
            placed[session] = Placement(group: key, by: .haiku, rules: Self.haikuRules, candidate: part)
            return
        }
        let sub = Self.key(key + " › " + part)
        groups[sub] = Group(name: part, parent: key)
        for chat in waiting + [session] { placed[chat] = Placement(group: sub, by: .haiku, rules: Self.haikuRules) }
    }

    /// «uDeck › Agents» as a group and a part of it; a name with no «›» as a
    /// group alone.
    public static func path(_ name: String) -> (group: String, part: String?) {
        let parts = name.split(separator: "›", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return (name.trimmingCharacters(in: .whitespaces), nil) }
        return (parts[0], parts[1])
    }

    /// The subgroup of `parent` called `name`, if there is one.
    public func subgroup(named name: String, of parent: String) -> String? {
        groups.first { $0.value.parent == parent && $0.value.dissolved != true && Self.key($0.value.name) == Self.key(name) }?.key
    }

    /// The person pinned a group on top, or no longer (Q288 «1»).
    public mutating func pin(_ key: String, _ on: Bool, name: String) {
        groups[key, default: Group(name: name)].pinned = on ? true : nil
    }

    /// The person pinned a chat on top of its group, or no longer.
    public mutating func pinChat(_ session: String, _ on: Bool) {
        var list = (pinnedChats ?? []).filter { $0 != session }
        if on { list.append(session) }
        pinnedChats = list.isEmpty ? nil : list
    }

    /// The person made `key` a part of `parent`, or no longer (`nil`) — one
    /// level: a group with parts of its own, or a part, is no part of
    /// another; nor is a group of itself.
    @discardableResult
    public mutating func nest(_ key: String, in parent: String?, name: String) -> Bool {
        if let parent {
            guard parent != key, groups[parent]?.parent == nil,
                  !groups.values.contains(where: { $0.parent == key }) else { return false }
        }
        groups[key, default: Group(name: name)].parent = parent
        return true
    }

    /// Every open chat's group, found at once: a new start. The placements of
    /// before go with the groups that gathered by them — a chat that went on
    /// in a new one had its group as if the person had chosen it, so which of
    /// them the person did choose is not known; a group's colour, a name the
    /// person gave it and a dissolved one stay.
    public mutating func sort(_ found: [(session: String, group: String)]) {
        placed = [:]
        groups = groups.filter {
            $0.value.color != nil || $0.value.dissolved == true || Self.key($0.value.name) != $0.key
                || $0.value.pinned == true || $0.value.parent != nil
        }
        for (session, group) in found { placeByHaiku(session, in: group) }
        sortedBy = Self.haikuRules
    }

    /// Haiku's placements by older rules let go, to be made again by the
    /// rules of now; the person's stay. Whether any went.
    @discardableResult
    public mutating func forgetOldHaikuPlacements() -> Bool {
        let old = placed.filter { $0.value.by == .haiku && ($0.value.rules ?? 1) < Self.haikuRules }.keys
        for session in old { placed[session] = nil }
        return !old.isEmpty
    }

    /// Dissolved: its sessions are in no group of it any more, and it does
    /// not gather any by itself again.
    public mutating func dissolve(_ key: String, name: String) {
        groups[key, default: Group(name: name)].dissolved = true
        groups[key]?.pinned = nil
        for (session, placement) in placed where placement.group == key {
            placed[session] = nil
        }
        // Its parts stand on their own.
        for (part, group) in groups where group.parent == key { groups[part]?.parent = nil }
    }
}

/// Where a file belongs, for the groups: the project it is part of.
public enum WorkPlace {
    public struct Place: Equatable, Sendable {
        /// The folder the place is.
        public let path: String
        /// What the place is called: its folder's name.
        public let name: String
    }

    /// Folders whose files say nothing of the work: the system's, temporary
    /// ones, and Claude's own records.
    static let ignored = ["/tmp/", "/private/", "/var/", "/dev/", "/usr/", "/opt/", "/System/", "/Applications/",
                          "/Library/", "/bin/", "/sbin/", "/etc/", "/Volumes/"]
    static let ignoredInHome = ["Library/", ".claude/projects/", ".Trash/", ".udeck/", ".cache/", ".local/", ".npm/"]

    /// The place of `path`, a file or a folder:
    /// - in a git repository of its own — not the one the session runs in
    ///   (`.workspace-sources/<owner>/<repo>`, a clone beside it) — that
    ///   repository;
    /// - else, under the session's repository (or folder) or the home
    ///   folder, the second folder down from there — `architecture/warren` —
    ///   leading hidden folders not counted; a file one folder down, that
    ///   folder;
    /// - none in Claude's or Codex's own folders (`.claude*`, `.codex`).
    ///
    /// `project` is what a repository is called where it came from: its
    /// origin's name, so that a worktree or a copy in a temporary folder is
    /// the project, not a branch or a name of the moment (12-03: groups
    /// «Linux» and «Yandex-cloud», two branches of Warren).
    public static func of(_ path: String, folder: String, home: String,
                          isDirectory: (String) -> Bool, gitRoot: (String) -> String?,
                          project: (String) -> String? = { _ in nil }) -> Place?
    {
        let path = (path as NSString).standardizingPath
        // Claude's and Codex's own folders — skills, plans, memory — say what
        // tool the work uses, not what it is about (Q276 «1»: «папки планов и
        // скилов не в счёт»), wherever they are.
        guard !path.split(separator: "/").contains(where: { $0.hasPrefix(".claude") || $0 == ".codex" }) else {
            return nil
        }
        let folder = (folder as NSString).standardizingPath
        let home = (home as NSString).standardizingPath
        if let root = gitRoot(isDirectory(path) ? path : (path as NSString).deletingLastPathComponent), root != home,
           root != gitRoot(folder) ?? folder, let name = project(root) {
            return Place(path: root, name: name)
        }
        let inHome = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : nil
        let inFolder = path.hasPrefix(folder + "/")
        guard path.hasPrefix("/"), inFolder || inHome != nil || !ignored.contains(where: { path.hasPrefix($0) })
        else { return nil }
        if let inHome, !inFolder, ignoredInHome.contains(where: { inHome.hasPrefix($0) }) { return nil }
        let directory = isDirectory(path) ? path : (path as NSString).deletingLastPathComponent
        let own = gitRoot(folder) ?? folder
        var hidden: String?
        if let root = gitRoot(directory), root != own, root != home {
            let name = (root as NSString).lastPathComponent
            // A hidden one — ~/.claude kept in git — is no project: the place
            // is inside it (11-29: a group «.claude» said nothing).
            guard name.hasPrefix(".") else { return Place(path: root, name: name) }
            hidden = root
        }
        let base: String
        if let hidden {
            base = hidden
        } else if directory == own || directory.hasPrefix(own + "/") {
            base = own
        } else if inHome != nil {
            base = home
        } else {
            return nil
        }
        guard directory.count > base.count else { return nil }
        let parts = directory.dropFirst(base.count + 1).split(separator: "/").map(String.init)
        let shown = parts.drop { $0.hasPrefix(".") }
        let skipped = parts.count - shown.count
        guard let first = shown.first else { return nil }
        let taken = shown.count >= 2 ? 2 : 1
        let name = taken == 2 ? shown[shown.startIndex + 1] : first
        return Place(path: base + "/" + parts.prefix(skipped + taken).joined(separator: "/"), name: name)
    }

    /// The paths in one line of a tool call — a file's path, a command's
    /// arguments — as absolute paths.
    public static func paths(in line: String, home: String) -> [String] {
        var found: [String] = []
        for word in line.split(whereSeparator: { " \t\"'`;|&<>()=,".contains($0) }) {
            var word = String(word)
            if word.hasPrefix("~/") { word = home + word.dropFirst(1) }
            guard word.hasPrefix("/"), word.count > 1, !found.contains(word) else { continue }
            found.append(word)
        }
        return found
    }

    /// How much a call says about where the work is: a change more than a
    /// look.
    public static func weight(of tool: String) -> Int {
        switch tool {
        case "Edit", "Write", "MultiEdit", "NotebookEdit": 3
        case "Read", "Grep", "Glob", "Bash", "LS": 1
        default: 0
        }
    }
}

/// What a session's tool calls touched, place by place: kept as the feed
/// grows, so that a long session is not read again for every frame.
public struct GroupTally: Sendable {
    public var counted = 0
    public var weights: [String: Int] = [:]
    public var names: [String: String] = [:]
    public var paths: [String: Set<String>] = [:]
    public var last: [String: Int] = [:]

    public init() {}

    /// The calls among `items` since it was last brought up to date.
    mutating func count(_ items: [FeedItem], folder: String, home: String, finder: PlaceFinder, key: (String) -> String) {
        for index in counted..<items.count {
            guard case .tool(_, let name, let summary, _) = items[index] else { continue }
            let weight = WorkPlace.weight(of: name)
            guard weight > 0 else { continue }
            var seen: Set<String> = []
            for path in WorkPlace.paths(in: summary, home: home) {
                guard let place = WorkPlace.of(path, folder: folder, home: home,
                                               isDirectory: finder.isDirectory, gitRoot: finder.gitRoot, project: finder.project)
                else { continue }
                let key = key(place.name)
                guard seen.insert(key).inserted else { continue }
                weights[key, default: 0] += weight
                names[key] = names[key] ?? place.name
                paths[key, default: []].insert(place.path)
                last[key] = index
            }
        }
        counted = items.count
    }

    /// The place most worked on — at least two lookups or a change — or nil.
    public func top(skipping dissolved: (String) -> Bool) -> String? {
        weights.filter { $0.value >= 2 && !dissolved($0.key) }
            .max { ($0.value, last[$0.key] ?? 0) < ($1.value, last[$1.key] ?? 0) }?.key
    }
}

/// Finds git repositories and folders, remembering what it found.
public final class PlaceFinder {
    private var roots: [String: String?] = [:]
    private var directories: [String: Bool] = [:]
    private var projects: [String: String?] = [:]

    public init() {}

    public func isDirectory(_ path: String) -> Bool {
        if let known = directories[path] { return known }
        var directory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &directory)
        let answer = exists && directory.boolValue
        directories[path] = answer
        return answer
    }

    /// The name of the repository `root` is a checkout of, by its origin; nil without one.
    public func project(_ root: String) -> String? {
        if let known = projects[root] { return known }
        var store = root + "/.git"
        // A worktree's `.git` is a file that says where the repository is.
        if !isDirectory(store), let text = try? String(contentsOfFile: store, encoding: .utf8), text.hasPrefix("gitdir: ") {
            let path = text.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
            store = path.range(of: "/worktrees/", options: .backwards).map { String(path[..<$0.lowerBound]) } ?? path
        }
        let config = (try? String(contentsOfFile: store + "/config", encoding: .utf8)) ?? ""
        let origin = config.range(of: #"[remote "origin"]"#).map { config[$0.upperBound...].prefix { $0 != "[" } }
        let url = origin?.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix("url") }
        let name = url?.split(whereSeparator: { "/:".contains($0) }).last.map { $0.hasSuffix(".git") ? String($0.dropLast(4)) : String($0) }
        projects[root] = name
        return name
    }

    /// The nearest folder at or above `directory` with a `.git`.
    public func gitRoot(_ directory: String) -> String? {
        if let known = roots[directory] { return known }
        var found: String?
        if FileManager.default.fileExists(atPath: directory + "/.git") {
            found = directory
        } else {
            let parent = (directory as NSString).deletingLastPathComponent
            found = parent == directory || parent.isEmpty ? nil : gitRoot(parent)
        }
        roots[directory] = found
        return found
    }
}

extension AgentsApp {
    var groupsAutoEnabled: Bool { settings.bool("groups_auto", true) }
    var groupsHaikuEnabled: Bool { settings.bool("groups_haiku", true) }
    var groupsPlusShown: Bool { settings.bool("groups_plus", true) }

    /// The tally of `conversation`'s calls, brought up to date.
    func groupTally(_ conversation: Conversation) -> GroupTally {
        let items = conversation.first.items
        var tally = groupTallies[conversation.id] ?? GroupTally()
        if items.count < tally.counted { tally = GroupTally() }
        guard items.count > tally.counted else { return tally }
        tally.count(items, folder: conversation.folder.path, home: home.path, finder: placeFinder, key: sessionGroups.key(named:))
        groupTallies[conversation.id] = tally
        return tally
    }

    /// The group `conversation` is in, and whether Haiku put it there.
    func group(of conversation: Conversation) -> (key: String, byHaiku: Bool)? {
        let key = conversation.first.nameKey
        if let key, let pending = groupPending.removeValue(forKey: conversation.id) {
            switch pending.by {
            case .person: sessionGroups.place(key, in: pending.key, name: pending.name)
            case .haiku: sessionGroups.placeByHaiku(key, in: pending.name)
            }
            sessionGroups.save(home: home)
        }
        if let pending = groupPending[conversation.id] { return (pending.key, false) }
        if let key, let placement = sessionGroups.placed[key] {
            switch placement.by {
            case .person:
                return placement.group.map { ($0, false) }
            case .haiku:
                if groupsHaikuEnabled, let group = placement.group, !sessionGroups.isDissolved(group) {
                    return (group, true)
                }
            }
        }
        guard groupsAutoEnabled else { return nil }
        return groupTally(conversation).top(skipping: sessionGroups.isDissolved).map { ($0, false) }
    }

    /// The name shown for the group `key`.
    func groupName(_ key: String) -> String {
        let found = conversations.lazy.compactMap { self.groupTallies[$0.id]?.names[key] }.first
        return sessionGroups.name(key, found: found)
    }

    /// The open sessions by group, groups in the order their first session
    /// comes; the ones in none last, under `nil`.
    func groupedConversations() -> [(key: String?, byHaiku: Bool, conversations: [Conversation])] {
        var order: [String?] = []
        var members: [String?: [Conversation]] = [:]
        var haiku: Set<String> = []
        for conversation in conversations {
            let found = group(of: conversation)
            if let found, found.byHaiku { haiku.insert(found.key) }
            if members[found?.key] == nil { order.append(found?.key) }
            members[found?.key, default: []].append(conversation)
        }
        if let kept = sessionGroups.order {
            let rank = Dictionary(kept.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            let first = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            order.sort { one, other in
                let a = one.flatMap { rank[$0] } ?? Int.max
                let b = other.flatMap { rank[$0] } ?? Int.max
                return a != b ? a < b : (first[one] ?? 0) < (first[other] ?? 0)
            }
        }
        if let none = order.firstIndex(where: { $0 == nil }) { order.append(order.remove(at: none)) }
        return order.map { key in (key, key.map { haiku.contains($0) } ?? false, members[key] ?? []) }
    }

    /// The groups as Haiku is shown them when it places `conversation`: the
    /// ones with open chats, each with up to four of them — what it is about —
    /// and the one it is in. A group kept with no open chat is left out: an
    /// old one named as a repository («marketplace-assistant») drew its chat
    /// from the helpers it is in now, 3 times of 3 (12-06, real Haiku).
    func groupSketches(besides conversation: Conversation) -> [GroupSketch] {
        let current = group(of: conversation)?.key
        // A part is shown by its path, «uDeck › Agents», right after its group (Q290 «1»).
        let sketches = groupedConversations().compactMap { entry -> (key: String, sketch: GroupSketch)? in
            guard let key = entry.key else { return nil }
            let chats = entry.conversations.filter { $0.id != conversation.id }.map(\.title)
            guard !chats.isEmpty || key == current else { return nil }
            return (key, GroupSketch(name: groupPath(key), chats: Array(chats.prefix(4))))
        }
        let tops = sketches.filter { !isPart($0.key) }
        return tops.flatMap { top in
            [top.sketch] + sketches.filter { sessionGroups.groups[$0.key]?.parent == top.key }.map(\.sketch)
        } + sketches.filter { part in
            isPart(part.key) && !tops.contains { top in sessionGroups.groups[part.key]?.parent == top.key }
        }.map(\.sketch)
    }

    /// Every group a session can be moved to: the ones shown now, then the
    /// ones kept and not dissolved.
    func movableGroups() -> [String] {
        var keys = groupedConversations().compactMap(\.key)
        for key in sessionGroups.groups.keys.sorted() where !keys.contains(key) && !sessionGroups.isDissolved(key) {
            keys.append(key)
        }
        return keys
    }

    // MARK: - What the person does

    /// Puts `conversation` in `key` (nil: in none), as the person chose.
    func move(_ conversation: Conversation, to key: String?, name: String? = nil) {
        if let sessionKey = conversation.first.nameKey {
            sessionGroups.place(sessionKey, in: key, name: name ?? key.map(groupName))
            sessionGroups.save(home: home)
        } else if let key {
            groupPending[conversation.id] = (key, name ?? groupName(key), .person)
        }
    }

    /// `grp:new:<key>`, `grp:rename:<key>`, `grp:color:<key>:<colour>`,
    /// `grp:dissolve:<key>`, `grp:move:<session>:<key>` (`-`: none),
    /// `grp:movenew:<session>`.
    func pressGroup(_ id: String) {
        let rest = String(id.dropFirst(4))
        if rest.hasPrefix("new:") {
            let key = String(rest.dropFirst(4))
            let name = groupName(key)
            let folder = conversations.last { group(of: $0)?.key == key }?.folder ?? home
            // Claude's, or Codex's when new chats start with a model of Codex (Q287 «1»).
            Task { await newConversation(in: folder, provider: newChats.provider ?? .claude, group: (key, name, .person)) }
        } else if rest.hasPrefix("rename:") {
            let key = String(rest.dropFirst(7))
            guard let conversation = selected else { return }
            conversation.fill = ("group-" + UUID().uuidString, "/rename-group " + groupName(key) + " -> ")
        } else if rest.hasPrefix("color:") {
            let parts = rest.dropFirst(6).split(separator: ":").map(String.init)
            guard parts.count >= 2, let color = parts.last, SessionGroups.colors.contains(color) else { return }
            let key = parts.dropLast().joined(separator: ":")
            let name = groupName(key)
            sessionGroups.groups[key, default: SessionGroups.Group(name: name)].color = color
            sessionGroups.save(home: home)
        } else if rest.hasPrefix("dissolve:") {
            let key = String(rest.dropFirst(9))
            sessionGroups.dissolve(key, name: groupName(key))
            groupPending = groupPending.filter { $0.value.key != key }
            sessionGroups.save(home: home)
        } else if rest.hasPrefix("move:") {
            let parts = rest.dropFirst(5).split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let uuid = UUID(uuidString: parts[0]),
                  let conversation = conversations.first(where: { $0.id == uuid }) else { return }
            move(conversation, to: parts[1] == "-" ? nil : parts[1])
        } else if rest.hasPrefix("pin:") || rest.hasPrefix("unpin:") {
            // Pinned on top, or no longer (Q288 «1»).
            let on = rest.hasPrefix("pin:")
            let key = String(rest.dropFirst(on ? 4 : 6))
            sessionGroups.pin(key, on, name: groupName(key))
            sessionGroups.save(home: home)
        } else if rest.hasPrefix("nest:") {
            // `grp:nest:<key>|<group>`: a part of that group (Q289 «1»).
            let parts = rest.dropFirst(5).components(separatedBy: "|")
            guard parts.count == 2 else { return }
            if sessionGroups.nest(parts[0], in: parts[1], name: groupName(parts[0])) {
                sessionGroups.groups[parts[0]]?.pinned = nil
                sessionGroups.save(home: home)
            }
        } else if rest.hasPrefix("unnest:") {
            let key = String(rest.dropFirst(7))
            sessionGroups.nest(key, in: nil, name: groupName(key))
            sessionGroups.save(home: home)
        } else if rest.hasPrefix("pinchat:") || rest.hasPrefix("unpinchat:") {
            // A chat pinned on top of its group, or no longer (Q288 «1»).
            let on = rest.hasPrefix("pinchat:")
            guard let uuid = UUID(uuidString: String(rest.dropFirst(on ? 8 : 10))),
                  let key = conversations.first(where: { $0.id == uuid })?.first.nameKey else { return }
            sessionGroups.pinChat(key, on)
            sessionGroups.save(home: home)
        } else if rest.hasPrefix("movenew:") {
            guard let uuid = UUID(uuidString: String(rest.dropFirst(8))),
                  let conversation = conversations.first(where: { $0.id == uuid }) else { return }
            show(uuid)
            conversation.fill = ("group-" + UUID().uuidString, "/move-to ")
        }
    }

    /// An option of the session menu dropped on a group's heading (uDeck
    /// 0.9.37's `drop`): `group` is the heading's name.
    func dropped(option: String, onto group: String) {
        guard option.hasPrefix("s:"), let uuid = UUID(uuidString: String(option.dropFirst(2))),
              let conversation = conversations.first(where: { $0.id == uuid }) else { return }
        if group == noGroupName {
            move(conversation, to: nil)
            return
        }
        guard let key = groupedConversations().compactMap(\.key).first(where: { groupPath($0) == group })
            ?? movableGroups().first(where: { groupPath($0) == group }) else { return }
        move(conversation, to: key)
    }

    /// A group heading dragged onto another (uDeck's `move`, after 0.9.38):
    /// `group` goes before `before`, both by the names shown.
    func movedGroup(_ group: String, before: String) {
        let shown = groupedConversations().compactMap(\.key)
        guard let moved = shown.first(where: { groupPath($0) == group }),
              let target = shown.first(where: { groupPath($0) == before }) else { return }
        sessionGroups.move(moved, before: target, shown: shown)
        sessionGroups.save(home: home)
    }

    var noGroupName: String { t("Без группы", "No group") }

    /// `/move-to <group>` — the session shown goes to that group, a new one
    /// if there is none of that name; `/move-to` alone takes it out of its
    /// group. `/rename-group <name> -> <new name>`. False for anything else.
    func groupCommandFromTheField(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower == "/move-to" || lower.hasPrefix("/move-to ") {
            guard let conversation = selected else { return true }
            let name = trimmed.dropFirst("/move-to".count).trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                move(conversation, to: nil)
                conversation.current.note("group-out")
            } else {
                move(conversation, to: sessionGroups.key(named: name), name: name)
                conversation.current.note("group-in:" + name)
            }
            return true
        }
        if lower == "/rename-group" || lower.hasPrefix("/rename-group ") {
            let rest = trimmed.dropFirst("/rename-group".count)
            let parts = rest.components(separatedBy: "->").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
                selected?.current.note("group-rename-how")
                return true
            }
            let key = movableGroups().first { groupName($0).lowercased() == parts[0].lowercased() }
                ?? sessionGroups.key(named: parts[0])
            sessionGroups.groups[key, default: SessionGroups.Group(name: parts[1])].name = parts[1]
            sessionGroups.save(home: home)
            selected?.current.note("group-renamed:" + parts[1])
            return true
        }
        return false
    }

    // MARK: - The menu

    /// The open sessions' options in their groups, and the groups' headings;
    /// nil while no session is in any group — the menu stays as it was.
    func groupedMenu(option: (Conversation) -> [String: JSONValue]) -> (options: [JSONValue], groups: [JSONValue])? {
        let grouped = groupedConversations()
        guard grouped.contains(where: { $0.key != nil }) else { return nil }
        let movable = movableGroups()
        var options: [JSONValue] = []
        var headings: [JSONValue] = []
        for (key, byHaiku, members) in grouped.prefix(32) {
            // A part by its path: «uDeck › Agents» (Q289 «1»).
            let name = key.map(groupPath) ?? noGroupName
            for conversation in members {
                var fields = option(conversation)
                fields["group"] = .string(name)
                fields["actions"] = .array(moveActions(conversation, from: key, movable: movable))
                options.append(.object(fields))
            }
            guard let key else {
                headings.append(["name": .string(name), "count": true, "drop": true])
                continue
            }
            var heading: [String: JSONValue] = [
                "name": .string(name), "badge": .string(SessionGroups.badge(groupName(key))),
                "color": .string(sessionGroups.color(key)), "count": true, "drop": true,
                "actions": .array(groupActions(key, name: name)),
            ]
            if byHaiku {
                heading["mark"] = "✦ Haiku"
                // Said on hover (uDeck after 0.9.39; the operator, 11-30, Q243 «3»).
                heading["markNote"] = .string(t("Haiku сам отнёс сюда эти чаты по смыслу разговора. Если ошибся, перетащи чат на другую группу",
                                                "Haiku put these chats here by what they are about. If it got one wrong, drag it onto another group"))
            }
            if groupsPlusShown {
                heading["button"] = ["id": .string("grp:new:" + key), "label": "＋",
                                     "note": .string(t("Новый чат в «\(name)»", "New chat in «\(name)»"))]
            }
            headings.append(.object(heading))
        }
        return (options, headings)
    }

    /// «Перенести в…»: the other groups, out of this one, a new one.
    func moveActions(_ conversation: Conversation, from key: String?, movable: [String]) -> [JSONValue] {
        let menu = t("Перенести в…", "Move to…")
        var actions: [JSONValue] = movable.filter { $0 != key }.prefix(13).map { other in
            ["id": .string("grp:move:\(conversation.id.uuidString):" + other), "text": .string(groupPath(other)),
             "group": .string(menu)]
        }
        if key != nil {
            actions.append(["id": .string("grp:move:\(conversation.id.uuidString):-"), "text": .string(noGroupName),
                            "group": .string(menu)])
        }
        actions.append(["id": .string("grp:movenew:" + conversation.id.uuidString),
                        "text": .string(t("Новая группа…", "New group…")), "group": .string(menu)])
        return actions
    }

    /// A group's name with its group's before it, for a part: «uDeck › Agents».
    func groupPath(_ key: String) -> String {
        guard let parent = sessionGroups.groups[key]?.parent, sessionGroups.groups[parent] != nil else { return groupName(key) }
        return groupName(parent) + " › " + groupName(key)
    }

    /// Whether `key` is a part of another group (Q289 «1»).
    func isPart(_ key: String?) -> Bool {
        guard let key, let parent = sessionGroups.groups[key]?.parent else { return false }
        return sessionGroups.groups[parent] != nil
    }

    /// A heading's right-click menu on the side (Q288 «1», Q289 «1»):
    /// pinned or not, put in another group or taken out of it, then what
    /// every group's has.
    func sideGroupActions(_ key: String) -> [JSONValue] {
        var actions: [JSONValue] = []
        let part = isPart(key)
        if !part {
            let pinned = sessionGroups.groups[key]?.pinned == true
            actions.append(["id": .string((pinned ? "grp:unpin:" : "grp:pin:") + key),
                            "text": .string(pinned ? t("Открепить", "Unpin") : t("Закрепить наверху", "Pin on top"))])
        }
        if let parent = sessionGroups.groups[key]?.parent, part {
            actions.append(["id": .string("grp:unnest:" + key),
                            "text": .string(t("Вынуть из «\(groupName(parent))»", "Take out of «\(groupName(parent))»"))])
        } else if !sessionGroups.groups.values.contains(where: { $0.parent == key }) {
            // One level: a group with parts of its own goes in no other.
            let into = t("Вложить в…", "Put into…")
            for other in movableGroups() where other != key && !isPart(other) {
                actions.append(["id": .string("grp:nest:" + key + "|" + other), "text": .string(groupName(other)),
                                "group": .string(into)])
            }
        }
        return actions + groupActions(key, name: groupName(key))
    }

    /// A group heading's right-click menu.
    func groupActions(_ key: String, name: String) -> [JSONValue] {
        let colorMenu = t("Цвет", "Colour")
        let current = sessionGroups.color(key)
        var actions: [JSONValue] = [
            ["id": .string("grp:new:" + key), "text": .string(t("Новый чат здесь", "New chat here"))],
            ["id": .string("grp:rename:" + key), "text": .string(t("Переименовать…", "Rename…"))],
        ]
        for color in SessionGroups.colors {
            let word = colorWord(color)
            actions.append(["id": .string("grp:color:\(key):\(color)"),
                            "text": .string(color == current ? "✓ " + word : word), "group": .string(colorMenu)])
        }
        actions.append(["id": .string("grp:dissolve:" + key), "text": .string(t("Распустить группу", "Dissolve the group")),
                        "tone": "crit"])
        return actions
    }

    func colorWord(_ color: String) -> String {
        switch color {
        case "blue": t("Синий", "Blue")
        case "green": t("Зелёный", "Green")
        case "orange": t("Оранжевый", "Orange")
        case "red": t("Красный", "Red")
        case "purple": t("Фиолетовый", "Purple")
        case "pink": t("Розовый", "Pink")
        case "teal": t("Бирюзовый", "Teal")
        case "brown": t("Коричневый", "Brown")
        default: t("Серый", "Gray")
        }
    }

    /// For the settings' «Группы» sample: each group shown now with the
    /// places it gathers from.
    func groupsSummary() -> [(name: String, color: String, places: [String], count: Int, byHaiku: Bool)] {
        groupedConversations().compactMap { key, byHaiku, members in
            guard let key else { return nil }
            let homePath = home.path
            var places: Set<String> = []
            for conversation in members {
                for path in groupTally(conversation).paths[key] ?? [] {
                    places.insert(path.hasPrefix(homePath + "/") ? "~" + path.dropFirst(homePath.count) : path)
                }
            }
            return (groupName(key), sessionGroups.color(key), places.sorted(), members.count, byHaiku)
        }
    }
}
