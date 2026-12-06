import Darwin
import Foundation
import UDeckAgents

/// uDeck's own MCP server in every session Agents starts (Q253 «1»: the
/// models know they are in uDeck, see what goes on in it and, step by step,
/// act in it). `agents mcp --socket <path>` is started by the CLI itself, as
/// any stdio MCP server it is given (`--mcp-config`): its `instructions` say
/// where the model is — Claude Code puts a server's instructions into its
/// system prompt — and its tools ask the running Agents over its socket.
///
/// A chat is found by its id when the server is given one (`--chat`: Codex,
/// whose MCP servers are given per thread), else by the CLI that started the
/// server: the server's parent, or the one above it, is that chat's `claude` —
/// the same across an Agents restart, while a keeper keeps the CLI and the CLI
/// keeps its servers.
public enum UDeckMCP {
    /// What the model is told about where it runs, once, in the system prompt.
    public static let instructions = """
        Ты работаешь внутри uDeck — панели в строке меню macOS, — в карточке Agents, а не в терминале. \
        Человек видит этот разговор лентой чата:
        - ответ рисуется как Markdown: заголовки, списки, таблицы, блоки кода; пути к файлам и адреса сайтов \
        кликабельны. Карточка бывает узкой: короткие абзацы, небольшие таблицы;
        - разрешения и вопросы AskUserQuestion показываются кнопками под лентой, в подсмотре панели и в \
        уведомлениях: человек может ответить, не открывая чат. Первая строка вопроса должна сама говорить, что нужно;
        - вопрос человеку задавай кнопками AskUserQuestion; без них — только последним текстом хода, после всех \
        вызовов инструментов: слова до вызова может не увидеть никто, и человек ждёт вопроса, которого не видел;
        - слева полоса со всеми чатами: кто ждёт человека, кто работает, кто готов. Имя, группу, две буквы и звук \
        чату даёт Haiku в его первый час;
        - сообщение «Another Claude session sent a message» пришло из другого чата, а не от человека;
        - сообщение, которое начинается с «Это продолжение разговора», — итог прошлого чата («Новый с итогом»): \
        продолжай описанную в нём работу;
        - человек может быть не у экрана: uDeck сам скажет ему, когда ты закончишь или будешь ждать ответа.
        Инструменты этого сервера: here — твой чат в uDeck (имя, группа, состояние, где он открыт и какой ширины, \
        у экрана ли человек); chats — остальные чаты и что с ними. Спрашивай их, когда это важно для ответа: \
        например, прежде чем ждать человека, или когда спрашивают про другие чаты.
        """

    /// The line on `status`, when the server has it (`udeck_actions_status`).
    public static let statusInstruction = """
        status — строка «чем занят» у твоего чата в списке и карточке вместо «Сейчас: выполняет…»: если работа \
        займёт больше минуты (сборка, тесты, несколько шагов), сначала вызови status и в нескольких словах, \
        по-человечески скажи, что делаешь («собираю 0.9.40, минут 10»); не чаще раза в 20 секунд, к концу хода \
        строка пропадает сама.
        """

    /// The line on `offer_fresh`, when the server has it (`udeck_actions_fresh`).
    public static let freshInstruction = """
        offer_fresh — предложить человеку новый чат с твоим итогом, когда контекст этого почти заполнен: uDeck сам \
        напомнит. Итог читает новый чат, который не видел ничего: что делаем и зачем, что решено и почему, слова \
        человека, которые важны дословно, что сделано, что осталось, файлы и следующий шаг. Решает человек.
        """

    /// The line on `call`, when the server has it (`call_to_notify`): the
    /// person hears of a turn's end when the model calls them (12-05).
    public static let callInstruction = """
        call — позвать человека: уведомление с твоими словами. uDeck больше не сообщает о каждом конце хода: ход \
        без зова кончается тихо. Зови, когда закончил и человек нужен — готово то, о чём он просил, нужно его \
        решение или что-то может сделать только он; одной строкой, зачем («0.9.50 вышел — проверь меню моделей»). \
        Последним шагом хода, один раз. Не зови ради хода без нового: перезапустил наблюдение, «новых сообщений \
        нет», жду дальше. Вопросы AskUserQuestion и разрешения доходят до него сами.
        """

    /// What the model is told, with the lines on the actions it has.
    public static func instructions(status: Bool, fresh: Bool = false, call: Bool = false) -> String {
        ([instructions] + (status ? [statusInstruction] : []) + (fresh ? [freshInstruction] : [])
            + (call ? [callInstruction] : [])).joined(separator: "\n")
    }

