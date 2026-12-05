import Darwin
import Foundation
import UDeckAgents

/// Sessions that go on while Agents itself starts again (11-29, the operator's
/// list: «Claude processes outside Agents», Q236 «1»). Every install of Agents,
/// and uDeck's own updates until 0.9.38, ended every `claude` it ran: a turn
/// under way was cut and nobody picked it up — this very session stood seven
/// hours after one (11-29, 02:03).
///
/// So a `claude` runs under a keeper: the same `agents` binary started as
/// `agents keep`, in a session of its own (`setsid`), so that it outlives the
/// Agents that started it and the helper's stopping it. The keeper holds
/// `claude`'s pipes and a unix socket in `~/.udeck/agents/keep/`; Agents talks
/// to `claude` through it, and a new Agents attaches to it again. What the new
/// one has to be told is kept: `claude`'s init line, its background tasks,
/// the questions it asked and nobody answered, whether a turn is under way and
/// the answer to `initialize` (the models and commands) — the rest of the
/// conversation it reads from the transcript, as for any continued session.
///
/// The person closing a session ends its `claude` as before (end of input);
/// Agents stopping only lets go. A keeper nobody attached to for a day ends
/// its `claude` and itself.
public enum Keeper {
    /// What a keeper says about itself, beside its socket.
    public struct Record: Codable, Equatable, Sendable {
        public var id: String
        public var pid: Int32
        public var claudePid: Int32
        public var folder: String
        public var sessionID: String?
        public var started: Date
        public var version: Int
        /// The folder its `claude` runs from — `CLAUDE_CONFIG_DIR`, empty for
        /// the CLI's own `~/.claude`; none from a keeper of before 12-03.
        public var config: String?
        /// Its `claude` was given uDeck's `call` (12-05): a turn's end is said
        /// when the model calls. None from a keeper of before — its chat
        /// cannot call, and every turn's end is said, as it was.
        public var calls: Bool? = nil
    }

    public static let version = 1

    /// Whether `claude`'s arguments give it uDeck's `call` (12-05).
    static func calls(_ arguments: [String]) -> Bool {
        arguments.contains { $0.contains("mcp__udeck__call") }
    }

    public static func folder(home: URL) -> URL { home.appendingPathComponent(".udeck/agents/keep", isDirectory: true) }
    static func socket(_ folder: URL, _ id: String) -> String { folder.appendingPathComponent(id + ".sock").path }
    static func recordFile(_ folder: URL, _ id: String) -> URL { folder.appendingPathComponent(id + ".json") }

    static func alive(_ pid: Int32) -> Bool { pid > 0 && (kill(pid, 0) == 0 || errno == EPERM) }

