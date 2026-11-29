import Foundation
import UDeckAgents

/// `/mcp` in the card (11-28). The CLI in chat mode answers it with one line,
/// «10 MCP servers: 6 connected, 4 not connected… Use /mcp in the terminal»;
/// the operator: «Не работает так как нужно». Chosen on mock-ups (Q229 «1»,
/// Q230–Q231 «1»): a list above the field — counts of what works, waits for
/// a sign-in, failed; a bar of what MCP takes of the context, server by
/// server; a row for each with its calls in this session and its tokens, the
/// ones never called that still take room said so; buttons to sign in, to
/// connect again, to switch off or on. A button among the status badges says
/// so when a server is down, and opens it.
///
/// What it rests on, measured 11-28 on claude 2.1.332: `mcp_status` gives
/// each server, its state and tools; `get_context_usage` the tokens of each
/// tool and whether it is loaded, and each server's instructions;
/// `mcp_toggle` switches one off or on — for the folder, kept in
/// `~/.claude.json` — and `mcp_reconnect` connects one again, a claude.ai
/// connector whose sign-in still holds included. Calls are counted here,
/// from the session's own steps: `mcp__<server>__<tool>`.
public struct McpPanel: Sendable, Equatable {
    public struct Server: Sendable, Equatable {
        public let name: String
        public var status: String
        public let scope: String
        public let tools: Int
        public let error: String?
    }

    /// What a server takes of the context: its loaded tools and its
    /// instructions, in tokens, and how many of its tools are loaded.
    public struct Cost: Sendable, Equatable {
        public var tokens = 0
        public var loaded = 0
        public var tools: [String: Int] = [:]
    }

    public enum Sort: String, Sendable { case calls, place }

    public var servers: [Server]
    /// By `key`.
    public var costs: [String: Cost]
    /// The whole context, for «4,8k из 217k».
    public var contextTokens: Int
    public var sort = Sort.calls
    public var brokenOnly = false
    /// Every row shown, not the first `rowsShown`.
    public var all = false

    /// Server rows shown before «Ещё N»: the list above the field must leave
    /// the field in sight (11-28: with nine servers it pushed it out).
    public static let rowsShown = 6
    /// A line after something done: a sign-in page opened.
    public var said: String?

    /// A server's name as the CLI writes it into its tools' names:
    /// «claude.ai Claude Docs» → «claude_ai_Claude_Docs».
    public static func key(_ name: String) -> String {
        String(name.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" ? $0 : "_" })
    }

    public static func servers(_ body: JSONValue) -> [Server] {
        (body["mcpServers"]?.array ?? []).compactMap { server in
            guard let name = server["name"]?.string else { return nil }
            return Server(name: name, status: server["status"]?.string ?? "pending",
                          scope: server["scope"]?.string ?? "", tools: server["tools"]?.array?.count ?? 0,
                          error: server["error"]?.string)
        }
    }

    /// Each server's cost from `get_context_usage`, and the whole context.
    public static func costs(_ body: JSONValue) -> (costs: [String: Cost], context: Int) {
        var costs: [String: Cost] = [:]
        for tool in body["mcpTools"]?.array ?? [] {
            guard let server = tool["serverName"]?.string, tool["isLoaded"]?.bool == true else { continue }
            let tokens = tool["tokens"]?.int ?? 0
            let key = key(server)
            costs[key, default: Cost()].tokens += tokens
            costs[key, default: Cost()].loaded += 1
            if let name = tool["name"]?.string { costs[key, default: Cost()].tools[toolName(name) ?? name] = tokens }
        }
        for instructions in body["mcpInstructions"]?.array ?? [] {
            guard let server = instructions["serverName"]?.string else { continue }
            costs[key(server), default: Cost()].tokens += instructions["tokens"]?.int ?? 0
        }
        return (costs, body["totalTokens"]?.int ?? 0)
    }

    /// `mcp__<server>__<tool>` → the server's key and the tool.
    static func split(_ name: String) -> (server: String, tool: String)? {
        guard name.hasPrefix("mcp__") else { return nil }
        let rest = name.dropFirst(5)
        guard let cut = rest.range(of: "__") else { return nil }
        return (String(rest[..<cut.lowerBound]), String(rest[cut.upperBound...]))
    }

    static func toolName(_ name: String) -> String? { split(name)?.tool }

    /// The calls of each server in `items`, by key, and of each of its tools.
    public static func calls(_ items: [FeedItem]) -> [String: (count: Int, tools: [String: Int])] {
        var calls: [String: (count: Int, tools: [String: Int])] = [:]
        for item in items {
            guard case .tool(_, let name, _, _) = item, let (server, tool) = split(name) else { continue }
            calls[server, default: (0, [:])].count += 1
            calls[server, default: (0, [:])].tools[tool, default: 0] += 1
        }
        return calls
    }

    static func broken(_ status: String) -> Bool { status == "failed" || status == "needs-auth" }
}

// MARK: - The card's rows

extension AgentsCard {
    /// The colours a server's part of the bar and its badge share, in turn.
    static let mcpTones = ["info", "ok", "warn"]

