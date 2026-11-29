import Foundation
import Testing
@testable import AgentsCore
import UDeckAgents

/// How a chat looks (stage B, 11-29): the settings' look for every chat, ◐ for
/// the one shown, sent as the card's `look`.
@Suite("Chat look", .serialized)
@MainActor
struct ChatLookTests {
    @Test("the settings' look as the card's: style, background, a lighter field, text; nothing while all is uDeck's")
    func fromSettings() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("look-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AgentsApp(home: home) { _ in }
        let look = try #require(app.look(for: nil))
        #expect(look["style"]?.string == "reader")
        #expect(look["background"]?.string == "#1d2027 #f5f6f8")
        #expect(look["field"]?.string == ChatLooks.lighter("#1d2027 #f5f6f8"))
        #expect(look["size"] == nil && look["width"] == nil && look["spacing"] == nil)

        await app.handle(##"{"event":"settings","settings":{"look_style":"terminal","look_bg":"custom","look_bg_color":"#101010 #fafafa","look_field":"feed","look_size":15,"look_spacing":"1.6","look_width":70,"look_accent":"#ff8800"}}"##)
        let set = try #require(app.look(for: nil))
        #expect(set["style"]?.string == "terminal" && set["background"]?.string == "#101010 #fafafa")
        #expect(set["field"]?.string == "#101010 #fafafa" && set["accent"]?.string == "#ff8800")
        #expect(set["size"]?.int == 15 && set["spacing"]?.number == 1.6 && set["width"]?.int == 70)

        await app.handle(#"{"event":"settings","settings":{"look_style":"udeck","look_bg":"udeck"}}"#)
        #expect(app.look(for: nil) == nil, "all as uDeck's: no look at all")
    }

    @Test("lighter: each half a little toward white, the light one more")
    func lighter() {
        #expect(ChatLooks.lighter("#000000") == "#121212")
        #expect(ChatLooks.lighter("#1d2027 #f5f6f8")?.hasPrefix("#2d3036 ") == true)
        #expect(ChatLooks.lighter("nonsense") == nil)
    }
}