    /// What a Codex thread is told, with the lines on the actions it has.
    public static func codexInstructions(status: Bool, fresh: Bool = false, call: Bool = false) -> String {
        ([codexInstructions] + (status ? [statusInstruction] : []) + (fresh ? [freshInstruction] : [])
            + (call ? [callInstruction] : [])).joined(separator: "\n")
    }

    /// What a Codex thread is told at its start (`developerInstructions`):
    /// Codex puts a server's `instructions` before each of its tools instead
    /// (measured 12-01). Codex has no AskUserQuestion and gets no messages
    /// from other sessions; it may take over a conversation from Claude.
    public static let codexInstructions = """
        Ты работаешь внутри uDeck — панели в строке меню macOS, — в карточке Agents, а не в терминале. \
        Человек видит этот разговор лентой чата:
        - ответ рисуется как Markdown: заголовки, списки, таблицы, блоки кода; пути к файлам и адреса сайтов \
        кликабельны. Карточка бывает узкой: короткие абзацы, небольшие таблицы;
        - разрешения на команды, правки и вызовы инструментов показываются кнопками под лентой, в подсмотре панели \
        и в уведомлениях: человек может ответить, не открывая чат;
        - вопрос человеку задавай последним текстом хода, после всех вызовов инструментов: слова до вызова может не \
        увидеть никто, и человек ждёт вопроса, которого не видел;
        - слева полоса со всеми чатами: кто ждёт человека, кто работает, кто готов. Имя, группу, две буквы и звук \
        чату даёт модель в его первый час;
        - сообщение, которое начинается с «[This conversation was carried on with another assistant», — разговор \
        до тебя вёл другой ассистент: в нём то, что сказано и сделано с тех пор, как ты участвовал;
        - сообщение, которое начинается с «Это продолжение разговора», — итог прошлого чата («Новый с итогом»): \
        продолжай описанную в нём работу;
        - человек может быть не у экрана: uDeck сам скажет ему, когда ты закончишь или будешь ждать ответа.
        Инструменты сервера udeck: here — твой чат в uDeck (имя, группа, состояние, где он открыт и какой ширины, \
        у экрана ли человек); chats — остальные чаты и что с ними. Вызывай их, когда это важно для ответа: \
        например, прежде чем ждать человека, или когда спрашивают про другие чаты.
        """

    /// The tools, as `tools/list` gives them, the actions among them that the
    /// person has not switched off.
    public static func tools(status: Bool, fresh: Bool = false, call: Bool = false) -> [JSONValue] {
        tools + (status ? [statusTool] : []) + (fresh ? [freshTool] : []) + (call ? [callTool] : [])
    }

    /// `call`: the person called — a notification with the model's words.
    public static let callTool: JSONValue = [
        "name": "call",
        "description": .string("Call the person: a notification with your words. uDeck no longer says each turn's end — a turn ends quietly unless you call. Call when you have finished and the person is needed: what they asked for is done, a decision is theirs, or only they can do the next thing; one line on why. As the turn's last step, once. Not for a turn with nothing new (a watch re-armed, «no new messages», still waiting). Questions (AskUserQuestion) and permissions reach the person by themselves."),
        "inputSchema": ["type": "object",
                        "properties": ["text": ["type": "string", "maxLength": .number(Double(PersonCall.longest)),
                                                "description": "Why the person is needed, in one line"]],
                        "required": ["text"]],
        "annotations": ["title": "Call the person", "readOnlyHint": false, "destructiveHint": false,
                        "idempotentHint": false, "openWorldHint": false],
        "_meta": ["anthropic/alwaysLoad": true],
    ]

    /// `offer_fresh`: a strip over the field, the person's to answer.
    public static let freshTool: JSONValue = [
        "name": "offer_fresh",
        "description": .string("Offer the person a new chat that goes on from your summary, when this one's context is nearly full. The new chat sees nothing but the summary: the goal, decisions with their reasons, the person's words that matter verbatim, what is done and what is left, files, the next step. The person decides; nothing changes until then. Refused while the context has room, and within 10 turns of the last offer."),
        "inputSchema": ["type": "object",
                        "properties": ["summary": ["type": "string", "maxLength": .number(Double(FreshOffer.longest)),
                                                   "description": "What the new chat must know to go on"],
                                       "why": ["type": "string", "maxLength": .number(Double(FreshOffer.longestWhy)),
                                               "description": "Why now, in a line"]],
                        "required": ["summary"]],
        "annotations": ["title": "Offer a new chat", "readOnlyHint": false, "destructiveHint": false,
                        "idempotentHint": true, "openWorldHint": false],
        "_meta": ["anthropic/alwaysLoad": true],
    ]