    static func tokensShort(_ tokens: Int, _ app: AgentsApp) -> String {
        guard tokens >= 1000 else { return "\(tokens)" }
        let text = String(format: "%.1fk", Double(tokens) / 1000)
        return app.russian ? text.replacingOccurrences(of: ".", with: ",") : text
    }

    static func callsText(_ count: Int, _ app: AgentsApp) -> String {
        app.russian ? "\(count) " + russianWord(count, "вызов", "вызова", "вызовов")
            : count == 1 ? "1 call" : "\(count) calls"
    }

    nonisolated static func russianWord(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        switch count % 10 {
        case 1 where count % 100 != 11: one
        case 2 ... 4 where !(12 ... 14).contains(count % 100): few
        default: many
        }
    }

    static func mcpStatusWord(_ server: McpPanel.Server, _ app: AgentsApp) -> (String, String) {
        switch server.status {
        case "connected": (app.t("Работает", "Works"), "ok")
        case "needs-auth": (app.t("Нужен вход", "Needs a sign-in"), "warn")
        case "failed": (mcpReason(server.error, app), "crit")
        case "disabled": (app.t("Выключен", "Off"), "idle")
        default: (app.t("Подключается", "Connecting"), "wait")
        }
    }

    /// Why a server failed, in a few words: the error itself is in the
    /// badge's details (11-28: a whole error line pushed the row's buttons
    /// out of the card).
    static func mcpReason(_ error: String?, _ app: AgentsApp) -> String {
        let text = (error ?? "").lowercased()
        if text.contains("enotfound") { return app.t("Хост не найден", "Host not found") }
        if text.contains("econnrefused") { return app.t("Не принимает соединение", "Refuses the connection") }
        if text.contains("econnreset") || text.contains("closed unexpectedly") { return app.t("Соединение сброшено", "Connection reset") }
        if text.contains("403") { return app.t("Отказ в доступе (403)", "Access denied (403)") }
        if text.contains("401") { return app.t("Нужен вход (401)", "Needs a sign-in (401)") }
        if text.contains("timeout") || text.contains("timed out") { return app.t("Не ответил вовремя", "Timed out") }
        if text.contains("enoent") || text.contains("not found") { return app.t("Команда не найдена", "Command not found") }
        return app.t("Не подключился", "Failed")
    }

    static func mcpScopeWord(_ scope: String, _ app: AgentsApp) -> String? {
        switch scope {
        case "user": app.t("Твой", "Yours")
        case "project": app.t("Проект", "Project")
        case "local": app.t("Здесь", "Local")
        case "claudeai": "claude.ai"
        case "plugin": app.t("Плагин", "Plugin")
        case "enterprise": app.t("Организация", "Organisation")
        case "": nil
        default: scope
        }
    }

