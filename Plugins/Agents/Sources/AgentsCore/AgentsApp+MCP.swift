import CoreGraphics
import Darwin
import Foundation
import UDeckAgents

/// The socket uDeck's MCP servers ask Agents over (Q253): a line in — the
/// tool and its arguments, the processes above the server and the chat's id
/// when it was given one — and a line back with the text, and `isError` when
/// Agents refused. The same user only, as a keeper's.
final class UDeckMCPListener: @unchecked Sendable {
    let path: String
    private var listener: Int32 = -1
    private var source: DispatchSourceRead?
    private let queue = DispatchQueue(label: "udeck-mcp")
    private let answer: @Sendable (String, JSONValue, [Int32], String?) async -> UDeckMCP.Reply
    /// The socket's file as this listener bound it, by its inode; 0 while it
    /// holds none. Another process that binds the path takes the name away —
    /// a second Agents, a check that runs the plugin — and the chats' servers
    /// then reach nothing: 12-07 one did at 01:23 and ended, and every chat's
    /// `call`, `here` and `chats` were refused for hours.
    private var bound: ino_t = 0
    private var watch: DispatchSourceTimer?
    /// Said when the listener took the name (again), and when another holds it.
    var said: (@Sendable (String) -> Void)?

    init(path: String, answer: @escaping @Sendable (String, JSONValue, [Int32], String?) async -> UDeckMCP.Reply) {
        self.path = path
        self.answer = answer
    }

    /// Listens at `path` — at once, or as soon as nobody else does: a live
    /// listener's socket is never taken, and every 10 s the name is looked at
    /// and taken back when it was taken or is gone with nobody behind it.
    func start() throws {
        // On a Mac Agents never ran on, its folder is not there yet: the socket
        // could not be bound, and the chats had no server of uDeck's — no
        // status line, no tools — until Agents was started again (lab 47034690018).
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try queue.sync { try claimHere() }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 10, repeating: 10)
        timer.setEventHandler { [self] in try? claimHere() }
        timer.resume()
        watch = timer
    }

    /// Whether this listener has the name now.
    var isListening: Bool { queue.sync { listener >= 0 && Self.inode(of: path) == bound } }

    /// Takes the name when it is free: not this listener's, and nobody
    /// listening behind it. What the 10 s watch does, at once.
    func claim() { queue.sync { try? claimHere() } }

    private func claimHere() throws {
        if listener >= 0, Self.inode(of: path) == bound { return }
        if FileManager.default.fileExists(atPath: path), Self.listens(at: path) {
            if bound != 0 || listener < 0 { said?("mcp: another Agents listens at \(path) — waiting for it to go") }
            bound = 0
            return
        }
        source?.cancel()
        source = nil
        if listener >= 0 { close(listener) }
        listener = -1
        let again = bound != 0
        try bindHere()
        said?(again ? "mcp: the socket's name was taken or gone — listening at \(path) again" : "mcp: listening at \(path)")
    }

    private func bindHere() throws {
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Keeper.Failure("socket: \(errno)") }
        guard var address = Self.address(path) else {
            close(fd)
            throw Keeper.Failure("socket path too long")
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else {
            close(fd)
            throw Keeper.Failure("bind: \(errno)")
        }
        chmod(path, 0o600)
        guard listen(fd, 8) == 0 else {
            close(fd)
            throw Keeper.Failure("listen: \(errno)")
        }
        listener = fd
        self.bound = Self.inode(of: path)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [self] in accept() }
        source.resume()
        self.source = source
    }

    func stop() {
        queue.sync {
            watch?.cancel()
            watch = nil
            source?.cancel()
            source = nil
            if listener >= 0 { close(listener) }
            listener = -1
            // Only its own name: a listener that took it over meanwhile keeps it.
            if bound != 0, Self.inode(of: path) == bound { unlink(path) }
            bound = 0
        }
    }

    /// Ends as a killed process does: the socket closed, its file left behind
    /// (for the tests of a name taken and abandoned).
    func abandon() {
        queue.sync {
            watch?.cancel()
            watch = nil
            source?.cancel()
            source = nil
            if listener >= 0 { close(listener) }
            listener = -1
            bound = 0
        }
    }

    /// The inode of the file at `path`; 0 when there is none.
    static func inode(of path: String) -> ino_t {
        var info = stat()
        return stat(path, &info) == 0 ? info.st_ino : 0
    }

    /// Whether something listens at `path`: a connection is taken.
    static func listens(at path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var address = address(path) else {
            if fd >= 0 { close(fd) }
            return false
        }
        defer { close(fd) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }

    private static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in bytes.enumerated() { raw[index] = byte }
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    private func accept() {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else { return }
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            close(fd)
            return
        }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var limit = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while !received.contains(10), received.count < 262_144 {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { break }
            received.append(contentsOf: buffer[0..<count])
        }
        guard let end = received.firstIndex(of: 10),
              let request = JSONValue.line(Substring(decoding: received[..<end], as: UTF8.self)),
              let tool = request["tool"]?.string else {
            close(fd)
            return
        }
        let callers = (request["callers"]?.array ?? []).compactMap { $0.int.map(Int32.init) }
        let chat = request["chat"]?.string
        let arguments = request["arguments"] ?? .object([:])
        let answer = answer
        Task {
            let said = await answer(tool, arguments, callers, chat)
            var reply: [String: JSONValue] = ["text": .string(said.text)]
            if said.isError { reply["isError"] = true }
            let out = Array(((try? JSONValue.object(reply).encodedLine()) ?? "{}").utf8) + [10]
            _ = out.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            close(fd)
        }
    }
}

