import Foundation
import UDeckAgents

/// One line `codex app-server` wrote on stdout, sorted by kind.
///
/// app-server speaks JSON-RPC 2.0 without the `"jsonrpc"` field, one message per
/// line (OpenAI's Codex App Server documentation; the schema uDeck was built
/// against is the one `codex app-server generate-json-schema` writes for
/// codex-cli 0.160.0, recorded in Tests/UDeckAgentsTests/Fixtures).
public enum CodexInbound: Sendable, Equatable {
    /// The answer to a request uDeck sent.
    case response(id: JSONValue, result: JSONValue)
    case failure(id: JSONValue, code: Int, message: String)
    /// The server asks uDeck something and waits for one answer — approvals.
    case request(id: JSONValue, method: String, params: JSONValue)
    /// The server tells uDeck something: streamed items, status, usage, limits.
    case notification(method: String, params: JSONValue)
    case other(JSONValue)

    public init?(line: Substring) {
        guard let value = JSONValue.line(line) else { return nil }
        self.init(value)
    }

    public init(_ raw: JSONValue) {
        let id = raw["id"]
        let method = raw["method"]?.string
        switch (id, method) {
        case (.some(let id), .some(let method)):
            self = .request(id: id, method: method, params: raw["params"] ?? .null)
        case (nil, .some(let method)):
            self = .notification(method: method, params: raw["params"] ?? .null)
        case (.some(let id), nil) where raw["error"] != nil:
            let error = raw["error"] ?? .null
            self = .failure(id: id, code: error["code"]?.int ?? 0, message: error["message"]?.string ?? "")
        case (.some(let id), nil):
            self = .response(id: id, result: raw["result"] ?? .null)
        default:
            self = .other(raw)
        }
    }

    /// An approval the server is waiting for, when this is one: a command, a
    /// file change — and an MCP tool, which Codex asks about as an MCP
    /// elicitation marked `codex_approval_kind: "mcp_tool_call"` (codex 0.160,
    /// measured 12-01: a tool without `readOnlyHint`, under the person's
    /// approval policy).
    public var approval: CodexApprovalAsk? {
        guard case .request(let id, let method, let params) = self,
              method.hasSuffix("/requestApproval") || Self.isToolApproval(method, params) else {
            return nil
        }
        return CodexApprovalAsk(id: id, method: method, params: params)
    }

    static let elicitation = "mcpServer/elicitation/request"

    static func isToolApproval(_ method: String, _ params: JSONValue) -> Bool {
        method == elicitation && params["_meta"]?["codex_approval_kind"]?.string == "mcp_tool_call"
    }
}