    /// The button among the status badges while a server is down.
    static func mcpAlert(_ chat: ChatSession, _ app: AgentsApp) -> JSONValue? {
        guard chat.mcp == nil else { return nil }
        let states = chat.mcpStates.values
        let failed = states.filter { $0 == "failed" }.count
        let signIn = states.filter { $0 == "needs-auth" }.count
        guard failed + signIn > 0 else { return nil }
        let label = failed > 0
            ? app.t("MCP: \(failed + signIn) не работают", "MCP: \(failed + signIn) down")
            : app.t("MCP: нужен вход", "MCP: sign in")
        return ["button": ["id": "mcp:open", "label": .string(label),
                           "note": .string(app.t("Что с MCP-серверами — /mcp", "What is up with the MCP servers — /mcp"))]]
    }

    /// The list `/mcp` opens, above the field.
    static func mcpRows(_ session: Conversation, _ chat: ChatSession, _ panel: McpPanel, _ app: AgentsApp) -> [JSONValue] {
        let calls = McpPanel.calls(session.feed.map(\.item))
        let working = panel.servers.filter { !McpPanel.broken($0.status) }
        let broken = panel.servers.filter { McpPanel.broken($0.status) }
        var rows: [JSONValue] = []

        // The title and the counts, in one line.
        var head: [JSONValue] = [["title": ["text": .string(app.t("MCP-серверы", "MCP servers"))]]]
        func count(_ status: String) -> Int { panel.servers.filter { $0.status == status }.count }
        let words: [(String, String, String, String, String, String)] = [
            ("connected", "работает", "работают", "works", "work", "ok"),
            ("needs-auth", "ждёт входа", "ждут входа", "needs a sign-in", "need a sign-in", "warn"),
            ("failed", "упал", "упали", "failed", "failed", "crit"),
            ("disabled", "выключен", "выключены", "off", "off", "idle"),
            ("pending", "подключается", "подключаются", "connecting", "connecting", "wait")]
        for (status, ruOne, ruMany, enOne, enMany, tone) in words where count(status) > 0 {
            let number = count(status)
            // «1 работает», «21 работает», «2 работают».
            let one = number % 10 == 1 && number % 100 != 11
            head.append(["badge": ["text": .string("\(number) " + app.t(one ? ruOne : ruMany, number == 1 ? enOne : enMany)),
                                   "tone": .string(tone)]])
        }
        let allCalls = calls.values.reduce(0) { $0 + $1.count }
        head.append(["badge": ["text": .string(app.t("Вызовов ", "Calls ") + "\(allCalls)"), "tone": "idle"]])
        head.append(["spacer": true])
        head.append(["button": ["id": "mcp:close", "label": "✕", "note": .string(app.t("Закрыть", "Close"))]])
        rows.append(["bar": ["id": "mcp-head", "items": .array(head)]])

        // What MCP takes of the context: the three that take most, each in
        // its colour, the rest together — a line of legend each.
        let costly = working.map { (server: $0, tokens: panel.costs[McpPanel.key($0.name)]?.tokens ?? 0) }
            .filter { $0.tokens > 0 }.sorted { $0.tokens > $1.tokens }
        let mcpTokens = costly.reduce(0) { $0 + $1.tokens }
        var tones: [String: String] = [:]
        for (index, item) in costly.prefix(mcpTones.count).enumerated() { tones[item.server.name] = mcpTones[index] }
        if mcpTokens > 0 {
            let whole = max(panel.contextTokens, mcpTokens)
            var parts: [JSONValue] = costly.prefix(mcpTones.count).map { item in
                ["value": .number(Double(item.tokens) / Double(mcpTokens)), "label": .string(item.server.name),
                 "note": .string(tokensShort(item.tokens, app)), "tone": .string(tones[item.server.name] ?? "idle")]
            }
            let rest = costly.dropFirst(mcpTones.count)
            if !rest.isEmpty {
                let tokens = rest.reduce(0) { $0 + $1.tokens }
                parts.append(["value": .number(Double(tokens) / Double(mcpTokens)),
                              "label": .string(app.t("Ещё \(rest.count)", "\(rest.count) more")),
                              "note": .string(tokensShort(tokens, app)), "tone": "idle"])
            }
            rows.append(["meter": [
                "value": .number(Double(mcpTokens) / Double(whole)),
                "label": .string(app.t("MCP в контексте", "MCP in the context")),
                "caption": .string(tokensShort(mcpTokens, app) + app.t(" из ", " of ") + tokensShort(whole, app)),
                "parts": .array(parts),
            ]])
        }

        // How they are sorted and which are shown; the failed connected again.
        let sortText = panel.sort == .calls ? app.t("По вызовам", "By calls") : app.t("По месту", "By room")
        let showText = panel.brokenOnly ? app.t("Не работают", "Down") + " \(broken.count)"
            : app.t("Все", "All") + " \(panel.servers.count)"
        var view: [JSONValue] = [
            ["menu": ["id": "mcp-sort", "text": .string(sortText), "selected": .string(panel.sort.rawValue), "options": [
                ["id": "calls", "text": .string(app.t("По вызовам", "By calls"))],
                ["id": "place", "text": .string(app.t("По месту в контексте", "By room in the context"))]]]],
            ["menu": ["id": "mcp-show", "text": .string(showText), "selected": .string(panel.brokenOnly ? "broken" : "all"), "options": [
                ["id": "all", "text": .string(app.t("Все", "All") + " \(panel.servers.count)")],
                ["id": "broken", "text": .string(app.t("Не работают", "Down") + " \(broken.count)")]]]],
            ["spacer": true],
        ]
        if broken.contains(where: { $0.status == "failed" }) {
            view.append(["button": ["id": "mcp:reconnect-all", "label": .string(app.t("Переподключить упавшие", "Reconnect the failed"))]])
        }
        rows.append(["bar": ["id": "mcp-view", "items": .array(view)]])

        let sorted = working.sorted { a, b in
            let ka = McpPanel.key(a.name), kb = McpPanel.key(b.name)
            switch panel.sort {
            case .calls: return (calls[ka]?.count ?? 0, panel.costs[ka]?.tokens ?? 0) > (calls[kb]?.count ?? 0, panel.costs[kb]?.tokens ?? 0)
            case .place: return (panel.costs[ka]?.tokens ?? 0, calls[ka]?.count ?? 0) > (panel.costs[kb]?.tokens ?? 0, calls[kb]?.count ?? 0)
            }
        }
        let shown = panel.brokenOnly ? broken : broken + sorted
        let limit = panel.all ? shown.count : min(shown.count, McpPanel.rowsShown)
        for server in shown.prefix(limit) {
            rows.append(["bar": mcpServerRow(server, calls[McpPanel.key(server.name)], panel.costs[McpPanel.key(server.name)],
                                             tone: tones[server.name], app)])
        }
        if shown.count > limit {
            rows.append(["bar": ["id": "mcp-more", "items": [["button": [
                "id": "mcp:more", "label": .string(app.t("Ещё \(shown.count - limit)", "\(shown.count - limit) more"))]]]]])
        } else if panel.all, shown.count > McpPanel.rowsShown {
            rows.append(["bar": ["id": "mcp-more", "items": [["button": ["id": "mcp:less", "label": .string(app.t("Свернуть", "Fewer"))]]]]])
        }
        if let said = panel.said { rows.append(["text": .string(said)]) }
        return rows
    }