    /// `status`: the model's line of what it does. It changes how the chat is
    /// shown, so it is not marked as only reading: Agents lets it run without
    /// asking — Claude by `--allowedTools`, Codex by the tool's
    /// `approval_mode` (measured 12-01, codex 0.160).
    public static let statusTool: JSONValue = [
        "name": "status",
        "description": .string("Say what you are doing now, in a few plain words — «building 0.9.40, about 10 min» — shown with ✦ by your chat in uDeck's list and card in place of the automatic «Now: running Bash…», until your turn ends. One line, up to 60 characters, no Markdown; \"\" takes it back. Once in 20 seconds at most: calls more often are let go without a word."),
        "inputSchema": ["type": "object",
                        "properties": ["text": ["type": "string", "maxLength": .number(Double(ModelStatus.longest)),
                                                "description": "What you are doing, in a few words; \"\" takes it back"]],
                        "required": ["text"]],
        "annotations": ["title": "Status line", "readOnlyHint": false, "destructiveHint": false,
                        "idempotentHint": true, "openWorldHint": false],
        // In Claude's prompt from the start, not behind its tool search: no
        // ToolSearch to take first (claude 2.1.332, read in its binary).
        "_meta": ["anthropic/alwaysLoad": true],
    ]

    /// The tools that only read: marked so, which Codex calls without asking
    /// the person (codex 0.160, measured 12-01).
    public static let tools: [JSONValue] = [
        ["name": "here",
         "description": .string("Your chat in uDeck: its name, group and two letters, its state and since when, where it is shown (the panel's card, a tab, a window of its own, a mini window) and how big, its folder, and how long since the person last touched the keyboard or mouse."),
         "inputSchema": ["type": "object", "properties": .object([:])],
         "annotations": ["readOnlyHint": true]],
        ["name": "chats",
         "description": .string("The other chats in uDeck: each one's name, group, state — waiting for the person (and for what), working, ready — for how long, its folder and its last line."),
         "inputSchema": ["type": "object", "properties": .object([:])],
         "annotations": ["readOnlyHint": true]],
    ]

    /// The server: one JSON-RPC message a line on stdin, its answer a line on
    /// stdout, until stdin closes.
    public static func main(_ arguments: [String]) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        signal(SIGPIPE, SIG_IGN)
        let value = { (flag: String) in
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        let socket = value("--socket")
        let chat = value("--chat")
        let status = arguments.contains("--status")
        let fresh = arguments.contains("--fresh")
        let call = arguments.contains("--call")
        let callers = ancestors(of: getpid())
        while let line = readLine(strippingNewline: true) {
            guard let answer = respond(line, status: status, fresh: fresh, call: call, ask: { tool, toolArguments in
                guard let socket else { return nil }
                return ask(socket: socket, callers: callers, chat: chat, tool: tool, arguments: toolArguments)
            }) else { continue }
            FileHandle.standardOutput.write(Data((answer + "\n").utf8))
        }
        exit(0)
    }

    /// What Agents says to a tool's call: its text, and whether it refused.
    public struct Reply: Sendable, Equatable, ExpressibleByStringLiteral {
        public let text: String
        public let isError: Bool

        public init(_ text: String, isError: Bool = false) {
            self.text = text
            self.isError = isError
        }

        public init(stringLiteral text: String) { self.init(text) }
    }