/// `item/commandExecution/requestApproval`, `item/fileChange/requestApproval`,
/// whatever else ends in `/requestApproval`, and an MCP tool's approval
/// (`mcpServer/elicitation/request` with `codex_approval_kind: "mcp_tool_call"`).
public struct CodexApprovalAsk: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case command(String)
        case fileChange
        /// The server, the tool when Codex's words name it, and those words —
        /// `Allow the probe MCP server to run tool "here"?`.
        case mcpTool(server: String, tool: String?, message: String)
        /// More than the sandbox gives (`item/permissions/requestApproval`,
        /// the model's `request_permissions` tool): the network, and the paths
        /// to write and to read.
        case permissions(network: Bool, write: [String], read: [String])
        case other(String)
    }

    public let id: JSONValue
    public let method: String
    public let kind: Kind
    public let threadID: String
    public let turnID: String
    public let itemID: String
    public let reason: String?
    public let params: JSONValue

    init(id: JSONValue, method: String, params: JSONValue) {
        self.id = id
        self.method = method
        self.params = params
        threadID = params["threadId"]?.string ?? ""
        turnID = params["turnId"]?.string ?? ""
        itemID = params["itemId"]?.string ?? ""
        reason = params["reason"]?.string
        switch method {
        case "item/commandExecution/requestApproval": kind = .command(params["command"]?.string ?? "")
        case "item/fileChange/requestApproval": kind = .fileChange
        case CodexInbound.elicitation:
            let message = params["message"]?.string ?? ""
            kind = .mcpTool(server: params["serverName"]?.string ?? "", tool: Self.tool(in: message), message: message)
        case "item/permissions/requestApproval":
            let asked = params["permissions"] ?? .null
            let files = asked["fileSystem"] ?? .null
            let entries = files["entries"]?.array ?? []
            func paths(_ access: String, legacy: String) -> [String] {
                (files[legacy]?.array ?? []).compactMap(\.string)
                    + entries.filter { $0["access"]?.string == access }.compactMap { entry in
                        let path = entry["path"] ?? .null
                        return path["path"]?.string ?? path["pattern"]?.string ?? path["kind"]?.string
                    }
            }
            kind = .permissions(network: asked["network"]?["enabled"]?.bool == true,
                                write: paths("write", legacy: "write"), read: paths("read", legacy: "read"))
        default: kind = .other(method)
        }
    }

    /// Whether «for this session» can be answered: always for a command or a
    /// file change (`acceptForSession`); for an MCP tool when Codex offers to
    /// keep it (`_meta.persist` holds `session`). Never for more permissions:
    /// granted for the session, codex 0.160 asked again at the next turn's
    /// request all the same (measured 12-01) — the button would promise what
    /// it does not keep.
    public var offersSession: Bool {
        switch kind {
        case .mcpTool: params["_meta"]?["persist"]?.array?.contains(.string("session")) == true
        case .permissions: false
        default: true
        }
    }

    /// The tool in Codex's question, `… to run tool "here"?`: it sends no field
    /// of its own for it (0.160).
    static func tool(in message: String) -> String? {
        guard let start = message.range(of: "tool \"")?.upperBound,
              let end = message[start...].firstIndex(of: "\"") else { return nil }
        let name = String(message[start..<end])
        return name.isEmpty ? nil : name
    }
}

/// An item of a Codex turn — a message, a command, a file change — as
/// `item/started` and `item/completed` carry it.
public struct CodexItem: Sendable, Equatable {
    public let id: String
    public let type: String
    /// agentMessage, userMessage and reasoning text; the command for a command.
    public let text: String
    public let status: String?
    public let raw: JSONValue

    public init(_ raw: JSONValue) {
        self.raw = raw
        id = raw["id"]?.string ?? ""
        type = raw["type"]?.string ?? ""
        status = raw["status"]?.string
        switch type {
        case "agentMessage", "reasoning":
            text = raw["text"]?.string ?? ""
        case "userMessage":
            text = (raw["content"]?.array ?? []).compactMap { $0["text"]?.string }.joined(separator: "\n")
        case "commandExecution":
            text = raw["command"]?.string ?? ""
        default:
            text = ""
        }
    }
}

/// `account/rateLimits/updated` and `account/rateLimits/read`: the windows of the
/// signed-in account (the primary window is the 5-hour one).
public struct CodexRateLimits: Sendable, Equatable {
    public struct Window: Sendable, Equatable {
        public let usage: UsageWindow
        public let minutes: Int?
    }

    public let primary: Window?
    public let secondary: Window?
    /// The account's plan, «plus» (measured 12-04).
    public let planType: String?

    public init(_ limits: JSONValue) {
        primary = Self.window(limits["primary"])
        secondary = Self.window(limits["secondary"])
        planType = limits["planType"]?.string
    }

    private static func window(_ raw: JSONValue?) -> Window? {
        guard let raw, let percent = raw["usedPercent"]?.number else { return nil }
        return Window(usage: UsageWindow(used: percent / 100,
                                         resetsAt: raw["resetsAt"]?.number.map { Date(timeIntervalSince1970: $0) }),
                      minutes: raw["windowDurationMins"]?.int)
    }
}

/// What uDeck writes to `codex app-server`.
public enum CodexOutbound {
    public static func request(id: Int, _ method: String, _ params: JSONValue = .object([:])) -> JSONValue {
        ["id": .number(Double(id)), "method": .string(method), "params": params]
    }

    public static func notification(_ method: String) -> JSONValue { ["method": .string(method)] }