    static func mcpServerRow(_ server: McpPanel.Server, _ calls: (count: Int, tools: [String: Int])?, _ cost: McpPanel.Cost?,
                             tone: String?, _ app: AgentsApp) -> JSONValue {
        let (word, statusTone) = mcpStatusWord(server, app)
        var items: [JSONValue] = [["title": ["text": .string(server.name), "tone": .string(statusTone)]]]
        if !narrow(app), let scope = mcpScopeWord(server.scope, app) { items.append(["tag": .string(scope)]) }
        if server.status == "connected" {
            let count = calls?.count ?? 0
            let tokens = cost?.tokens ?? 0
            var text = callsText(count, app) + (tokens > 0 ? " · " + tokensShort(tokens, app) : "")
            if count == 0, tokens > 0 { text += app.t(" — не нужен?", " — not needed?") }
            // Its tools: the calls of each, the tokens of the loaded ones.
            var details: [JSONValue] = []
            let names = Set((calls?.tools ?? [:]).keys).union((cost?.tools ?? [:]).keys).sorted {
                ((calls?.tools[$0] ?? 0), (cost?.tools[$0] ?? 0)) > ((calls?.tools[$1] ?? 0), (cost?.tools[$1] ?? 0))
            }
            for name in names.prefix(20) {
                var value = callsText(calls?.tools[name] ?? 0, app)
                if let tokens = cost?.tools[name] { value += " · " + tokensShort(tokens, app) + app.t(" ток.", " tokens") }
                details.append(["kv": [.string(name), .string(value)]])
            }
            details.append(["text": .string(app.t("Инструментов \(server.tools), загружено \(cost?.loaded ?? 0): остальные подгрузятся, когда понадобятся",
                                                  "\(server.tools) tools, \(cost?.loaded ?? 0) loaded: the rest come when needed"))])
            items.append(["badge": ["text": .string(text), "tone": .string(count == 0 && tokens > 0 ? "warn" : tone ?? "idle"),
                                    "details": .array(details)]])
        } else {
            var badge: [String: JSONValue] = ["text": .string(word), "tone": .string(statusTone)]
            if let error = server.error, !error.isEmpty { badge["details"] = [["text": .string(clipped(error, 600))]] }
            items.append(["badge": .object(badge)])
        }
        items.append(["spacer": true])
        let name = server.name
        switch server.status {
        case "connected":
            items.append(["button": ["id": .string("mcp:off:" + name), "label": .string(app.t("Выключить", "Switch off")),
                                     "note": .string(app.t("Выключить в этой папке — и для новых сессий здесь",
                                                           "Off in this folder — for new sessions here too"))]])
        case "needs-auth":
            items.append(["button": ["id": .string("mcp:login:" + name), "label": .string(app.t("Войти", "Sign in"))]])
        case "failed":
            items.append(["button": ["id": .string("mcp:reconnect:" + name), "label": .string(app.t("Переподключить", "Reconnect"))]])
        case "disabled":
            items.append(["button": ["id": .string("mcp:on:" + name), "label": .string(app.t("Включить", "Switch on"))]])
        default:
            break
        }
        return ["id": .string("mcp-s-" + McpPanel.key(name)), "items": .array(items)]
    }
}

// MARK: - What the buttons do

extension AgentsApp {
    /// `/mcp`, or the button among the status badges: the list, asked for.
    func openMcp(_ chat: ChatSession) async {
        if chat.mcp == nil { chat.mcp = McpPanel(servers: [], costs: [:], contextTokens: 0) }
        await refreshMcp(chat)
    }

