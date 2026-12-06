import AppKit
import SwiftUI
import UDeckCore

/// A card's side (the release after 0.9.39; the operator's variant 8, Q246):
/// a rail of squares on the card's left, 42 points wide, that the person
/// drags wider into a list — names and marks first, then each one's note,
/// last line and the buttons of what waits, the modes and a search field.
/// The width is uDeck's, kept per window; what is in it is the plugin's.
struct SideRailView: View {
    let side: CardSide
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    /// How wide it is now: the window keeps it.
    @Binding var width: CGFloat
    /// How wide it may get: half the card, or more over a narrow one.
    let widest: CGFloat
    let send: (ResidentEvent) -> Void
    let onWidthChosen: (CGFloat) -> Void
    let onToggle: () -> Void
    /// ▦: the board, when the side has one.
    let onBoard: () -> Void
    @Environment(\.strings) private var strings

    @State private var unfolded: Set<String> = []
    @State private var query = ""

    private var shown: CGFloat { SideLayout.shown(width, widest: widest) }

    var body: some View {
        HStack(spacing: 0) {
            content
                .frame(width: shown)
                .clipped()
            SideHandle(theme: theme, pluginID: pluginID, width: $width, widest: widest, onWidthChosen: onWidthChosen,
                       onToggle: onToggle)
                .help(strings(.sideDragToWiden))
        }
        .background(theme.recess.opacity(0.55))
        .background { nextKey }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("side.\(pluginID.rawValue)")
    }

    /// ⌥↓: the next one waiting, while the card is in front.
    @ViewBuilder
    private var nextKey: some View {
        if let next = side.next {
            Button("") { send(.press(id: next)) }
                .keyboardShortcut(.downArrow, modifiers: .option)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch SideLayout.of(shown) {
        case .rail:
            SideRail(side: side, theme: theme, pluginID: pluginID, unfolded: $unfolded, send: send, onBoard: onBoard)
        case .names, .full:
            SideList(side: side, theme: theme, pluginID: pluginID, full: SideLayout.of(shown) == .full,
                     unfolded: $unfolded, query: $query, send: send, onBoard: onBoard)
        }
    }
}

/// The list's type at the panel's text size (Q299 «2», 12-06: «текст слишком
/// мелкий» — it was 10.5 to 12 whatever the size chosen): at 13.5, names
/// 13.5, lines and headings 12, notes 11.5; at 12, about what it was.
struct SideType {
    let name, line, heading, part, note, caption, search, mode, button, square: CGFloat

    init(_ textSize: CGFloat, full: Bool) {
        name = textSize
        line = textSize - 1.5
        heading = textSize - 1.5
        part = textSize - 2
        note = textSize - 2
        caption = textSize - 3.5
        search = textSize - 0.5
        mode = textSize - 1
        button = textSize - 1.5
        square = (textSize + (full ? 14.5 : 10.5)).rounded()
    }
}

// MARK: - The handle

private struct SideHandle: View {
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    @Binding var width: CGFloat
    let widest: CGFloat
    let onWidthChosen: (CGFloat) -> Void
    let onToggle: () -> Void

    @State private var start: CGFloat?
    @State private var hovering = false

    var body: some View {
        Rectangle()
            .fill(theme.line.opacity(hovering || start != nil ? 1 : 0.5))
            .frame(width: 1)
            .overlay {
                Capsule().fill(theme.dim.opacity(hovering || start != nil ? 0.9 : 0.45))
                    .frame(width: 3, height: 28)
            }
            .frame(width: 7)
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let from = start ?? width
                        if start == nil { start = width }
                        width = min(max(from + drag.translation.width, SideLayout.railWidth), max(widest, SideLayout.railWidth))
                    }
                    .onEnded { _ in
                        start = nil
                        let settled = SideLayout.settled(width, widest: widest)
                        withAnimation(.easeOut(duration: 0.15)) { width = settled }
                        onWidthChosen(settled)
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { onToggle() })
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("side.\(pluginID.rawValue).handle")
    }
}

// MARK: - The rail