    /// Every keeper whose `claude` still runs; the records of the others go.
    public static func records(home: URL) -> [Record] {
        let folder = folder(home: home)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var found: [Record] = []
        for name in names where name.hasSuffix(".json") {
            let file = folder.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: file),
                  let record = try? JSONDecoder().decode(Record.self, from: data) else { continue }
            if alive(record.pid), alive(record.claudePid) {
                found.append(record)
            } else if !alive(record.pid) {
                try? FileManager.default.removeItem(at: file)
                try? FileManager.default.removeItem(atPath: socket(folder, record.id))
            }
        }
        return found.sorted { $0.started < $1.started }
    }

    /// The keeper of the session `sessionID`, if one still runs it.
    public static func live(sessionID: String, home: URL) -> Record? {
        records(home: home).last { $0.sessionID == sessionID }
    }

    /// Ends a keeper and its `claude` (SIGTERM: the keeper ends `claude` first).
    public static func stop(_ record: Record) {
        kill(record.pid, SIGTERM)
    }

    /// Starts `claude` under a new keeper and attaches to it.
    public static func start(keeper: URL, claude: URL, arguments: [String], environment: [String: String],
                             directory: URL, home: URL) async throws -> KeptChannel
    {
        let folder = folder(home: home)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // Short: a unix socket's path is at most 103 bytes.
        let id = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased()
        let argv = [keeper.path, "keep", "--id", id, "--dir", folder.path, "--cwd", directory.path, "--", claude.path]
            + arguments
        let log = folder.appendingPathComponent(id + ".log").path
        let pid = try spawnDetached(argv, environment: environment, directory: directory.path, log: log)
        // Reaped here when it ends while this Agents runs; launchd reaps it
        // after this one is gone.
        let reaper = Thread {
            var status: Int32 = 0
            _ = waitpid(pid, &status, 0)
        }
        reaper.name = "keeper-reaper"
        reaper.start()
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if let data = try? Data(contentsOf: recordFile(folder, id)),
               let record = try? JSONDecoder().decode(Record.self, from: data) {
                return try await KeptChannel.connect(path: socket(folder, id), claudePid: record.claudePid)
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        let said = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        throw Failure("the keeper did not start: " + String(said.suffix(400)))
    }

    public struct Failure: Error, CustomStringConvertible {
        public let description: String
        init(_ description: String) { self.description = description }
    }

    /// `posix_spawn` in a session of its own, input from /dev/null, output to `log`.
    static func spawnDetached(_ argv: [String], environment: [String: String], directory: String, log: String) throws
        -> pid_t
    {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)
        posix_spawn_file_actions_addchdir_np(&actions, directory)
        let cArguments = argv.map { strdup($0) } + [nil]
        let cEnvironment = environment.map { strdup($0.key + "=" + $0.value) } + [nil]
        defer {
            cArguments.forEach { free($0) }
            cEnvironment.forEach { free($0) }
        }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, argv[0], &actions, &attributes, cArguments, cEnvironment)
        guard result == 0 else { throw Failure("could not start the keeper: \(String(cString: strerror(result)))") }
        return pid
    }

    // MARK: - The keeper itself

    /// `agents keep --id <id> --dir <folder> --cwd <folder> -- <claude> <arguments…>`: never returns.
    public static func main(_ arguments: [String]) -> Never {
        signal(SIGPIPE, SIG_IGN)
        signal(SIGHUP, SIG_IGN)
        var options: [String: String] = [:]
        var rest = arguments[...]
        while let first = rest.first, first != "--" {
            rest = rest.dropFirst()
            if first.hasPrefix("--"), let value = rest.first {
                options[String(first.dropFirst(2))] = value
                rest = rest.dropFirst()
            }
        }
        let command = Array(rest.dropFirst())
        guard let id = options["id"], let dir = options["dir"], let executable = command.first else {
            FileHandle.standardError.write(Data("keep: --id, --dir and a command after -- are needed\n".utf8))
            exit(2)
        }
        let cwd = options["cwd"] ?? FileManager.default.currentDirectoryPath
        do {
            let server = try KeeperServer(id: id, folder: URL(fileURLWithPath: dir, isDirectory: true),
                                          executable: executable, arguments: Array(command.dropFirst()),
                                          directory: cwd)
            server.run()
        } catch {
            FileHandle.standardError.write(Data("keep: \(error)\n".utf8))
            exit(1)
        }
        dispatchMain()
    }
}

/// The keeper's state: `claude`, the one client it talks to, and what a new
/// client has to be told.
final class KeeperServer: @unchecked Sendable {
    let id: String
    let folder: URL
    let socketPath: String
    let queue = DispatchQueue(label: "keeper")
    let claude: AgentProcess
    var record: Keeper.Record
    var listener: Int32 = -1
    var listenSource: DispatchSourceRead?
    var client: Int32 = -1
    var clientSource: DispatchSourceRead?
    var clientFramer = LineFramer()
    var attached = false
    var lastClient = Date()
    var exited: AgentProcess.Exit?
    var signals: [DispatchSourceSignal] = []
    var idleTimer: DispatchSourceTimer?

    // What a new client is told.
    var initLine: String?
    var initRequests: Set<String> = []
    var initBody: Any?
    var tasks: [(id: String, line: String)] = []
    var background: String?
    var pending: [(id: String, line: String)] = []
    var turn = false

    /// No client for this long: `claude` is ended, and the keeper with it.
    static let unattendedLimit: TimeInterval = 24 * 3600
    /// `claude` ended with no client to tell: the keeper waits this long for one.
    static let exitTold: TimeInterval = 600

    init(id: String, folder: URL, executable: String, arguments: [String], directory: String) throws {
        self.id = id
        self.folder = folder
        socketPath = Keeper.socket(folder, id)
        claude = try AgentProcess(executable: URL(fileURLWithPath: executable), arguments: arguments,
                                  environment: ProcessInfo.processInfo.environment,
                                  directory: URL(fileURLWithPath: directory, isDirectory: true))
        record = Keeper.Record(id: id, pid: getpid(), claudePid: claude.processIdentifier, folder: directory,
                               sessionID: Self.resumed(arguments), started: Date(), version: Keeper.version,
                               config: ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? "",
                               calls: Keeper.calls(arguments))
    }


