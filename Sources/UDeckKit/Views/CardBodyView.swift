import SwiftUI
import UDeckCore

/// Draws a card.
///
/// The host owns every pixel here. A plugin says "a meter at 0.32 labelled
/// week"; it does not say what a meter looks like. That is what makes a panel
/// of plugins from different authors read as one application, and what lets the
/// density setting mean something for plugins nobody has seen yet.
struct CardBodyView: View {
    /// The card's own space: a field's suggestions measure the room above it in it.
    static let space = "udeck.card.body"
    /// How tall the card's feed is: the room a field's suggestions can take.
    /// Kept in a box, not as state: the panel's spring changes it on every
    /// frame, and as state it redrew the whole card each time — the panel
    /// opened in jerks (the operator, 11-27: «анимация очень резкая»).
    @State private var room = CardRoom()

    var card: Card
    var presentation: CardPresentation
    var theme: DeckTheme
    var pluginID: PluginIdentifier
    /// The window, or the place apart, the card is drawn in: what the person
    /// does on it is told to the plugin as done there.
    var windowID: UUID? = nil
    var model: DeckModel
    @Bindable var shell: ShellState
    /// The card's first row is a bar the window draws as its title line.
    var skipsLeadingBar = false
    @Environment(\.strings) private var strings
    /// Beside a side: rows no wider than the card (`WidthCap`).
    @Environment(\.capsRows) private var capsRows

    @State private var actionProblem: String?

    /// Stale values are shown at reduced contrast so that "old" is visible at a
    /// glance rather than only on inspection.
    private var contentOpacity: Double {
        switch presentation.freshness {
        case .fresh: 1
        case .stale: 0.55
        case .silent, .neverSpoke: 0.4
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.rowSpacing) {
            if case .stale = presentation.freshness, let note = presentation.note {
                Text(note)
                    .font(theme.chipFont)
                    .foregroundStyle(theme.dim)
            }

            ForEach(CardRowKeys.keyed(skipsLeadingBar ? Array(card.rows.dropFirst()) : card.rows), id: \.key) { keyed in
                placed(keyed.row)
            }
            .opacity(contentOpacity)
            // A click on a row's own control — a menu opening, the field taking
            // the keyboard — holds a peek too; the control still gets it.
            .simultaneousGesture(TapGesture().onEnded { shell.onInteract() })
            // Its look, for the feed and the field (the release after 0.9.38).
            .environment(\.cardLook, card.look)

            // A run that failed while these values are still fresh is said
            // here at once, under them, and goes with the next good run
            // (Q128); its whole standard error is in Settings.
            if let failed = model.failureOnAFreshCard(for: pluginID) {
                failedRun(failed)
            }

            if !card.actions.isEmpty {
                actions
            }

            if let actionProblem {
                Text(actionProblem)
                    .font(theme.chipFont)
                    .foregroundStyle(theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .coordinateSpace(name: CardBodyView.space)
    }

    /// A row as the card places it: the feed taking the height left, the
    /// field its own over the feed's room, the others their own height —
    /// no wider than the card beside a side (`WidthCap`).
    @ViewBuilder
    private func placed(_ row: CardRow) -> some View {
        if case .feed = row {
            rowView(row).frame(maxHeight: .infinity).layoutPriority(-1)
                .background(GeometryReader { geometry in
                    Color.clear
                        .onAppear { room.feedHeight = geometry.size.height }
                        .onChange(of: geometry.size.height) { _, height in room.feedHeight = height }
                })
        } else if case .input = row {
            // Its suggestions take their room from the feed's.
            rowView(row).fixedSize(horizontal: false, vertical: true).zIndex(1)
                .environment(\.cardRoom, room)
        } else {
            rowView(row).fixedSize(horizontal: false, vertical: true).widthCapped(capsRows)
        }
    }

    private func failedRun(_ failed: FailureOnAFreshCard) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(strings(.cardLastRunFailed(at: Clock.text(failed.failedAt, strings), reason: failed.reason)))
                .font(theme.chipFont)
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("card.\(pluginID.rawValue).lastRunFailed")
            Text(strings(.cardShowingValuesFrom(Clock.text(failed.valuesFrom, strings))))
                .font(theme.chipFont)
                .foregroundStyle(theme.dim)
                .accessibilityIdentifier("card.\(pluginID.rawValue).valuesFrom")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(theme.warn.opacity(0.16)))
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(_ row: CardRow) -> some View {
        rowView(row, theme: theme)
    }

    /// A row in `theme`: the card's own, or — in a badge's details — the same
    /// with everything in the proportional font.
    @ViewBuilder
    private func rowView(_ row: CardRow, theme: DeckTheme) -> some View {
        switch row {
        case .text(let value):
            Text(value)
                .font(theme.bodyFont)
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)

        case .keyValue(let kv):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(kv.label).font(theme.monoFont).foregroundStyle(theme.muted)
                Spacer(minLength: 6)
                Text(kv.value)
                    .font(theme.monoFont)
                    .monospacedDigit()
                    .foregroundStyle(kv.state.map(theme.color(for:)) ?? theme.text)
            }

        case .meter(let meter) where meter.parts != nil:
            PartedMeter(meter: meter, theme: theme)

        case .meter(let meter) where meter.inline == true:
            InlineMeter(meter: meter, theme: theme)

        case .meter(let meter):
            VStack(alignment: .leading, spacing: 4) {
                if meter.label != nil || meter.caption != nil {
                    HStack {
                        Text(meter.label ?? "").font(theme.monoFont).foregroundStyle(theme.muted)
                        Spacer(minLength: 6)
                        Text(meter.caption ?? "")
                            .font(theme.monoFont).monospacedDigit().foregroundStyle(theme.text)
                    }
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.recess)
                        Capsule()
                            .fill(meter.state.map(theme.color(for:)) ?? theme.accent)
                            .frame(width: max(0, geometry.size.width * meter.value))
                    }
                }
                .frame(height: 5)
            }