private struct SideRail: View {
    let side: CardSide
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    @Binding var unfolded: Set<String>
    let send: (ResidentEvent) -> Void
    let onBoard: () -> Void
    @Environment(\.strings) private var strings

    var body: some View {
        VStack(spacing: 6) {
            ScrollView(.vertical) {
                VStack(spacing: 6) {
                    ForEach(Array(side.sections.enumerated()), id: \.offset) { index, section in
                        sectionView(section, key: SideLayout.key(section, index), first: index == 0)
                    }
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
            buttons
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func sectionView(_ section: SideSection, key: String, first: Bool) -> some View {
        SideRailHeading(section: section, theme: theme, first: first)
        if section.folded == true, !unfolded.contains(key), !section.items.isEmpty {
            Button { unfolded.insert(key) } label: {
                Text("＋\(section.items.count)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.dim)
                    .frame(width: 26, height: 16)
                    .background(RoundedRectangle(cornerRadius: 4).fill(theme.line.opacity(0.6)))
            }
            .buttonStyle(.plain)
            .help(strings(.sideUnfold(count: section.items.count)))
            .accessibilityIdentifier("side.\(pluginID.rawValue).unfold.\(key)")
        } else {
            ForEach(section.items, id: \.id) { item in
                SidePeekSquare(item: item, theme: theme, pluginID: pluginID, send: send)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            ForEach(side.buttons ?? [], id: \.id) { button in
                Button { send(.press(id: button.id)) } label: {
                    Text(button.short ?? String(button.label.prefix(1)))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.muted)
                        .frame(width: 28, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(button.label)
                .accessibilityIdentifier("side.\(pluginID.rawValue).button.\(button.id)")
            }
            if side.board != nil {
                Button(action: onBoard) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.muted)
                        .frame(width: 28, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(strings(.sideBoardOpen))
                .accessibilityIdentifier("side.\(pluginID.rawValue).board.open")
            }
        }
    }
}

/// Over a section's squares on the rail: its short word in its tone, a
/// group's letter on its colour, or a thin line.
private struct SideRailHeading: View {
    let section: SideSection
    let theme: DeckTheme
    let first: Bool

    var body: some View {
        if let short = section.short, !short.isEmpty {
            if let color = section.color, short.count <= 2 {
                Text(short)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 13)
                    .background(RoundedRectangle(cornerRadius: 3).fill(BarStyle.color(color)))
                    .padding(.top, first ? 0 : 4)
            } else {
                Text(short)
                    .font(.system(size: 7.5, weight: .semibold))
                    .foregroundStyle(section.tone.map { BarStyle.color($0, theme) } ?? theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, first ? 0 : 4)
            }
        } else if !first {
            Rectangle().fill(theme.line).frame(width: 22, height: 1).padding(.vertical, 2)
        }
    }
}

// MARK: - A square

extension SideItem {
    /// Its letters and colour alone: no state, group's corner or outline on its square.
    var bare: SideItem { SideItem(id: id, text: text, code: code, color: color, ask: ask) }
}

/// A chat's square: two letters on its group's colour, a group letter in
/// its corner, its state on the other, outlined when it is the one shown.
struct SideSquare: View {
    let item: SideItem
    let theme: DeckTheme
    var size: CGFloat = 28

    var body: some View {
        Text(item.square)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.25).fill(fill))
            .overlay(alignment: .topLeading) { corner }
            .overlay(alignment: .bottomTrailing) { mark }
            .padding(2)
            .overlay {
                if item.selected == true {
                    RoundedRectangle(cornerRadius: size * 0.25 + 2).strokeBorder(theme.accent, lineWidth: 2)
                }
            }
    }

    private var fill: Color { item.color.map(BarStyle.color) ?? theme.dim }

    @ViewBuilder
    private var corner: some View {
        if let corner = item.corner, !corner.isEmpty {
            Text(String(corner.prefix(1)))
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 11, height: 11)
                .background(RoundedRectangle(cornerRadius: 3).fill(item.cornerColor.map(BarStyle.color) ?? fill))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(theme.windowFill, lineWidth: 1))
                .offset(x: -4, y: -4)
        }
    }

    @ViewBuilder
    private var mark: some View {
        switch item.mark {
        case .run:
            Text("✻")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(theme.ok)
                .shadow(color: theme.windowFill, radius: 1)
                .offset(x: 5, y: 5)
        case .some(let tone):
            Circle()
                .fill(tone == .idle ? theme.dim : BarStyle.color(tone, theme))
                .frame(width: 8, height: 8)
                .overlay(Circle().strokeBorder(theme.windowFill, lineWidth: 1.5))
                .offset(x: 3, y: 3)
        case .none:
            EmptyView()
        }
    }
}

/// A square that is pressed to open its chat and, the pointer resting on
/// it, says what it is and what waits in it — answered there.
private struct SidePeekSquare: View {
    let item: SideItem
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    let send: (ResidentEvent) -> Void

    @State private var peeking = false
    @State private var over = SidePeekOver()

    var body: some View {
        Button { send(.press(id: item.id)) } label: {
            SideSquare(item: item, theme: theme)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let actions = item.actions, !actions.isEmpty {
                ActionsMenu(actions: actions) { send(.press(id: $0)) }
            }
        }
        .onHover { inside in
            over.square = inside
            settle()
        }
        .popover(isPresented: $peeking, arrowEdge: .trailing) {
            SidePeek(item: item, theme: theme) { event in
                peeking = false
                send(event)
            }
            .onHover { inside in
                over.peek = inside
                settle()
            }
        }
        .accessibilityLabel(item.text)
        .accessibilityIdentifier("side.\(pluginID.rawValue).item.\(item.id)")
    }

    /// Opens a moment after the pointer comes, and closes a moment after it
    /// has left both the square and the peek — so it can be crossed into.
    private func settle() {
        let wanted = over.square || over.peek
        let delay: Duration = wanted ? .milliseconds(350) : .milliseconds(250)
        over.generation += 1
        let generation = over.generation
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard over.generation == generation else { return }
            if peeking != wanted { peeking = wanted }
        }
    }
}

/// Where the pointer is, kept in a box: hover changes it without redrawing.
private final class SidePeekOver {
    var square = false
    var peek = false
    var generation = 0
}

/// What a square says when the pointer rests on it: its name and note, its
/// last line, and what waits in it with its buttons.
private struct SidePeek: View {
    let item: SideItem
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SideSquare(item: item, theme: theme, size: 18)
                Text(item.text)
                    .font(theme.bodyFont.weight(.semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if let note = item.note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(item.tone.map { BarStyle.color($0, theme) } ?? theme.dim)
                }
            }
            if let line = item.line, !line.isEmpty, item.ask == nil {
                Text(line)
                    .font(theme.bodyFont)
                    .foregroundStyle(theme.muted)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let ask = item.ask {
                AskRowView(ask: ask, theme: theme, send: send)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 7).strokeBorder(theme.warn.opacity(0.5)))
            }
        }
        .padding(12)
        .frame(width: 340, alignment: .leading)
        // The popover in the panel's appearance, not the system's (lab
        // 11-30: a dark panel's light text on the system's light popover).
        .preferredColorScheme(theme.colorScheme)
    }
}