    public static func initialize(id: Int, client: String, version: String) -> JSONValue {
        request(id: id, "initialize", ["clientInfo": ["name": .string(client), "version": .string(version)]])
    }

    /// The notification that has to follow the answer to `initialize`.
    public static let initialized = notification("initialized")

    /// - Parameters:
    ///   - approval: `untrusted`, `on-request` or `never`.
    ///   - sandbox: `read-only`, `workspace-write` or `danger-full-access`.
    public static func startThread(id: Int, cwd: String, approval: String, sandbox: String,
                                   model: String? = nil, ephemeral: Bool = false) -> JSONValue
    {
        var params: [String: JSONValue] = ["cwd": .string(cwd), "approvalPolicy": .string(approval),
                                           "sandbox": .string(sandbox)]
        if let model { params["model"] = .string(model) }
        if ephemeral { params["ephemeral"] = true }
        return request(id: id, "thread/start", .object(params))
    }

    public static func resumeThread(id: Int, threadID: String) -> JSONValue {
        request(id: id, "thread/resume", ["threadId": .string(threadID)])
    }

    public static func startTurn(id: Int, threadID: String, text: String) -> JSONValue {
        request(id: id, "turn/start", ["threadId": .string(threadID),
                                       "input": [["type": "text", "text": .string(text)]]])
    }

    public static func interrupt(id: Int, threadID: String, turnID: String) -> JSONValue {
        request(id: id, "turn/interrupt", ["threadId": .string(threadID), "turnId": .string(turnID)])
    }

    /// The answer to an approval. For a command the 0.160.0 schema lists
    /// `"accept"`, `"acceptForSession"`, `"decline"`, `"cancel"` and an object,
    /// `{"acceptWithExecpolicyAmendment": {"execpolicy_amendment": [...]}}`, that
    /// also allows matching commands from now on. Codex has no "always" beyond
    /// that and the session — the approval card offers what the provider has.
    ///
    /// An MCP tool is answered as an elicitation: `{"action": "accept",
    /// "content": {}}` or `{"action": "decline"}`; for this session, the
    /// accept with `"_meta": {"persist": "session"}` — measured on codex 0.160
    /// (12-01): the same tool called twice asked once, twice without it.
    ///
    /// More permissions are answered with those granted: what was asked for,
    /// for the turn or the session, or none — `{"permissions": {}}`. A
    /// `{"decision": …}` there codex cannot read («missing field
    /// `permissions`») and takes for a refusal (measured 12-01).
    public static func decide(_ ask: CodexApprovalAsk, _ decision: JSONValue) -> JSONValue {
        if case .permissions = ask.kind {
            let granted: JSONValue = switch decision.string {
            case "accept": ["permissions": ask.params["permissions"] ?? .object([:]), "scope": "turn"]
            case "acceptForSession": ["permissions": ask.params["permissions"] ?? .object([:]), "scope": "session"]
            default: ["permissions": .object([:])]
            }
            return ["id": ask.id, "result": granted]
        }
        guard case .mcpTool = ask.kind else { return ["id": ask.id, "result": ["decision": decision]] }
        let result: JSONValue = switch decision.string {
        case "accept": ["action": "accept", "content": .object([:])]
        case "acceptForSession": ["action": "accept", "content": .object([:]), "_meta": ["persist": "session"]]
        case "cancel": ["action": "cancel"]
        default: ["action": "decline"]
        }
        return ["id": ask.id, "result": result]
    }

    /// The answer to a request of the server's that uDeck does not take up —
    /// so no turn waits on it for ever: an elicitation is declined, anything
    /// else told the method is not there (JSON-RPC -32601). Nil for what is
    /// not such a request: approvals have answers of their own.
    public static func refusal(_ inbound: CodexInbound) -> JSONValue? {
        guard case .request(let id, let method, _) = inbound, inbound.approval == nil else { return nil }
        if method == CodexInbound.elicitation { return ["id": id, "result": ["action": "decline"]] }
        return ["id": id, "error": ["code": -32601, "message": .string("uDeck's Agents does not handle \(method)")]]
    }

    public static func rateLimits(id: Int) -> JSONValue { request(id: id, "account/rateLimits/read") }
}