extension AgentsApp {
    /// Whether every session gets uDeck's MCP server (setting `udeck_mcp`,
    /// on until switched off).
    var udeckMCPEnabled: Bool { settings.bool("udeck_mcp", true) }

    static func mcpSocket(home: URL) -> String { home.appendingPathComponent(".udeck/agents/udeck.sock").path }

    /// Listens for uDeck's MCP servers — by the plugin's process, not by the
    /// tests' apps, which have none.
    public func startMCP() {
        guard mcpListener == nil else { return }
        let listener = UDeckMCPListener(path: Self.mcpSocket(home: home)) { [weak self] tool, arguments, callers, chat in
            await MainActor.run { self?.mcpReply(tool, arguments: arguments, callers: callers, chat: chat) ?? "" }
        }
        let log = log
        listener.said = { log.say($0) }
        do {
            try listener.start()
            mcpListener = listener
        } catch {
            log.say("mcp: could not listen: \(error)")
        }
    }

    /// The `--mcp-config` a session's `claude` is given: uDeck's server, this
    /// plugin's own binary in its `mcp` role — with `status` when the person
    /// has not switched it off.
    nonisolated static func mcpConfig(executable: URL, socket: String, status: Bool = false, fresh: Bool = false,
                                      call: Bool = false) -> String {
        let args: [JSONValue] = ["mcp", "--socket", .string(socket)] + (status ? ["--status"] : []) + (fresh ? ["--fresh"] : [])
            + (call ? ["--call"] : [])
        let config: JSONValue = ["mcpServers": ["udeck": [
            "type": "stdio", "command": .string(executable.path), "args": .array(args),
        ]]]
        return (try? config.encodedLine()) ?? "{}"
    }

    /// What `claude` runs without asking, besides the person's own rules:
    /// `status`, which only changes how its chat is shown, and `offer_fresh`,
    /// which asks the person.
    nonisolated static func claudeAllowed(status: Bool, fresh: Bool = false, call: Bool = false) -> [String] {
        let tools = (status ? ["mcp__udeck__status"] : []) + (fresh ? ["mcp__udeck__offer_fresh"] : [])
            + (call ? ["mcp__udeck__call"] : [])
        return tools.isEmpty ? [] : ["--allowedTools", tools.joined(separator: ",")]
    }

