import SwiftUI
import UDeckCore
import UDeckPluginFormat

/// A card's look (`CardLook`, the release after 0.9.38), as its rows draw it:
/// the card puts it into the environment, the feed and the field take it.
private struct CardLookKey: EnvironmentKey {
    static let defaultValue: CardLook? = nil
}

extension EnvironmentValues {
    var cardLook: CardLook? {
        get { self[CardLookKey.self] }
        set { self[CardLookKey.self] = newValue }
    }
}

extension LookColor {
    /// The colour for the panel as it is now: the dark one under light ink.
    func color(_ ink: PanelInk) -> Color {
        let rgb = rgb(ink)
        return Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    func rgb(_ ink: PanelInk) -> RGB { ink == .light ? dark : light }

    /// Text that reads on it.
    func ink(_ ink: PanelInk) -> Color { rgb(ink).luminance > 0.6 ? .black : .white }
}

extension DeckTheme {
    /// The theme with the look's text size.
    func applying(_ look: CardLook?) -> DeckTheme {
        guard let size = look?.size else { return self }
        var theme = self
        theme.textSize = CGFloat(size)
        return theme
    }
}

extension CardLook {
    /// The accent for the panel as it is now: the look's, or a terminal's
    /// warm one, or the system's.
    func accentColor(_ ink: PanelInk, theme: DeckTheme) -> Color {
        if let accent { return accent.color(ink) }
        return style == .terminal ? theme.warn : .accentColor
    }

    /// Extra room between lines for `spacing`, at `size`.
    func lineSpacing(_ theme: DeckTheme) -> CGFloat {
        guard let spacing else { return style == .reader ? theme.textSize * 0.35 : 0 }
        return CGFloat(spacing - 1) * theme.textSize
    }

    /// An answer's widest line, for `width` characters at the theme's size.
    func lineWidth(_ theme: DeckTheme) -> CGFloat? {
        width.map { CGFloat($0) * theme.textSize * 0.56 }
    }
}

/// What the person said, as the look draws it.
struct LookedUserMessage: View {
    let text: String
    let pending: Bool
    let look: CardLook
    let theme: DeckTheme

    var body: some View {
        switch look.style ?? .messenger {
        case .terminal:
            HStack(alignment: .top, spacing: 6) {
                Rectangle().fill(look.accentColor(theme.ink, theme: theme)).frame(width: 2)
                Text("›").font(theme.monoFont).foregroundStyle(look.accentColor(theme.ink, theme: theme))
                Text(text).font(theme.bodyFont).textSelection(.enabled)
                    .lineSpacing(look.lineSpacing(theme))
                    .foregroundStyle(pending ? theme.dim : theme.text)
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .reader:
            HStack {
                Spacer(minLength: 30)
                Text(text).font(theme.bodyFont).textSelection(.enabled)
                    .lineSpacing(look.lineSpacing(theme))
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(look.mine?.color(theme.ink) ?? look.accentColor(theme.ink, theme: theme).opacity(0.22)))
                    .foregroundStyle(look.mine?.ink(theme.ink) ?? theme.text)
                    .opacity(pending ? 0.6 : 1)
            }
        case .messenger:
            HStack {
                Spacer(minLength: 30)
                Text(text).font(theme.bodyFont).textSelection(.enabled)
                    .lineSpacing(look.lineSpacing(theme))
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 13, bottomLeadingRadius: 13,
                                                       bottomTrailingRadius: 4, topTrailingRadius: 13)
                        .fill(look.mine?.color(theme.ink) ?? look.accentColor(theme.ink, theme: theme)))
                    .foregroundStyle(look.mine?.ink(theme.ink) ?? .white)
                    .opacity(pending ? 0.6 : 1)
            }
        }
    }
}

/// An answer, as the look draws it.
struct LookedAnswer: View {
    let entry: FeedEntry
    let look: CardLook
    let theme: DeckTheme

    var body: some View {
        let words = MarkdownBlocks(text: entry.text, streaming: entry.streaming == true, theme: theme)
            .lineSpacing(look.lineSpacing(theme))
            .tint(look.accentColor(theme.ink, theme: theme))
            .frame(maxWidth: look.lineWidth(theme) ?? .infinity, alignment: .leading)
        VStack(alignment: .leading, spacing: 3) {
            if let label = entry.label, !label.isEmpty {
                Text(label).font(theme.smallFont).foregroundStyle(theme.dim)
            }
            switch look.style ?? .reader {
            case .terminal:
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("✻").font(theme.bodyFont).foregroundStyle(look.accentColor(theme.ink, theme: theme))
                    words
                }
            case .messenger:
                words
                    .padding(.horizontal, 11).padding(.vertical, 8)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 13, bottomLeadingRadius: 4,
                                                       bottomTrailingRadius: 13, topTrailingRadius: 13)
                        .fill(theme.text.opacity(0.07)))
                    .padding(.trailing, 24)
            case .reader:
                words
            }
            if let pages = entry.pages, !pages.isEmpty { PageCards(paths: pages, theme: theme, entryID: entry.id) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
