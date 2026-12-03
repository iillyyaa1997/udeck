/// ↑ and ↓ in a field through what was sent from it before, as in a terminal
/// (Q274 «1»): ↑ in an empty field brings back the last, ↑ again the one
/// before; ↓ the later ones, and after the last the empty field. Once the text
/// is changed it is the person's own, and the arrows move the caret.
public struct FieldHistory: Equatable, Sendable {
    /// Which text is in the field, counted from the newest; nil: none.
    private var shown: Int?

    public init() {}

    /// The text to put in the field for an arrow, or nil when the arrow is the
    /// caret's. `history` newest first; `atEdge`: the caret is on the first
    /// line for ↑, on the last for ↓.
    public mutating func move(up: Bool, text: String, history: [String], atEdge: Bool) -> String? {
        // A text not from the history, or from another conversation's.
        if let index = shown, !history.indices.contains(index) || history[index] != text { shown = nil }
        guard atEdge, shown != nil || (up && text.isEmpty) else { return nil }
        let next = (shown ?? -1) + (up ? 1 : -1)
        guard next < history.count else { return nil }
        shown = next < 0 ? nil : next
        return next < 0 ? "" : history[next]
    }
}