    /// A Codex thread's `config`: uDeck's server, the plugin's own binary in
    /// its `mcp` role, told which chat it serves — Codex starts its MCP
    /// servers per thread, from the config the thread is started or resumed
    /// with (measured 12-01, codex 0.160).
    /// With `status`, the tool is run without asking: its `approval_mode`
    /// `approve` — honest where `readOnlyHint` would not be, as it changes how
    /// the chat is shown (measured 12-01: without it Codex asks each time).
    nonisolated static func codexMCPConfig(executable: URL, socket: String, chat: UUID, status: Bool = false,
                                           fresh: Bool = false, call: Bool = false) -> JSONValue {
        var server: [String: JSONValue] = [
            "command": .string(executable.path),
            "args": .array(["mcp", "--socket", .string(socket), "--chat", .string(chat.uuidString)] + (status ? ["--status"] : [])
                            + (fresh ? ["--fresh"] : []) + (call ? ["--call"] : [])),
        ]
        let approved = (status ? ["status"] : []) + (fresh ? ["offer_fresh"] : []) + (call ? ["call"] : [])
        if !approved.isEmpty {
            server["tools"] = .object(Dictionary(uniqueKeysWithValues: approved.map { ($0, ["approval_mode": "approve"]) }))
        }
        return ["mcp_servers": ["udeck": .object(server)]]
    }

    /// The chat the server serves: the one with its id when it was given one,
    /// else the one whose `claude` or `codex app-server` started it — one of
    /// `callers`.
    func conversation(chat: String? = nil, started callers: [Int32]) -> Conversation? {
        if let chat, let id = UUID(uuidString: chat), let found = conversations.first(where: { $0.id == id }) {
            return found
        }
        return conversations.first { conversation in
            [conversation.claude?.processIdentifier, conversation.codex?.processIdentifier]
                .contains { $0.map(callers.contains) == true }
        }
    }

    /// A tool's text, for the chat with the id `chat`, or whose CLI is among `callers`.
    func mcpAnswer(_ tool: String, callers: [Int32], chat: String? = nil, now: Date = Date()) -> String {
        mcpReply(tool, callers: callers, chat: chat, now: now).text
    }

    /// A tool's reply, for the chat with the id `chat`, or whose CLI is
    /// among `callers`: the model acts for its own chat only.
    func mcpReply(_ tool: String, arguments: JSONValue = .object([:]), callers: [Int32], chat: String? = nil,
                  now: Date = Date()) -> UDeckMCP.Reply {
        guard let conversation = conversation(chat: chat, started: callers) else {
            return UDeckMCP.Reply(t("Этот чат не найден в uDeck: возможно, он запущен не из Agents.",
                                    "This chat is not one uDeck's Agents runs: it may have been started elsewhere."),
                                  isError: true)
        }
        noteStates(now: now)
        switch tool {
        case "here": return UDeckMCP.Reply(hereText(conversation, now: now))
        case "chats": return UDeckMCP.Reply(chatsText(besides: conversation, now: now))
        case "status": return setStatus(arguments, of: conversation, now: now)
        case "offer_fresh": return offerFresh(arguments, of: conversation)
        case "call": return callPerson(arguments, of: conversation, now: now)
        case "nudge": return nudge(conversation, now: now)
        default: return UDeckMCP.Reply(t("Нет такого инструмента: \(tool)", "No tool \(tool)"), isError: true)
        }
    }