    func refreshMcp(_ chat: ChatSession) async {
        async let status = chat.ask({ ClaudeOutbound.mcpStatus(id: $0) })
        async let usage = chat.ask({ ClaudeOutbound.contextUsageFull(id: $0) }, timeout: .seconds(30))
        let (statusBody, usageBody) = await (status, usage)
        guard chat.mcp != nil else { return }
        if let statusBody {
            let servers = McpPanel.servers(statusBody)
            chat.mcp?.servers = servers
            chat.mcpStates = Dictionary(servers.map { ($0.name, $0.status) }, uniquingKeysWith: { $1 })
        }
        if let usageBody {
            let (costs, context) = McpPanel.costs(usageBody)
            chat.mcp?.costs = costs
            chat.mcp?.contextTokens = context
        }
        render()
    }

    /// A press of `/mcp`'s: `mcp:open`, `mcp:close`, `mcp:off:<name>`,
    /// `mcp:on:<name>`, `mcp:reconnect:<name>`, `mcp:reconnect-all`,
    /// `mcp:login:<name>`.
    func pressMcp(_ id: String) {
        guard case .claude(let chat)? = selected?.current else { return }
        let rest = String(id.dropFirst(4))
        Task {
            switch rest {
            case "open":
                await openMcp(chat)
                return
            case "close":
                chat.mcp = nil
            case "more", "less":
                chat.mcp?.all = rest == "more"
                render()
                return
            case "reconnect-all":
                for server in chat.mcp?.servers ?? [] where server.status == "failed" {
                    _ = await chat.ask({ ClaudeOutbound.mcpReconnect(id: $0, server: server.name) }, timeout: .seconds(40))
                }
            case _ where rest.hasPrefix("off:"):
                let name = String(rest.dropFirst(4))
                _ = await chat.ask({ ClaudeOutbound.mcpToggle(id: $0, server: name, enabled: false) })
            case _ where rest.hasPrefix("on:"):
                let name = String(rest.dropFirst(3))
                _ = await chat.ask({ ClaudeOutbound.mcpToggle(id: $0, server: name, enabled: true) }, timeout: .seconds(40))
            case _ where rest.hasPrefix("reconnect:"):
                let name = String(rest.dropFirst(10))
                _ = await chat.ask({ ClaudeOutbound.mcpReconnect(id: $0, server: name) }, timeout: .seconds(40))
            case _ where rest.hasPrefix("login:"):
                await signIn(String(rest.dropFirst(6)), chat)
            default:
                return
            }
            if chat.mcp != nil { await refreshMcp(chat) } else { render() }
        }
    }