    /// The answer to one JSON-RPC line — none for a notification. `ask`
    /// gives a tool's reply, or nil when uDeck's Agents cannot be reached;
    /// `status`, `fresh` and `call`, whether the server has those tools.
    public static func respond(_ line: String, status: Bool = false, fresh: Bool = false, call: Bool = false, ask: (String, JSONValue) -> Reply?) -> String? {
        guard let message = JSONValue.line(Substring(line)), let method = message["method"]?.string else { return nil }
        let id = message["id"]
        // A notification — `notifications/initialized` and the like — gets
        // no answer.
        guard let id, id != .null else { return nil }
        let result: JSONValue
        switch method {
        case "initialize":
            let asked = message["params"]?["protocolVersion"]?.string ?? "2025-06-18"
            result = ["protocolVersion": .string(asked), "capabilities": ["tools": .object([:])],
                      "serverInfo": ["name": "udeck", "version": "1.0.0"],
                      "instructions": .string(instructions(status: status, fresh: fresh, call: call))]
        case "ping":
            result = .object([:])
        case "tools/list":
            result = ["tools": .array(tools(status: status, fresh: fresh, call: call))]
        case "tools/call":
            let name = message["params"]?["name"]?.string ?? ""
            guard tools(status: status, fresh: fresh, call: call).contains(where: { $0["name"]?.string == name }) else {
                return encoded(["jsonrpc": "2.0", "id": id, "error": ["code": -32602, "message": .string("No tool «\(name)»")]])
            }
            if let reply = ask(name, message["params"]?["arguments"] ?? .object([:])) {
                var answer: [String: JSONValue] = ["content": [["type": "text", "text": .string(reply.text)]]]
                if reply.isError { answer["isError"] = true }
                result = .object(answer)
            } else {
                result = ["content": [["type": "text", "text": "uDeck's Agents could not be reached: it may be restarting. Try again in a few seconds."]],
                          "isError": true]
            }
        default:
            return encoded(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": .string("No method «\(method)»")]])
        }
        return encoded(["jsonrpc": "2.0", "id": id, "result": result])
    }

    static func encoded(_ value: JSONValue) -> String {
        (try? value.encodedLine()) ?? "{}"
    }

    // MARK: - Asking Agents

    /// One question to the running Agents: a line there, a line back. `chat`:
    /// the chat's id, when the server was given one; `arguments`, the tool's.
    public static func ask(socket path: String, callers: [Int32], chat: String? = nil, tool: String,
                           arguments: JSONValue = .object([:]), seconds: Double = 5) -> Reply? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in bytes.enumerated() { raw[index] = byte }
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var limit = timeval(tv_sec: Int(seconds), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var fields: [String: JSONValue] = ["tool": .string(tool), "arguments": arguments,
                                           "callers": .array(callers.map { .number(Double($0)) })]
        if let chat { fields["chat"] = .string(chat) }
        let request = JSONValue.object(fields)
        let out = Array(((try? request.encodedLine()) ?? "{}").utf8) + [10]
        guard out.withUnsafeBytes({ write(fd, $0.baseAddress, $0.count) }) == out.count else { return nil }
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while !received.contains(10) {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { break }
            received.append(contentsOf: buffer[0..<count])
        }
        guard let end = received.firstIndex(of: 10),
              let answer = JSONValue.line(Substring(decoding: received[..<end], as: UTF8.self)),
              let text = answer["text"]?.string else { return nil }
        return Reply(text, isError: answer["isError"]?.bool == true)
    }

    // MARK: - The hook

    /// `agents hook --socket <path>`: Claude's PostToolUse hook in a session
    /// Agents starts (`AgentsApp.claudeSettings`). After every step it asks
    /// Agents whether the model is to be reminded to say what it does
    /// (`AgentsApp.nudge`), and gives Claude the reminder as context for the
    /// model — not a message of the person's. Quiet, and quick, otherwise:
    /// nothing printed when Agents says nothing or cannot be reached.
    public static func hookMain(_ arguments: [String]) -> Never {
        signal(SIGPIPE, SIG_IGN)
        let socket = arguments.firstIndex(of: "--socket").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let callers = ancestors(of: getpid())
        if let out = hook(String(decoding: input, as: UTF8.self), ask: { tool, toolArguments in
            guard let socket else { return nil }
            return ask(socket: socket, callers: callers, tool: tool, arguments: toolArguments, seconds: 2)
        }) {
            FileHandle.standardOutput.write(Data((out + "\n").utf8))
        }
        exit(0)
    }

    /// The hook's output for one input — Claude's JSON on stdin — or nil:
    /// Agents' words as `additionalContext`, when it has any.
    public static func hook(_ input: String, ask: (String, JSONValue) -> Reply?) -> String? {
        let given = JSONValue.line(Substring(input))
        let event = given?["hook_event_name"]?.string ?? "PostToolUse"
        let arguments: JSONValue = ["event": .string(event), "tool": .string(given?["tool_name"]?.string ?? "")]
        guard let reply = ask("nudge", arguments), !reply.isError, !reply.text.isEmpty else { return nil }
        let out: JSONValue = ["hookSpecificOutput": ["hookEventName": .string(event), "additionalContext": .string(reply.text)]]
        return try? out.encodedLine()
    }

    /// This process's parent and the ones above it, nearest first: the CLI
    /// that started the server among them.
    public static func ancestors(of pid: Int32, depth: Int = 4) -> [Int32] {
        var chain: [Int32] = []
        var current = pid
        for _ in 0..<depth {
            guard let parent = parent(of: current), parent > 1 else { break }
            chain.append(parent)
            current = parent
        }
        return chain
    }

    static func parent(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }
}