// MARK: - The list

private struct SideList: View {
    let side: CardSide
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    let full: Bool
    @Binding var unfolded: Set<String>
    @Binding var query: String
    let send: (ResidentEvent) -> Void
    let onBoard: () -> Void
    @Environment(\.strings) private var strings

    private var type: SideType { SideType(theme.textSize, full: full) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if full { top }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 2) {
                    // Parts under their sections, the pinned headed (Q288 «1», Q289 «1»).
                    let shown = SideLayout.nested(SideLayout.filtered(side, query: full ? query : ""))
                    ForEach(Array(shown.enumerated()), id: \.offset) { index, one in
                        if one.pinsBegin {
                            Text(strings(.sidePinned).uppercased())
                                .font(.system(size: type.caption, weight: .semibold))
                                .tracking(0.5)
                                .foregroundStyle(theme.dim)
                                .padding(.horizontal, 4).padding(.top, 4)
                                .accessibilityIdentifier("side.\(pluginID.rawValue).pinned")
                        }
                        SideListSection(section: one.section, key: SideLayout.key(one.section, index), theme: theme,
                                        pluginID: pluginID, full: full, searching: !query.isEmpty && full,
                                        part: one.part, count: one.count, unfolded: $unfolded, send: send)
                        if one.pinsEnd {
                            PinsEndLine()
                                .stroke(theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                .frame(height: 1)
                                .padding(.horizontal, 4).padding(.vertical, 3)
                        }
                    }
                }
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.never)
            SideListButtons(side: side, theme: theme, pluginID: pluginID, full: full, send: send, onBoard: onBoard)
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var top: some View {
        if let search = side.search {
            TextField(search, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: type.search))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(theme.windowFill.opacity(0.7)))
                .padding(.horizontal, 8)
                .accessibilityIdentifier("side.\(pluginID.rawValue).search")
        }
        if let modes = side.modes, modes.count > 1 {
            // In a frame, the chosen filled blue as «Да» is, the other
            // readable (Q299 «2», page 82-mockups/21 variant 2).
            HStack(spacing: 2) {
                ForEach(modes, id: \.id) { mode in
                    let chosen = mode.id == side.mode
                    Button { send(.press(id: mode.id)) } label: {
                        Text(mode.label)
                            .font(.system(size: type.mode, weight: chosen ? .semibold : .regular))
                            .foregroundStyle(chosen ? Color.white : theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(chosen ? Color.accentColor : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("side.\(pluginID.rawValue).mode.\(mode.id)")
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.recess.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
            .padding(.horizontal, 8)
        }
    }
}

/// The line after the pinned sections: across, through its middle.
private struct PinsEndLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

private struct SideListSection: View {
    let section: SideSection
    let key: String
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    let full: Bool
    let searching: Bool
    /// A part of the section above (Q289 «1»): indented, a smaller heading.
    var part = false
    /// Its items and its parts'.
    var count: Int? = nil
    @Binding var unfolded: Set<String>
    let send: (ResidentEvent) -> Void

    private var type: SideType { SideType(theme.textSize, full: full) }

    private var folded: Bool { section.folded == true && !unfolded.contains(key) && !searching }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading
                .contentShape(Rectangle())
                .contextMenu {
                    if let actions = section.actions, !actions.isEmpty {
                        ActionsMenu(actions: actions) { send(.press(id: $0)) }
                    }
                }
            if !folded {
                ForEach(section.items, id: \.id) { item in
                    SideListRow(item: item, theme: theme, pluginID: pluginID, full: full, send: send)
                }
            }
        }
        .padding(.leading, part ? 14 : 0)
        .padding(.bottom, part ? 2 : 4)
    }

    private var heading: some View {
        HStack(spacing: 4) {
            if section.folded == true, !searching {
                Button {
                    if unfolded.contains(key) { unfolded.remove(key) } else { unfolded.insert(key) }
                } label: {
                    Text((folded ? "▸ " : "▾ ") + section.title + " · \(section.items.count)")
                        .font(.system(size: type.heading, weight: .medium))
                        .foregroundStyle(theme.dim)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("side.\(pluginID.rawValue).unfold.\(key)")
            } else {
                if part {
                    // A part's mark: a dot of its colour, not a letter.
                    RoundedRectangle(cornerRadius: 2)
                        .fill(section.color.map { BarStyle.color($0) } ?? theme.dim)
                        .frame(width: 7, height: 7)
                } else if let color = section.color, let short = section.short, short.count <= 2 {
                    Text(short)
                        .font(.system(size: type.heading - 3, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: type.heading + 2.5, height: type.heading + 1.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(BarStyle.color(color)))
                }
                if section.pinned == true {
                    Image(systemName: "pin.fill")
                        .font(.system(size: type.heading - 2))
                        .foregroundStyle(Color.yellow.opacity(0.9))
                        .accessibilityLabel("📌")
                }
                Text(section.title)
                    .font(.system(size: part ? type.part : type.heading, weight: part ? .medium : .semibold))
                    .foregroundStyle(section.tone.map { BarStyle.color($0, theme) } ?? theme.muted)
                    .lineLimit(1)
                    // Found by its title: the lab right-clicks a heading.
                    .accessibilityIdentifier("side.\(pluginID.rawValue).section.\(section.title)")
                Text("· \(count ?? section.items.count)")
                    .font(.system(size: part ? type.part : type.heading))
                    .foregroundStyle(theme.dim)
                    .accessibilityIdentifier("side.\(pluginID.rawValue).count.\(section.title)")
            }
            Spacer(minLength: 4)
            if full, let note = section.note {
                Text(note).font(.system(size: type.note)).foregroundStyle(theme.dim).lineLimit(1)
            }
            if full, let button = section.button {
                Button { send(.press(id: button.id)) } label: {
                    Text(button.short ?? button.label).font(.system(size: type.button)).foregroundStyle(theme.muted)
                }
                .buttonStyle(.plain)
                .help(button.label)
                .accessibilityIdentifier("side.\(pluginID.rawValue).button.\(button.id)")
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }
}

private struct SideListRow: View {
    let item: SideItem
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    let full: Bool
    let send: (ResidentEvent) -> Void

    @State private var hovering = false

    private var type: SideType { SideType(theme.textSize, full: full) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            SideSquare(item: SideItem(id: item.id, text: item.text, code: item.code, color: item.color,
                                      corner: item.corner, cornerColor: item.cornerColor, mark: item.mark),
                       theme: theme, size: type.square)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if item.pinned == true {
                        Image(systemName: "pin.fill")
                            .font(.system(size: type.name - 3))
                            .foregroundStyle(Color.yellow.opacity(0.9))
                            .accessibilityLabel("📌")
                    }
                    Text(item.text)
                        .font(.system(size: type.name, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if full, let note = item.note {
                        Text(note)
                            .font(.system(size: type.note))
                            .foregroundStyle(item.tone.map { BarStyle.color($0, theme) } ?? theme.dim)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                if full, let line = item.line, !line.isEmpty {
                    Text(line)
                        .font(.system(size: type.line))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }
                if full, let ask = item.ask, !ask.buttons.isEmpty {
                    SideAskButtons(ask: ask, theme: theme, send: send)
                }
            }
            .padding(.top, full ? 1 : 3)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7).fill(background))
        .contentShape(Rectangle())
        .onTapGesture { send(.press(id: item.id)) }
        .contextMenu {
            if let actions = item.actions, !actions.isEmpty {
                ActionsMenu(actions: actions) { send(.press(id: $0)) }
            }
        }
        .onHover { hovering = $0 }
        .help(full ? "" : item.text + (item.note.map { " · " + $0 } ?? ""))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("side.\(pluginID.rawValue).item.\(item.id)")
    }

    private var background: Color {
        if item.selected == true { return theme.accent.opacity(0.45) }
        return hovering ? theme.line.opacity(0.5) : .clear
    }
}

/// The buttons of what waits in a chat, under its row: answered there.
private struct SideAskButtons: View {
    let ask: AskRow
    let theme: DeckTheme
    let send: (ResidentEvent) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ask.buttons, id: \.id) { button in
                if button.primary == true {
                    Button(button.label) { send(.press(id: button.id)) }
                        .buttonStyle(.borderedProminent).controlSize(theme.textSize >= 13 ? .small : .mini)
                        .accessibilityIdentifier("side.ask.\(button.id)")
                } else {
                    Button(button.label) { send(.press(id: button.id)) }
                        .buttonStyle(.bordered).controlSize(theme.textSize >= 13 ? .small : .mini)
                        .accessibilityIdentifier("side.ask.\(button.id)")
                }
            }
        }
        // The system draws these: in the panel's appearance, not the Mac's.
        .environment(\.colorScheme, theme.colorScheme)
        .padding(.top, 2)
    }
}

private struct SideListButtons: View {
    let side: CardSide
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    let full: Bool
    let send: (ResidentEvent) -> Void
    let onBoard: () -> Void
    @Environment(\.strings) private var strings

    var body: some View {
        let buttons = side.buttons ?? []
        if !buttons.isEmpty || side.board != nil {
            HStack(spacing: 10) {
                ForEach(buttons, id: \.id) { button in
                    Button { send(.press(id: button.id)) } label: {
                        Text(full ? [button.short, button.label].compactMap { $0 }.joined(separator: " ")
                                  : (button.short ?? button.label))
                            .font(.system(size: theme.textSize - 1.5))
                            .foregroundStyle(theme.muted)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help(button.label)
                    .accessibilityIdentifier("side.\(pluginID.rawValue).button.\(button.id)")
                }
                if side.board != nil {
                    Button(action: onBoard) {
                        HStack(spacing: 4) {
                            Image(systemName: "square.grid.2x2").font(.system(size: theme.textSize - 2.5))
                            if full { Text(strings(.sideBoardOpen)).font(.system(size: theme.textSize - 1.5)).lineLimit(1) }
                        }
                        .foregroundStyle(theme.muted)
                    }
                    .buttonStyle(.plain)
                    .help(strings(.sideBoardOpen))
                    .accessibilityIdentifier("side.\(pluginID.rawValue).board.open")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        }
    }
}

// MARK: - The board

/// All of a side's items on a board over the card (variant 9): a column a
/// section — a folded one under «Ещё N» at the bottom of the one before —
/// each item a card with its line and the buttons of what waits in it. A
/// click on one presses it and closes the board.
struct SideBoardView: View {
    let side: CardSide
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    let send: (ResidentEvent) -> Void
    let close: () -> Void
    @Environment(\.strings) private var strings

    @State private var query = ""
    @State private var unfolded: Set<String> = []

    /// The columns: each section that is not folded, with the folded ones
    /// after it.
    private var columns: [(section: SideSection, folded: [SideSection])] {
        var columns: [(section: SideSection, folded: [SideSection])] = []
        for section in SideLayout.filtered(side, query: query) {
            if section.folded == true, query.isEmpty, !columns.isEmpty {
                columns[columns.count - 1].folded.append(section)
            } else {
                columns.append((section, []))
            }
        }
        return columns
    }

    var body: some View {
        let columns = columns
        VStack(alignment: .leading, spacing: 8) {
            head
            // As wide as the card whatever the columns take: sixteen groups
            // pushed the title, the search and ✕ past its edge, with no way to
            // scroll to them (the operator, 12-03).
            GeometryReader { room in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: SideLayout.boardGap) {
                        ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                            SideBoardColumn(section: column.section, folded: column.folded, key: "\(index)", theme: theme,
                                            pluginID: pluginID, unfolded: $unfolded, send: pressed)
                                .frame(width: SideLayout.boardColumn(of: columns.count, on: room.size.width))
                        }
                    }
                    .frame(height: room.size.height, alignment: .topLeading)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Over everything on the card, the rail too: nothing shows through.
        // The panel is glass and its fills see-through: a thick material
        // under the board's own.
        .background(theme.windowFill)
        .background(SideMaterial(theme: theme))
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("side.\(pluginID.rawValue).board")
    }

    private var head: some View {
        HStack(spacing: 8) {
            Text((side.board ?? "") + " · \(side.items.count)")
                .font(theme.titleFont)
                .foregroundStyle(theme.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let search = side.search {
                TextField(search, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: 200)
                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.recess))
                    .accessibilityIdentifier("side.\(pluginID.rawValue).board.search")
            }
            Button { close() } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.muted)
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(strings(.sideBoardClose))
            .accessibilityIdentifier("side.\(pluginID.rawValue).board.close")
        }
    }

    /// A press on the board: an item opens and the board goes; a button of
    /// an ask is answered and the board stays.
    private func pressed(_ event: ResidentEvent, opens: Bool) {
        send(event)
        if opens { close() }
    }
}

private struct SideBoardColumn: View {
    let section: SideSection
    let folded: [SideSection]
    let key: String
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    @Binding var unfolded: Set<String>
    let send: (ResidentEvent, Bool) -> Void
    @Environment(\.strings) private var strings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(section.parent.map { $0 + " › " + section.title } ?? section.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(section.tone.map { BarStyle.color($0, theme) } ?? theme.muted)
                    .lineLimit(1)
                Text("· \(section.items.count)").font(.system(size: 11)).foregroundStyle(theme.dim)
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(section.items, id: \.id) { item in
                        SideBoardCard(item: item, theme: theme, pluginID: pluginID, send: send)
                    }
                    ForEach(Array(folded.enumerated()), id: \.offset) { index, more in
                        let moreKey = key + "·\(index)"
                        if unfolded.contains(moreKey) {
                            ForEach(more.items, id: \.id) { item in
                                SideBoardCard(item: item, theme: theme, pluginID: pluginID, send: send)
                            }
                        } else {
                            Button { unfolded.insert(moreKey) } label: {
                                Text("▸ " + strings(.sideBoardMore(count: more.items.count)))
                                    .font(.system(size: 10.5)).foregroundStyle(theme.dim)
                            }
                            .buttonStyle(.plain)
                            .help(more.title)
                            .accessibilityIdentifier("side.\(pluginID.rawValue).board.more.\(moreKey)")
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct SideBoardCard: View {
    let item: SideItem
    let theme: DeckTheme
    let pluginID: PluginIdentifier
    let send: (ResidentEvent, Bool) -> Void

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                SideSquare(item: SideItem(id: item.id, text: item.text, code: item.code, color: item.color,
                                          corner: item.corner, cornerColor: item.cornerColor, mark: item.mark),
                           theme: theme, size: 18)
                Text(item.text)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let note = item.note {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(item.tone.map { BarStyle.color($0, theme) } ?? theme.dim)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            if let line = item.line, !line.isEmpty {
                Text(line)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let ask = item.ask, !ask.buttons.isEmpty {
                SideAskButtons(ask: ask, theme: theme) { send($0, false) }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(hovering ? theme.line.opacity(0.6) : theme.recess))
        .overlay {
            if item.selected == true { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.accent, lineWidth: 1.5) }
        }
        .contentShape(Rectangle())
        .onTapGesture { send(.press(id: item.id), true) }
        .onHover { hovering = $0 }
        .contextMenu {
            if let actions = item.actions, !actions.isEmpty {
                ActionsMenu(actions: actions) { send(.press(id: $0), false) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("side.\(pluginID.rawValue).board.item.\(item.id)")
    }
}

/// A thick material in the panel's own appearance — light ink, a dark one —
/// not the system's: the board and a floating list are drawn over the card
/// with it, nothing showing through (lab 11-30: the system's light material
/// under a dark panel's light text).
struct SideMaterial: View {
    let theme: DeckTheme

    var body: some View {
        Rectangle()
            .fill(.thickMaterial)
            .environment(\.colorScheme, theme.colorScheme)
    }
}

// MARK: - A row no wider than the card

/// A row never wider than what it is offered: a title line or a bar of
/// badges wider than what is left beside a widened side is cut at the
/// edge, not made the width of the whole column — which would lay the feed
/// and the field out wider than the card too, the send button cut (lab
/// 11-30). Only beside a side: elsewhere the plugin draws to its card.
struct WidthCap: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(proposal)
        guard let width = proposal.width, width.isFinite else { return size }
        return CGSize(width: min(size.width, width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: proposal.height))
    }
}

private struct CapsRowsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The card is drawn beside a side: its rows are no wider than it.
    var capsRows: Bool {
        get { self[CapsRowsKey.self] }
        set { self[CapsRowsKey.self] = newValue }
    }
}

extension View {
    /// No wider than offered, when `caps`.
    @ViewBuilder
    func widthCapped(_ caps: Bool) -> some View {
        if caps { WidthCap { self } } else { self }
    }
}
