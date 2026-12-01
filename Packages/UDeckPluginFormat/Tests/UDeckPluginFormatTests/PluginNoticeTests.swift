import Foundation
import Testing
@testable import UDeckPluginFormat

/// A resident plugin's notification with buttons and a field to reply in,
/// and the answer that comes back.
@Suite("A plugin's notification, answered where it shows")
struct PluginNoticeTests {
    @Test("buttons and a field are read; a notice without them reads as before")
    func read() {
        let line = #"{"notify":{"id":"c-1","title":"Waiting","body":"ls","actions":[{"id":"allow:r1","text":"Allow"},{"id":"deny:r1","text":"Deny"}],"reply":{"button":"Reply","placeholder":"Message"}}}"#
        guard case .notify(let notice) = ResidentMessage(line: line) else {
            Issue.record("not a notice")
            return
        }
        #expect(notice.actions == [.init(id: "allow:r1", text: "Allow"), .init(id: "deny:r1", text: "Deny")])
        #expect(notice.reply == .init(button: "Reply", placeholder: "Message"))
        #expect(notice.answers)
        guard case .notify(let plain) = ResidentMessage(line: #"{"notify":{"id":"c-1","title":"Done","body":"ok"}}"#) else {
            Issue.record("not a notice")
            return
        }
        #expect(plain == PluginNotice(id: "c-1", title: "Done", body: "ok"))
        #expect(!plain.answers)
        #expect(ResidentMessage(line: #"{"unnotify":{"id":"c-1"}}"#) == .unnotify(id: "c-1"))
    }

    @Test("a notice's own sound is read; one uDeck cannot read is no sound, never the notice lost")
    func sound() {
        let line = #"{"notify":{"id":"c-1","title":"Done","body":"ok","sound":{"mode":"major","root":"D4","motif":[1,5],"timbre":"felt","tempo":96,"state":"waiting"}}}"#
        guard case .notify(let notice) = ResidentMessage(line: line) else {
            Issue.record("not a notice")
            return
        }
        #expect(notice.sound == NoticeSound(mode: "major", root: "D4", motif: [1, 5], timbre: "felt", tempo: 96, state: .waiting))
        for odd in [#""sound":"ding""#, #""sound":[1,2]"#, #""sound":null"#, #""sound":7"#] {
            guard case .notify(let kept) = ResidentMessage(line: #"{"notify":{"id":"c-1","title":"Done","body":"ok","# + odd + "}}") else {
                Issue.record("\(odd): the notice was lost")
                continue
            }
            #expect(kept == PluginNotice(id: "c-1", title: "Done", body: "ok"), "\(odd): a notice with macOS's sound")
        }
        guard case .notify(let plain) = ResidentMessage(line: #"{"notify":{"id":"c-1","title":"Done","body":"ok"}}"#) else {
            Issue.record("not a notice")
            return
        }
        #expect(plain.sound == nil && plain.own == nil, "none: uDeck's done or waiting, by its buttons")
        for name in UDeckSound.allCases {
            guard case .notify(let named) = ResidentMessage(line: #"{"notify":{"id":"c-1","title":"Paused","body":"ok","sound":""# + name.rawValue + #""}}"#) else {
                Issue.record("not a notice")
                return
            }
            #expect(named.own == name && named.sound == nil, "\(name)")
        }
        guard case .notify(let update) = ResidentMessage(line: #"{"notify":{"id":"c-1","title":"Up","body":"ok","sound":"update"}}"#) else {
            Issue.record("not a notice")
            return
        }
        #expect(update.own == nil, "an update's sound is uDeck's alone")
    }

    @Test("the places that show what a notice is about are read; anything else there is none, the notice kept")
    func views() {
        let line = #"{"notify":{"id":"c-1","title":"Done","body":"ok","views":["211D377D-54A0-4A4B-8AED-402DE9816B13",""]}}"#
        guard case .notify(let notice) = ResidentMessage(line: line) else {
            Issue.record("not a notice")
            return
        }
        #expect(notice.views == ["211D377D-54A0-4A4B-8AED-402DE9816B13"], "an empty one left out")
        for odd in [#""views":"x""#, #""views":[1,2]"#, #""views":null"#] {
            guard case .notify(let kept) = ResidentMessage(line: #"{"notify":{"id":"c-1","title":"Done","body":"ok","# + odd + "}}") else {
                Issue.record("\(odd): the notice was lost")
                continue
            }
            #expect(kept.views.isEmpty, "\(odd): no places")
        }
        let many = PluginNotice(id: "n", title: "t", body: "b", views: (0 ..< 40).map { "v\($0)" })
        #expect(many.views.count == PluginNotice.viewLimit)
    }

    @Test("at most three buttons, each with an id and a text of its own; long words cut")
    func limits() {
        let many = (0..<5).map { PluginNotice.Action(id: "a\($0)", text: "Button \($0)") }
        let notice = PluginNotice(id: "n", title: "t", body: "b",
                                  actions: [.init(id: "", text: "no id"), .init(id: "a0", text: "")] + many
                                      + [.init(id: "a1", text: "twice")],
                                  reply: .init(button: String(repeating: "r", count: 100)))
        #expect(notice.actions.map(\.id) == ["a0", "a1", "a2"])
        #expect(notice.actions[0].text == "Button 0", "the first a0 had no text: the one with text is kept")
        #expect(notice.reply?.button.count == PluginNotice.textLimit)
        #expect(PluginNotice(id: "n", title: "t", body: "b", reply: .init(button: "")).reply == nil)
        let long = PluginNotice(id: "n", title: "t", body: "b",
                                actions: [.init(id: String(repeating: "x", count: PluginNotice.idLimit + 1), text: "x")])
        #expect(long.actions.isEmpty)
    }

    @Test("the answer says which button, or what was written")
    func answer() {
        #expect(ResidentEvent.notification(id: "c-1").line == #"{"event":"notification","id":"c-1"}"#)
        #expect(ResidentEvent.notification(id: "c-1", action: "allow:r1").line
            == #"{"action":"allow:r1","event":"notification","id":"c-1"}"#)
        #expect(ResidentEvent.notification(id: "c-1", text: "Green").line
            == #"{"event":"notification","id":"c-1","text":"Green"}"#)
    }
}