        case .list(let items):
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(spacing: 9) {
                        if let icon = item.icon {
                            Image(systemName: theme.symbol(for: icon))
                                .font(.system(size: 9))
                                .foregroundStyle(theme.color(for: icon))
                                .frame(width: 12)
                        }
                        Text(item.text)
                            .font(theme.monoFont)
                            .foregroundStyle(item.state.map(theme.color(for:)) ?? theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        if let note = item.note {
                            Text(note).font(theme.chipFont).foregroundStyle(theme.dim).lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                    if index < items.count - 1 {
                        Rectangle().fill(theme.line).frame(height: 1)
                    }
                }
            }

        case .spark(let spark) where spark.style == "area":
            AreaSpark(spark: spark, theme: theme)

        case .spark(let spark):
            VStack(alignment: .leading, spacing: 4) {
                SparkView(values: spark.values, theme: theme)
                    .frame(height: theme.gridRowHeight * 0.7)
                if let caption = spark.caption {
                    Text(caption).font(theme.chipFont).foregroundStyle(theme.dim)
                }
            }

        case .table(let table):
            TableRowsView(table: table, theme: theme)

        case .log(let lines):
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(theme.chipFont)
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: theme.windowCornerRadius - 4).fill(theme.recess))

        case .canvas(let canvas):
            // Described by the format so that adding it later cannot break
            // existing plugins, and deliberately not drawn in this version.
            // When it arrives it will be drawn inside a frame like this one, so
            // that a card drawing itself can never pass as one uDeck drew.
            VStack(alignment: .leading, spacing: 3) {
                Text(strings(.cardOwnDrawing))
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.dim)
                Text(strings(.cardKindNotDrawn(kind: canvas.kind)))
                    .font(theme.chipFont)
                    .foregroundStyle(theme.muted)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(theme.recess))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )

        case .chips(let items):
            ChipsRowView(items: items, theme: theme, send: send)
        case .feed(let entries):
            FeedRowView(entries: entries, theme: theme, send: send)
                // A web page's link opens in the browser; any other — a file
                // the plugin linked — is the plugin's to open (0.9.27).
                .environment(\.openURL, OpenURLAction { url in
                    if let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
                        return .systemAction
                    }
                    send(.link(url: url.absoluteString, keys: FeedLinks.keys(NSEvent.modifierFlags)))
                    return .handled
                })
                // A link's menu on a right-click (Q205 «1»): the plugin told
                // as a click with keys held; the path put in the card's field.
                .environment(\.feedLinkActions, FeedLinkActions(
                    open: { url, keys in send(.link(url: url.absoluteString, keys: keys)) },
                    put: fieldKey.map { key in
                        { path in Drafts.shared.change(key) { $0.text = FeedLinkMenu.put(path, after: $0.text) } }
                    },
                    openPage: { url in
                        shell.onInteract()
                        PageWindows.shared.show(url, look: PageLook(theme: theme, strings: strings, chat: chat), beside: shownAt,
                                                overThePanel: shell.phase.isVisible)
                    }))
        case .ask(let ask):
            AskRowView(ask: ask, theme: theme, send: send)
        case .input(let input):
            InputRowView(input: input, theme: theme, send: send,
                         plugin: pluginID.rawValue, window: windowID?.uuidString ?? "",
                         openSettings: { [pluginID, shell] group in shell.onOpenPluginSettings(pluginID, group) })
        case .bar(let bar):
            BarRowView(bar: bar, theme: theme, send: send) { rows in
                AnyView(VStack(alignment: .leading, spacing: theme.rowSpacing) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in rowView(row, theme: theme.inProportion) }
                })
            }

        case .group(let group):
            // One of several like things on a tile of its own: an account and
            // its limits (12-05, the operator's «1»).
            GroupTile(group: group, theme: theme) { rows in
                AnyView(VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in rowView(row, theme: theme) }
                })
            }

        case .figure(let figure):
            FigureRow(figure: figure, theme: theme)

        case .heading(let text):
            Text(text).font(theme.smallFont.weight(.semibold)).foregroundStyle(theme.dim)
                .textCase(.uppercase).tracking(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                .accessibilityIdentifier("row.heading")

        case .actions(let actions):
            ActionRows(actions: actions, theme: theme, send: send)

        case .facts(let facts):
            FactTiles(facts: facts, theme: theme)

        case .note(let note):
            NoteRow(note: note, theme: theme)

        case .unsupported(let kind):
            // Kept rather than dropped: a hole in a card with no explanation is
            // a bug report waiting to happen.
            Text(strings(.cardUnsupportedRow(kind: kind)))
                .font(theme.chipFont)
                .foregroundStyle(theme.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The chat the card shows, as its side says it.
    private var chat: SideItem? {
        card.side?.sections.lazy.flatMap(\.items).first { $0.selected == true }?.bare
    }

    /// Where the card is on the screen: the panel, or the window it is in.
    private var shownAt: CGRect {
        let inside = shell.panelRect
        guard !inside.isEmpty, let panel = NSApp.windows.first(where: { $0 is DeckPanel })?.frame else {
            return NSApp.keyWindow?.frame ?? .zero
        }
        return CGRect(x: panel.minX + inside.minX, y: panel.maxY - inside.maxY, width: inside.width, height: inside.height)
    }

    /// Where the card's field keeps what is written in it (`InputRowView`'s
    /// draft): a feed link's path is put there. Nil for a card with no field.
    private var fieldKey: String? {
        let input = card.rows.lazy.compactMap { row -> InputRow? in
            if case .input(let input) = row { input } else { nil }
        }.first
        return input.map { FieldDrafts.key($0, plugin: pluginID.rawValue, window: windowID?.uuidString ?? "") }
    }

    /// What the person did on a resident plugin's row, told to the plugin —
    /// and to the panel, as an interaction: a peek someone works in is held,
    /// as a click anywhere else in it holds it. A row's own controls take
    /// their clicks, and a choice made in a menu's popover is made in a
    /// window of its own, so neither reaches the panel's click.
    private func send(_ event: ResidentEvent) {
        shell.onInteract()
        model.residentEvent(pluginID, event, in: windowID)
    }

    // MARK: - Actions

    private var actions: some View {
        HStack(spacing: 7) {
            // Keyed by position, not by content: a card may legitimately carry
            // two buttons with the same label and command, and identity by
            // content makes them collide.
            ForEach(Array(card.actions.enumerated()), id: \.offset) { index, action in
                Button(action.label) {
                    shell.onInteract()
                    run(action)
                }
                .buttonStyle(GhostButtonStyle(theme: theme))
                .help(action.run.joined(separator: " "))
                // By position, as the buttons are kept: what the lab presses.
                .accessibilityIdentifier("card.\(pluginID.rawValue).action.\(index)")
            }
            Spacer(minLength: 0)
        }
    }

    /// Runs an action, after asking when the plugin said to ask.
    ///
    /// The confirmation is the plugin author's call, but the permission is not:
    /// the host runs the command, and it refuses when this plugin was never
    /// granted the right to run it.
    private func run(_ action: CardAction) {
        if let question = action.confirm {
            let alert = NSAlert()
            alert.messageText = action.label
            alert.informativeText = question + "\n\n" + action.run.joined(separator: " ")
            alert.alertStyle = .warning
            alert.addButton(withTitle: strings(.actionRun))
            alert.addButton(withTitle: strings(.actionCancel))
            // The panel sits at the status-bar level, so an ordinary alert
            // would open behind the thing that asked the question.
            guard AboveThePanel.runModal(alert.window, { alert.runModal() }) == .alertFirstButtonReturn else { return }
        }
        actionProblem = model.run(action, from: pluginID)
    }
}

/// A bar sparkline.
///
/// Draws exactly the numbers the producer sent and stores nothing. uDeck keeps
/// no history of its own in this version — and when it does, this row's shape
/// must not change, so that plugins written today keep working.
struct SparkView: View {
    var values: [Double]
    var theme: DeckTheme

    var body: some View {
        GeometryReader { geometry in
            let maximum = values.max() ?? 1
            let minimum = min(0, values.min() ?? 0)
            let span = max(maximum - minimum, 0.0001)
            let count = max(values.count, 1)
            let spacing: CGFloat = 2
            let barWidth = max(1, (geometry.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))

            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(theme.sparkline)
                        .frame(
                            width: barWidth,
                            height: max(1, geometry.size.height * (value - minimum) / span)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }
}

/// A small table. Wide content scrolls sideways inside the window rather than
/// stretching it: a window's width belongs to the grid, not to its contents.
struct TableRowsView: View {
    var table: CardTable
    var theme: DeckTheme

    var body: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    ForEach(Array(table.columns.enumerated()), id: \.offset) { _, column in
                        Text(column.title.uppercased())
                            .font(.system(size: 8, weight: .regular, design: .monospaced))
                            .foregroundStyle(theme.dim)
                            .frame(minWidth: 40, alignment: column.align == .trailing ? .trailing : .leading)
                    }
                }
                .padding(.bottom, 5)

                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 12) {
                        ForEach(Array(row.enumerated()), id: \.offset) { index, cell in
                            Text(cell)
                                .font(theme.chipFont)
                                .monospacedDigit()
                                .foregroundStyle(theme.text)
                                .frame(
                                    minWidth: 40,
                                    alignment: table.columns.indices.contains(index)
                                        && table.columns[index].align == .trailing ? .trailing : .leading
                                )
                        }
                    }
                    .padding(.vertical, 4)
                    .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
                }
            }
        }
        .scrollIndicators(.never)
    }
}