    /// `here`: the chat, where it is shown, and the person.
    func hereText(_ conversation: Conversation, now: Date) -> String {
        var lines = [t("Чат «\(conversation.title)»", "Chat «\(conversation.title)»")]
        let codes = AgentsCard.squareCodes(self)
        let group = self.group(of: conversation).map { groupName($0.key) }
        lines.append(t("Группа: ", "Group: ") + (group ?? t("нет", "none"))
                     + (codes[conversation.id].map { t(", буквы на квадрате: ", ", letters on its square: ") + $0 } ?? ""))
        lines.append(t("Состояние: ", "State: ") + stateWords(conversation, now: now))
        let shown = places.filter { $0.value.selection == conversation.id }.values.map { place -> String in
            let kind = switch place.kind {
            case "tab": t("вкладка во всю панель", "a whole tab of the panel")
            case "window": t("своё окно", "a window of its own")
            case "mini": t("мини-окно", "a mini window")
            default: t("карточка на панели", "the panel's card")
            }
            let narrow = place.size.columns <= 4 ? t(", узкая: пиши короткими строками", ", narrow: keep lines short") : ""
            return kind + " \(place.size.columns)×\(place.size.rows)" + t(" клеток", " cells") + narrow
        }
        lines.append(t("Показан: ", "Shown: ")
                     + (shown.isEmpty ? t("сейчас нигде, человек смотрит другой чат", "nowhere now; the person looks at another chat")
                                      : shown.sorted().joined(separator: "; ")))
        if let percent = contextPercent(conversation) { lines.append(t("Контекст: \(percent)%", "Context: \(percent)%")) }
        lines.append(t("Папка: ", "Folder: ") + conversation.folder.path)
        lines.append(t("Человек: ", "The person: ") + personWords())
        return lines.joined(separator: "\n")
    }

    /// `chats`: every other chat, waiting first.
    func chatsText(besides conversation: Conversation, now: Date) -> String {
        let order: [SessionState: Int] = [.waiting: 0, .working: 1, .ready: 2]
        let others = conversations.filter { $0.id != conversation.id }
            .sorted { (order[sessionState($0)] ?? 3) < (order[sessionState($1)] ?? 3) }
        guard !others.isEmpty else { return t("Других чатов в uDeck сейчас нет.", "No other chats in uDeck now.") }
        return others.map { other in
            var line = "• «\(other.title)»"
            if let key = group(of: other)?.key { line += " · " + groupName(key) }
            line += " — " + stateWords(other, now: now) + " · " + other.folder.lastPathComponent
            // What it does this moment, «Сейчас: …», or its last answer's start.
            if let now = AgentsCard.doingNow(other, self) {
                line += "\n  " + now
            } else if let last = AgentsCard.lastLine(other) {
                line += "\n  " + t("последнее: ", "last: ") + last
            }
            return line
        }.joined(separator: "\n")
    }

    /// «ждёт человека: разрешение · 12 мин», «работает 4:12», «готов · 2 ч назад».
    func stateWords(_ conversation: Conversation, now: Date) -> String {
        let since = stateSince[conversation.id]?.at ?? now
        switch sessionState(conversation) {
        case .waiting:
            return t("ждёт человека: ", "waits for the person: ") + waitsFor(conversation).lowercased()
                + " · " + AgentsCard.minutes(now.timeIntervalSince(since), self)
        case .working:
            return t("работает ", "working ") + AgentsCard.clock(now.timeIntervalSince(since))
        case .ready:
            return t("готов · ", "ready · ") + AgentsCard.ago(since, self)
        }
    }

    /// How long since the person last touched the keyboard or mouse.
    func personWords() -> String {
        let anyInput = CGEventType(rawValue: ~0) ?? .null
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        guard idle.isFinite, idle >= 0 else { return t("неизвестно", "unknown") }
        if idle < 60 { return t("у экрана: касался клавиатуры или мыши меньше минуты назад",
                                "at the screen: touched the keyboard or mouse under a minute ago") }
        return t("не трогал клавиатуру и мышь ", "has not touched the keyboard or mouse for ")
            + AgentsCard.minutes(idle, self) + t(" — возможно, не у экрана", " — may be away")
    }
}