    static func resumed(_ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "--resume"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    func run() {
        do {
            try listen()
        } catch {
            FileHandle.standardError.write(Data("keep: \(error)\n".utf8))
            Task { _ = await claude.terminate(grace: .seconds(2)); exit(1) }
            return
        }
        writeRecord()
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler { [self] in
                Task { _ = await claude.terminate(grace: .seconds(3)) }
            }
            source.resume()
            signals.append(source)
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 300, repeating: 300)
        timer.setEventHandler { [self] in
            if client < 0, exited == nil, Date().timeIntervalSince(lastClient) > Self.unattendedLimit {
                Task { _ = await claude.terminate(grace: .seconds(5)) }
            }
        }
        timer.resume()
        idleTimer = timer
        let process = claude
        Task.detached { [self] in
            for await piece in process.lines {
                guard case .line(let line) = piece else { continue }
                queue.sync { fromClaude(line) }
            }
            let exit = await process.exit()
            queue.async { [self] in claudeEnded(exit) }
        }
    }

    // MARK: Files

    func writeRecord() {
        guard let data = try? JSONEncoder().encode(record) else { return }
        let file = Keeper.recordFile(folder, id)
        let beside = file.appendingPathExtension("new")
        if (try? data.write(to: beside)) != nil { _ = rename(beside.path, file.path) }
    }

