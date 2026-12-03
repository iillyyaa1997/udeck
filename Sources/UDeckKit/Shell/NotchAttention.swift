import AppKit
import SwiftUI
import UDeckCore

/// On a screen with a notch the collapsed island is the notch itself, and the
/// notch says nothing: what waits for the person is said beside it — ears, or
/// a glow along its edge, as chosen in Settings → Look (`NotchAttention`).
/// A window of its own over the menu bar, the notch's width and an ear either
/// side, that never takes a click; the panel's geometry is left as it is.
@MainActor
public final class NotchMarks {
    private let model: DeckModel
    private var windows: [String: DeckPanel] = [:]
    /// How far an ear reaches past the notch — with the letters of who waits,
    /// and with a dot or a number alone — and how far a glow below it.
    static let ear: CGFloat = 74
    static let short: CGFloat = 40
    static let below: CGFloat = 10

    public init(model: DeckModel) {
        self.model = model
    }

    /// A mark beside every notch there is now; none where there is none.
    public func sync(screens: [ScreenSnapshot]) {
        var wanted: [String: CGRect] = [:]
        for screen in screens {
            guard let notch = screen.notchRect else { continue }
            wanted[screen.name] = CGRect(x: notch.minX - Self.ear, y: notch.minY - Self.below,
                                         width: notch.width + 2 * Self.ear, height: notch.height + Self.below)
        }
        for (name, window) in windows where wanted[name] == nil {
            window.orderOut(nil)
            windows[name] = nil
        }
        for (name, frame) in wanted {
            let window = windows[name] ?? make()
            windows[name] = window
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
        }
    }

    private func make() -> DeckPanel {
        let window = DeckPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40))
        window.ignoresMouseEvents = true
        let view = NotchMarkView(model: model, ear: Self.ear, below: Self.below)
        let hosting = NSHostingView(rootView: view)
        hosting.autoresizingMask = [.width, .height]
        window.contentView = hosting
        return window
    }
}

/// The ears or the glow, drawn for what waits now.
struct NotchMarkView: View {
    var model: DeckModel
    var ear: CGFloat
    var below: CGFloat

    static let waiting = Color(red: 0.94, green: 0.66, blue: 0.23)
    static let fine = Color(red: 0.25, green: 0.75, blue: 0.37)

    var body: some View {
        let count = model.attention.count
        NotchMarkDrawing(count: count, choice: model.settings.notchAttention ?? .standard,
                         dot: dot(count: count), chat: model.waitingChat, ear: ear, below: below,
                         identifier: "island.notch")
    }

    /// The colour of the dot: waiting, or how things are.
    private func dot(count: Int) -> Color {
        if count > 0 { return Self.waiting }
        let states = model.snapshots.values.compactMap { $0.card?.state }
        if states.contains(.crit) { return .red }
        if states.contains(.warn) { return Self.waiting }
        return Self.fine
    }
}

/// The ears or the glow themselves, for a count and a choice: beside the real
/// notch, and in Settings → Look, where the person sees them before anything
/// waits.
struct NotchMarkDrawing: View {
    var count: Int
    var choice: NotchAttention
    var dot: Color
    /// Who has waited longest, when its card says: its letters by the dot.
    var chat: SideItem?
    var ear: CGFloat
    var below: CGFloat
    /// `island.notch` on the screen; the preview has its own, so a check of the
    /// panel never takes one for the other.
    var identifier: String

    var body: some View {
        GeometryReader { geometry in
            let notch = CGRect(x: ear, y: 0, width: geometry.size.width - 2 * ear, height: geometry.size.height - below)
            switch choice {
            case .earsWhileWaiting where count > 0, .earsAlways:
                ears(count: count, notch: notch, width: geometry.size.width)
                    .accessibilityElement()
                    .accessibilityIdentifier("\(identifier).ears")
                    .accessibilityLabel(count > 0 ? (chat.map { $0.text + ", " } ?? "") + "\(count)" : "\(count)")
            case .glowAlongTheEdge where count > 0:
                glow(notch: notch)
                    .accessibilityElement()
                    .accessibilityIdentifier("\(identifier).glow")
            default:
                Color.clear
            }
        }
    }

    /// The notch continued sideways, black as it is: a dot and who waits on
    /// the left, how many wait on the right.
    private func ears(count: Int, notch: CGRect, width: CGFloat) -> some View {
        let chat = count > 0 ? chat : nil
        let reach = chat == nil ? NotchMarks.short : ear
        return HStack(spacing: 6) {
            Circle()
                .fill(dot)
                .frame(width: 9, height: 9)
                .shadow(color: count > 0 ? NotchMarkView.waiting.opacity(0.8) : .clear, radius: 4)
            if let chat {
                Text(chat.square)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 17, height: 17)
                    .background(RoundedRectangle(cornerRadius: 4.5).fill(chat.color.map(BarStyle.color) ?? .gray))
            }
            Spacer(minLength: 0)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchMarkView.waiting)
            }
        }
        .padding(.horizontal, chat == nil ? 17 : 12)
        .frame(width: notch.width + 2 * reach, height: notch.height)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).fill(Color.black))
        .position(x: width / 2, y: notch.height / 2)
    }

    /// A glow along the notch's lower edge.
    private func glow(notch: CGRect) -> some View {
        UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
            .stroke(NotchMarkView.waiting, lineWidth: 2)
            .frame(width: notch.width, height: notch.height)
            .shadow(color: NotchMarkView.waiting.opacity(0.9), radius: 5)
            .position(x: notch.midX, y: notch.height / 2)
    }
}