    /// A sign-in: connected again first — a claude.ai connector whose sign-in
    /// still holds comes back so (measured 11-28) — then the page to sign in
    /// on: claude.ai's connectors for one of its own, the server's for any
    /// other.
    private func signIn(_ name: String, _ chat: ChatSession) async {
        _ = await chat.ask({ ClaudeOutbound.mcpReconnect(id: $0, server: name) }, timeout: .seconds(40))
        let status = await chat.ask({ ClaudeOutbound.mcpStatus(id: $0) })
        let server = status.map(McpPanel.servers)?.first { $0.name == name }
        guard server?.status == "needs-auth" else { return }
        var page: String?
        if server?.scope == "claudeai" {
            page = "https://claude.ai/settings/connectors"
        } else if let answer = await chat.ask({ ClaudeOutbound.mcpAuthenticate(id: $0, server: name) }, timeout: .seconds(40)) {
            page = answer["authUrl"]?.string ?? answer["url"]?.string
        }
        if let page, let url = URL(string: page), url.scheme == "https" {
            FileOpener.openInBrowser(url)
            chat.mcp?.said = t("Открыл страницу входа в браузере — войди и нажми «Переподключить»",
                               "Opened the sign-in page in the browser — sign in, then press Reconnect")
        } else {
            chat.mcp?.said = t("Войти отсюда не вышло — войди в терминале через /mcp",
                               "Could not sign in from here — use /mcp in the terminal")
        }
    }

    func chooseMcp(menu: String, option: String) {
        guard case .claude(let chat)? = selected?.current, chat.mcp != nil else { return }
        switch menu {
        case "mcp-sort": chat.mcp?.sort = McpPanel.Sort(rawValue: option) ?? .calls
        case "mcp-show": chat.mcp?.brokenOnly = option == "broken"
        default: return
        }
        render()
    }
}