    func removeFiles() {
        unlink(socketPath)
        try? FileManager.default.removeItem(at: Keeper.recordFile(folder, id))
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(id + ".log"))
    }

    // MARK: The socket

    func listen() throws {
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Keeper.Failure("socket: \(errno)") }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(socketPath.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Keeper.Failure("socket path too long") }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in bytes.enumerated() { raw[index] = byte }
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else { throw Keeper.Failure("bind: \(errno)") }
        chmod(socketPath, 0o600)
        guard Darwin.listen(fd, 4) == 0 else { throw Keeper.Failure("listen: \(errno)") }
        listener = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [self] in accept() }
        source.resume()
        listenSource = source
    }

    func accept() {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else { return }
        // The same user only: the socket's folder is the user's alone.
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            close(fd)
            return
        }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        dropClient()
        client = fd
        attached = false
        clientFramer = LineFramer()
        lastClient = Date()
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [self] in readClient(fd) }
        source.resume()
        clientSource = source
    }

    func readClient(_ fd: Int32) {
        guard fd == client else { return }
        var buffer = [UInt8](repeating: 0, count: 65536)
        let count = read(fd, &buffer, buffer.count)
        guard count > 0 else {
            dropClient()
            return
        }
        for piece in clientFramer.feed(Data(buffer[0..<count])) {
            guard case .line(let line) = piece else { continue }
            fromClient(line)
        }
    }

    func dropClient() {
        clientSource?.cancel()
        clientSource = nil
        if client >= 0 { close(client) }
        client = -1
        attached = false
        lastClient = Date()
    }

    func send(_ line: String) {
        guard client >= 0 else { return }
        let data = Array((line + "\n").utf8)
        let total = data.count
        var offset = 0
        while offset < total {
            let written = data.withUnsafeBytes { write(client, $0.baseAddress! + offset, total - offset) }
            if written < 0, errno == EINTR { continue }
            guard written > 0 else {
                dropClient()
                return
            }
            offset += written
        }
    }

    // MARK: Lines

    /// Whether a line of `claude`'s is a message of a turn — the person's,
    /// an answer, a tool's result — compact JSON or not.
    static func speaks(_ line: String) -> Bool {
        ["\"type\":\"assistant\"", "\"type\": \"assistant\"", "\"type\":\"user\"", "\"type\": \"user\""]
            .contains { line.contains($0) }
    }

    static func parse(_ line: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
    }

    static func line(_ object: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// A line of `claude`'s: what a new client must be told kept, and the
    /// line passed on.
    func fromClaude(_ line: String) {
        // A turn `claude` began on its own — a background task's notice, a
        // monitor's event — is under way as much as one a client began: a
        // client attaching now is told so (12-01).
        if !turn, Self.speaks(line) { turn = true }
        if line.contains("control_") || line.contains("\"result\"") || line.contains("init")
            || line.contains("task_") || line.contains("background_tasks_changed"),
            let object = Self.parse(line)
        {
            let type = object["type"] as? String
            let subtype = object["subtype"] as? String
            switch type {
            case "control_request":
                if let request = object["request_id"] as? String { pending.append((request, line)) }
            case "control_cancel_request":
                if let request = object["request_id"] as? String { pending.removeAll { $0.id == request } }
            case "control_response":
                let response = object["response"] as? [String: Any]
                if let request = response?["request_id"] as? String, initRequests.contains(request) {
                    initBody = response?["response"]
                }
            case "result":
                turn = false
            case "system":
                switch subtype {
                case "init":
                    initLine = line
                    if let session = object["session_id"] as? String, record.sessionID != session {
                        record.sessionID = session
                        writeRecord()
                    }
                case "task_started":
                    if let task = object["task_id"] as? String { tasks.append((task, line)) }
                case "task_notification":
                    if let task = object["task_id"] as? String { tasks.removeAll { $0.id == task } }
                case "background_tasks_changed":
                    background = line
                    let live = Set(((object["tasks"] as? [[String: Any]]) ?? []).compactMap { $0["task_id"] as? String })
                    tasks.removeAll { !live.contains($0.id) }
                default:
                    break
                }
            default:
                break
            }
        }
        if attached { send(line) }
    }

    /// A line from the client: the keeper's own words, or one for `claude`.
    func fromClient(_ line: String) {
        if line.hasPrefix("{\"keeper\"") {
            let object = Self.parse(line) ?? [:]
            switch object["keeper"] as? String {
            case "attach":
                attached = true
                lastClient = Date()
                tellAll()
            case "close-input":
                claude.closeInput()
            case "terminate":
                let grace = (object["grace"] as? Double) ?? 3
                Task { _ = await claude.terminate(grace: .milliseconds(Int(grace * 1000))) }
            case "detach":
                dropClient()
            default:
                break
            }
            return
        }
        guard attached else { return }
        if line.contains("control_") || line.contains("\"user\""), let object = Self.parse(line) {
            switch object["type"] as? String {
            case "user":
                turn = true
            case "control_response":
                if let request = (object["response"] as? [String: Any])?["request_id"] as? String {
                    pending.removeAll { $0.id == request }
                }
            case "control_request":
                if (object["request"] as? [String: Any])?["subtype"] as? String == "initialize",
                   let request = object["request_id"] as? String {
                    initRequests.insert(request)
                }
            default:
                break
            }
        }
        try? claude.write(line: line)
    }

    /// What a client attaching now is told before the live lines: the
    /// keeper's word on the turn and `claude`'s models and commands, then the
    /// kept lines. One attaching after `claude` ended is told only that.
    func tellAll() {
        if let exited {
            send(Self.line(["type": "keeper", "subtype": "exit", "status": Int(exited.status),
                            "stderr": exited.stderrTail]))
            finish()
            return
        }
        var marker: [String: Any] = ["type": "keeper", "subtype": "attached", "v": Keeper.version, "turn": turn,
                                     "claudePid": Int(claude.processIdentifier)]
        if let initBody { marker["init"] = initBody }
        send(Self.line(marker))
        if let initLine { send(initLine) }
        for task in tasks { send(task.line) }
        if let background { send(background) }
        for request in pending { send(request.line) }
    }

    func claudeEnded(_ exit: AgentProcess.Exit) {
        exited = exit
        removeFiles()
        if attached {
            send(Self.line(["type": "keeper", "subtype": "exit", "status": Int(exit.status), "stderr": exit.stderrTail]))
            finish()
            return
        }
        // Nobody to tell yet: a while for one to come.
        queue.asyncAfter(deadline: .now() + Self.exitTold) { [self] in finish() }
    }

    func finish() {
        dropClient()
        listenSource?.cancel()
        if listener >= 0 { close(listener) }
        removeFiles()
        Darwin.exit(0)
    }
}

/// `claude` under a keeper, as Agents speaks to it: the same channel as a
/// process of its own.
public final class KeptChannel: AgentChannel, @unchecked Sendable {
    public let lines: AsyncStream<LineFramer.Piece>
    private let continuation: AsyncStream<LineFramer.Piece>.Continuation
    private let fd: Int32
    private let lock = NSLock()
    private var exitStatus: AgentProcess.Exit?
    private var finished = false
    private var waiters: [CheckedContinuation<AgentProcess.Exit, Never>] = []
    private var pid: Int32

