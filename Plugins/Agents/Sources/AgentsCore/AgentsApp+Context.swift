import Foundation
import UDeckAgents

/// What the context's details do (the operator's builder, 11-28): compact
/// now, compact with a hint of what to keep, a new chat with a summary — and
/// a compaction in the pause after a turn, before the CLI does it by itself in
/// the middle of one (104 s of «Отправляет запрос» on 11-27).
extension AgentsApp {
    func pressContext(_ id: String) {
        guard let conversation = selected else { return }
        switch id {
        case "ctx:compact":
            Task {
                if await !commandFromTheField("/compact") { conversation.send("/compact") }
                render()
            }
        case "ctx:hint":
            // What to keep is the person's to write: the command in the field.
            conversation.fill = ("hint-" + UUID().uuidString,
                                 t("/compact сохрани: решения, открытые вопросы, файлы и текущую задачу",
                                   "/compact keep: decisions, open questions, files and the task at hand"))
        case "ctx:fresh":
            let compacted = conversation.claude?.contextTrack.compactions.last?.summary
            startFresh(from: conversation, summary: compacted ?? conversation.recap,
                       said: compacted == nil ? "the feed's end" : "the last compaction")
        case "ctx:offer":
            guard let offer = conversation.freshOffer, !offer.declined else { return }
            conversation.freshOffer?.declined = true
            startFresh(from: conversation, summary: offer.summary, said: "its model's summary")
        case "ctx:later":
            conversation.freshOffer?.declined = true
            render()
        default:
            break
        }
    }

    /// A new chat that goes on from `conversation` with `summary` alone, under
    /// its name and in its group, in its place.
    private func startFresh(from conversation: Conversation, summary: String, said: String) {
        let provider = conversation.active
        let title = conversation.title
        let titleSource = conversation.first.titleSource
        // In the old one's group, set by hand or not — and by whom: what Haiku
        // chose stays Haiku's to change.
        let placedBy = conversation.first.nameKey.flatMap { sessionGroups.placed[$0]?.by } ?? .haiku
        let group = self.group(of: conversation).map { (key: $0.key, name: groupName($0.key), by: placedBy) }
        // The model and effort chosen in the old one go on in the new one;
        // what it left to the CLI starts as new chats do (Q287 «1»).
        let carrying: (model: String?, effort: String?) = switch conversation.current {
        case .claude(let session): (session.chosenModel, session.effort)
        case .codex(let session): (session.chosenModel, session.effort)
        }
        Task {
            await newConversation(in: conversation.folder, provider: provider, group: group, carrying: carrying)
            guard let fresh = selected, fresh.id != conversation.id else {
                log.say("fresh «\(title)»: no new conversation came up — nothing carried")
                return
            }
            // It goes on under the old one's name — not one made up from
            // «Продолжи…» — until Haiku names it again by what it carries,
            // after its first turn, as any chat in its first hour (Q252).
            if titleSource >= .firstWords { fresh.first.name(title, from: titleSource) }
            fresh.carry(t("Это продолжение разговора «\(title)». Что было в нём:\n\n",
                          "This goes on from the conversation «\(title)». What happened in it:\n\n") + summary)
            fresh.current.note("carried:\(summary.count / 4)")
            // Named again by what it carries, after its first turn — the
            // group and the letters with it (Q252).
            carriedForNaming[fresh.id] = summary
            // It starts by itself (the operator, 11-30: «чат не стартанул,
            // просто загрузился и все»): the summary goes with a first
            // message, not with whatever the person writes next.
            fresh.send(t("Продолжи с того места, где остановился разговор",
                         "Go on from where the conversation stopped"))
            log.say("fresh «\(title)»: new conversation \(fresh.id.uuidString), \(summary.count) characters carried "
                    + "from \(said), first message sent")
            // The new one takes the old one's place (the operator, 11-29:
            // «не закрылся предыдущий чат… работают несколько чатов»):
            // the old one closes, staying in the history; working, it is
            // asked about first, as ✕ asks.
            if conversation.current.state == .working { askToClose(conversation.id) } else { closeSession(conversation.id) }
            render()
        }
    }

    /// After a turn: compacted now, in the pause, when the context is past
    /// the share the person chose — not again within five minutes of the last
    /// compaction, whose result also ends a turn.
    func compactInThePause(_ conversation: Conversation) {
        // The chat offered to go on in a new one, with its own summary: the
        // person decides — compacted meanwhile, its turn was the compaction's
        // for half an hour (12-04).
        if let offer = conversation.freshOffer, !offer.declined { return }
        if let stopped = conversation.claude?.pauseCompactStopped, Date().timeIntervalSince(stopped) < 1800 { return }
        guard conversation.active == .claude, let session = conversation.claude,
              let window = session.context?.window, let tokens = session.contextTokens,
              let percent = Self.compactsInThePause(look: settings.context, idle: session.state == .idle,
                                                    waiting: session.waitingMessages.count + session.unsentMessages.count,
                                                    tokens: tokens, window: window,
                                                    lastCompaction: session.contextTrack.compactions.last?.at,
                                                    tried: session.compactedInThePause)
        else { return }
        session.note("pause-compact:\(percent)")
        conversation.send("/compact")
        session.compactedInThePause = true
        session.compactingInThePause = session.state == .working
    }

    /// Whether to compact now, and at what fill: on, idle, nothing waiting,
    /// past the share chosen, the last compaction over five minutes ago, and
    /// none `tried` in this pause already — one stopped or failed is not sent
    /// again until the person writes.
    nonisolated static func compactsInThePause(look: ContextLook, idle: Bool, waiting: Int, tokens: Int, window: Int,
                                               lastCompaction: Date?, tried: Bool = false, now: Date = Date()) -> Int? {
        guard look.pause, idle, waiting == 0, window > 0, !tried else { return nil }
        let percent = Int((Double(tokens) / Double(window) * 100).rounded())
        guard percent >= look.pauseAt else { return nil }
        if let lastCompaction, now.timeIntervalSince(lastCompaction) < 300 { return nil }
        return percent
    }
}
