import Foundation
import UDeckAgents

/// Every account's limits as rings in a chat's head (12-07, page 31 «1»,
/// task 40): for each account Agents knows — its Claude ones as found, Codex
/// last, so the rings stand still from chat to chat — the week the outer
/// ring, the 5 hours the inner, the account's letter in them; the chat's own
/// outlined, its fuller window's figure after the rings, «до 04:10» at its
/// limit. The letter is the person's, set in Settings under «Аккаунты»
/// (`letters`, a list Agents fills itself); none, the name's first.
@MainActor
enum LimitRings {
    struct Account: Equatable, Sendable {
        /// As the setting keeps it: the account's name, `codex` for Codex.
        let id: String
        /// As the person sees it: «Основная», «pers2», «Codex».
        let name: String
        let isCodex: Bool
    }

    static let codexID = "codex"
    static let lettersKey = "letters"

    /// The accounts in the order of Settings: Claude's as found, then Codex
    /// once it is signed in or its limits are known.
    static func accounts(_ app: AgentsApp) -> [Account] {
        var accounts = app.accounts.map { Account(id: $0.name, name: AgentsCard.accountName($0, app), isCodex: false) }
        if codexLimits(app) != nil || FileManager.default.fileExists(atPath: app.home.appendingPathComponent(".codex/auth.json").path) {
            accounts.append(Account(id: codexID, name: "Codex", isCodex: true))
        }
        return accounts
    }

    /// The name's first letter, a capital.
    nonisolated static func defaultLetter(_ name: String) -> String {
        name.first.map { String($0).uppercased() } ?? "?"
    }

    /// The letter the person set for it, two characters at most; none, the default.
    static func letter(_ account: Account, _ app: AgentsApp) -> String {
        let set = app.settings.string(lettersKey + "." + account.id, "").trimmingCharacters(in: .whitespaces)
        return set.isEmpty ? defaultLetter(account.name) : String(set.prefix(2))
    }

    /// The setting Agents fills itself: a line an account, «Буква» in it.
    static func list(_ app: AgentsApp) -> JSONValue {
        let items: [JSONValue] = accounts(app).map {
            ["id": .string($0.id), "text": .string($0.name), "placeholder": .string(defaultLetter($0.name))]
        }
        return ["list": ["key": .string(lettersKey), "label": .string(app.t("Буква", "Letter")),
                         "section": .string(app.t("Аккаунты", "Accounts")), "max": 2,
                         "help": .string(app.t("Буква в кольцах лимитов в заголовке чата. Пусто — первая буква имени",
                                               "The letter in the limits' rings in a chat's head. Empty: the name's first")),
                         "items": .array(items)]]
    }

    static func codexLimits(_ app: AgentsApp) -> CodexRateLimits? {
        app.conversations.lazy.compactMap { $0.codex?.rateLimits }.first ?? app.codexLimits
    }

    /// One account's two shares, and its figure: the fuller window, or when
    /// its limit ends. Nil shares: not known.
    struct Shares: Equatable, Sendable {
        var week: Double?
        var hours: Double?
        var note: String?
        var fullest: Double?
    }

    static func shares(_ account: Account, _ app: AgentsApp, now: Date) -> Shares {
        if account.isCodex {
            guard let limits = codexLimits(app) else { return Shares() }
            let windows = [limits.primary, limits.secondary].compactMap { $0 }
            let week = windows.first { ($0.minutes ?? 0) >= 24 * 60 }?.usage.used
            let hours = windows.first { ($0.minutes ?? 0) > 0 && ($0.minutes ?? 0) < 24 * 60 }?.usage.used
            let fullest = windows.map(\.usage.used).max()
            return Shares(week: week, hours: hours, note: fullest.map(AgentsCard.percent), fullest: fullest)
        }
        guard let limits = app.limits[account.id] else { return Shares() }
        let windows = limits.windows(now: now)
        let week = windows.first { $0.isWeekly }?.used
        let hours = windows.first { $0.name == "5h" }?.used
        if limits.isLimited(at: now) {
            let note = limits.limitedUntil.map { app.t("до ", "until ") + AgentsCard.time($0, app, now: now) }
            return Shares(week: week, hours: hours, note: note, fullest: 1)
        }
        let fullest = windows.filter { $0.name != "limit" }.map(\.used).max()
        return Shares(week: week, hours: hours, note: fullest.map(AgentsCard.percent), fullest: fullest)
    }

    /// The badge: «Лимит 71%» said aloud and drawn by an older uDeck, the
    /// rings by one that draws them; `details`, the tiles of every account.
    static func badge(mine: String, _ app: AgentsApp, details: [JSONValue], now: Date = Date()) -> JSONValue? {
        let accounts = accounts(app)
        guard !accounts.isEmpty else { return nil }
        var rings: [JSONValue] = []
        var said: Shares?
        for account in accounts {
            let shares = shares(account, app, now: now)
            var ring: [String: JSONValue] = ["text": .string(letter(account, app)), "help": .string(account.name)]
            if let week = shares.week { ring["outer"] = .number(week); ring["outerTone"] = .string(AgentsCard.usedTone(week)) }
            if let hours = shares.hours { ring["inner"] = .number(hours); ring["innerTone"] = .string(AgentsCard.usedTone(hours)) }
            if account.id == mine {
                ring["selected"] = true
                if let note = shares.note { ring["note"] = .string(note) }
                said = shares
            }
            rings.append(.object(ring))
        }
        let used = said?.fullest ?? 0
        let text = said?.note.map { app.t("Лимит ", "Limit ") + $0 } ?? app.t("Лимиты", "Limits")
        var badge: [String: JSONValue] = ["text": .string(text), "tone": .string(AgentsCard.usedTone(used)), "rings": .array(rings)]
        if !details.isEmpty { badge["details"] = .array(details) }
        return .object(badge)
    }
}