    public var processIdentifier: Int32 {
        lock.lock()
        defer { lock.unlock() }
        return pid
    }

    /// Connects to the keeper at `path` — trying for `seconds` while it starts
    /// listening — and asks it for everything a new client needs.
    public static func connect(path: String, claudePid: Int32, seconds: Double = 5) async throws -> KeptChannel {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { throw Keeper.Failure("socket: \(errno)") }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let bytes = Array(path.utf8)
            guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
                close(fd)
                throw Keeper.Failure("socket path too long")
            }
            withUnsafeMutableBytes(of: &address.sun_path) { raw in
                for (index, byte) in bytes.enumerated() { raw[index] = byte }
                raw[bytes.count] = 0
            }
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            if connected == 0 {
                var one: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
                let channel = KeptChannel(fd: fd, claudePid: claudePid)
                try channel.write(line: Keeper.attachLine)
                return channel
            }
            let failure = errno
            close(fd)
            guard Date() < deadline else { throw Keeper.Failure("could not reach the keeper: \(failure)") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private init(fd: Int32, claudePid: Int32) {
        self.fd = fd
        pid = claudePid
        (lines, continuation) = AsyncStream.makeStream(of: LineFramer.Piece.self, bufferingPolicy: .unbounded)
        let thread = Thread { [self] in readAll() }
        thread.name = "kept-claude"
        thread.start()
    }

    private func readAll() {
        var framer = LineFramer()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            for piece in framer.feed(Data(buffer[0..<count])) {
                if case .line(let line) = piece, line.contains("\"keeper\""), let said = KeeperServer.parse(line),
                   said["type"] as? String == "keeper" {
                    switch said["subtype"] as? String {
                    case "exit":
                        let status = (said["status"] as? Int).map(Int32.init) ?? -1
                        lock.lock()
                        exitStatus = AgentProcess.Exit(status: status, stderrTail: said["stderr"] as? String ?? "")
                        lock.unlock()
                        continue
                    case "attached":
                        if let claudePid = said["claudePid"] as? Int {
                            lock.lock()
                            pid = Int32(claudePid)
                            lock.unlock()
                        }
                    default:
                        break
                    }
                }
                continuation.yield(piece)
            }
        }
        for piece in framer.finish() { continuation.yield(piece) }
        continuation.finish()
        close(fd)
        lock.lock()
        let exit = exitStatus ?? AgentProcess.Exit(status: -1, stderrTail: "the keeper is gone")
        exitStatus = exit
        finished = true
        let waiting = waiters
        waiters.removeAll()
        lock.unlock()
        for waiter in waiting { waiter.resume(returning: exit) }
    }

    public func write(line: String) throws {
        let data = Array((line + "\n").utf8)
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { throw Keeper.Failure("the keeper is gone") }
        var offset = 0
        while offset < data.count {
            let total = data.count
            let written = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + offset, total - offset) }
            if written < 0, errno == EINTR { continue }
            guard written > 0 else { throw Keeper.Failure("could not write to the keeper: \(errno)") }
            offset += written
        }
    }

    public func closeInput() {
        try? write(line: #"{"keeper":"close-input"}"#)
    }

    public func terminate(grace: Duration) async -> AgentProcess.Exit {
        let seconds = Double(grace.components.seconds) + Double(grace.components.attoseconds) / 1e18
        try? write(line: #"{"keeper":"terminate","grace":\#(seconds)}"#)
        if let exit = await exit(within: grace + .seconds(3)) { return exit }
        detach()
        return await exit()
    }

    public func exit() async -> AgentProcess.Exit {
        await withCheckedContinuation { waiter in
            lock.lock()
            if finished, let exitStatus {
                lock.unlock()
                waiter.resume(returning: exitStatus)
                return
            }
            waiters.append(waiter)
            lock.unlock()
        }
    }

    /// Lets go of the keeper — Agents stops — and `claude` goes on under it.
    public func detach() {
        shutdown(fd, SHUT_RDWR)
    }
}

extension Keeper {
    static let attachLine = #"{"keeper":"attach","v":1}"#
}