/// What a card measures of itself for its rows — its feed's height, the
/// room a field's suggestions take from — kept where writing it redraws
/// nothing: it changes on every frame the panel opens.
@MainActor
final class CardRoom {
    var feedHeight: CGFloat = 0
}

extension EnvironmentValues {
    /// The card's measures, for a field's suggestions; nil outside a card.
    @Entry var cardRoom: CardRoom? = nil
}

/// The modifiers held as a feed's link is clicked, by name.
enum FeedLinks {
    static func keys(_ flags: NSEvent.ModifierFlags) -> [String] {
        var keys: [String] = []
        if flags.contains(.command) { keys.append("command") }
        if flags.contains(.option) { keys.append("option") }
        if flags.contains(.shift) { keys.append("shift") }
        if flags.contains(.control) { keys.append("control") }
        return keys
    }
}

/// A meter made of parts (0.9.32): one bar, each part its share of it in its
/// tone, the rest of it empty, and under it a line for each part — its colour,
/// its label and its note.
struct PartedMeter: View {
    let meter: MeterRow
    let theme: DeckTheme

    private static let palette: [CardTone] = [.warn, .info, .run, .ok, .wait, .idle]

    private func color(_ part: MeterPart, _ index: Int) -> Color {
        BarStyle.color(part.tone ?? Self.palette[index % Self.palette.count], theme)
    }

    var body: some View {
        let parts = meter.parts ?? []
        VStack(alignment: .leading, spacing: 5) {
            if meter.label != nil || meter.caption != nil {
                HStack {
                    Text(meter.label ?? "").font(theme.bodyFont.weight(.semibold)).foregroundStyle(theme.text)
                    Spacer(minLength: 6)
                    Text(meter.caption ?? "").font(theme.monoFont).monospacedDigit().foregroundStyle(theme.muted)
                }
            }
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        Rectangle().fill(color(part, index)).frame(width: max(0, geometry.size.width * part.value))
                    }
                    Spacer(minLength: 0)
                }
                .background(theme.recess)
                .clipShape(Capsule())
            }
            .frame(height: 8)
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 2).fill(color(part, index)).frame(width: 9, height: 9)
                    Text(part.label).font(theme.smallFont).foregroundStyle(theme.text).lineLimit(1)
                    Spacer(minLength: 6)
                    if let note = part.note {
                        Text(note).font(theme.smallFont).monospacedDigit().foregroundStyle(theme.muted)
                    }
                }
            }
        }
    }
}
