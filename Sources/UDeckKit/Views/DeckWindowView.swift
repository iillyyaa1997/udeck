import SwiftUI
import UDeckCore

/// One window in the grid: a title bar the host draws, and a body the plugin
/// fills.
///
/// The frame is always the host's. A plugin supplies rows, or — one day —
/// its own drawing, and either way it is drawn inside this chrome. That is what
/// keeps a panel of plugins from anyone looking like a collection of unrelated
/// applications.
struct DeckWindowView: View {
    @Environment(\.strings) private var strings
    var model: DeckModel
    var theme: DeckTheme
    var window: GridWindow
    var tabID: UUID
    @Bindable var shell: ShellState
    var isMoving: Bool
    var onDragChanged: (CGSize) -> Void
    var onResizeChanged: (CGSize) -> Void
    var onGestureEnded: () -> Void
    /// Shown away from its cell — a whole tab, a window of its own, a mini
    /// window (`PlacedCard`): its size is its place's, so it has no grip, and
    /// its title line does not move it about the board.
    var isPlaced = false

    @State private var isHovering = false
    /// **Reinstall** was pressed over a folder holding something of the
    /// operator's: the warning is up, saying this, and the next press
    /// reinstalls while it is still what is there (`ShownPlace`).
    @State private var confirmingReinstall: ShownPlace.Place?
    /// How wide its side is: the rail, or a list the person widened it to —
    /// kept per window (the release after 0.9.39).
    @State private var sideWidth: CGFloat = SideLayout.railWidth
    @State private var sideRead = false
    /// ▦: the side's board over the card (variant 9).
    @State private var boardOpen = false

    private var manifest: PluginManifest? { model.displayManifest(withID: window.pluginID) }
    private var presentation: CardPresentation { model.presentation(for: window) }
    private var showsConversation: Bool {
        presentation.card?.rows.contains { if case .feed = $0 { true } else { false } } == true
    }

    var body: some View {
        // The window is its cell's size, whatever it holds: laid out over a
        // shape of the cell's size, what does not fit is cut at the window's
        // own edge — never the window pushed past its cell, as an 8-row
        // conversation was on 11-26, its top or its bottom out of the panel.
        Color.clear
            .overlay(alignment: .topLeading) { content }
            .background(
                RoundedRectangle(cornerRadius: theme.windowCornerRadius).fill(theme.windowFill)
            )
            .overlay(RoundedRectangle(cornerRadius: theme.windowCornerRadius).strokeBorder(theme.line))
            .clipShape(RoundedRectangle(cornerRadius: theme.windowCornerRadius))
            .overlay(alignment: .bottomTrailing) { if !isPlaced { resizeGrip } }
            .opacity(isMoving ? 0.85 : 1)
            .onHover { isHovering = $0 }
            .onChange(of: showsConversation, initial: true) { _, shows in
                if shows { model.conversations.insert(window.id) }
            }
            // A click on the card is the card's, never the panel's empty space.
            .contentShape(Rectangle())
            .onTapGesture { shell.onInteract() }
            .contextMenu {
                Button(strings(.cardRefreshNow)) { model.refresh(window.pluginID) }
                PlaceMenuItems(model: model, window: window)
                Button(strings(.cardRemoveFromTab), role: .destructive) {
                    model.removeWindow(window.id, from: tabID)
                }
            }
    }

    /// The card's side, when it has one and runs.
    private var side: CardSide? {
        guard case .allowed = model.launchDecision(for: window.pluginID) else { return nil }
        return presentation.card?.side
    }

    @ViewBuilder
    private var content: some View {
        if let side {
            GeometryReader { geometry in
                sided(side, size: geometry.size)
            }
            .onAppear(perform: readSideWidth)
        } else {
            main
        }
    }

    /// A narrow card keeps the rail's room and draws a widened list over its
    /// feed; a wide one makes room for it, up to half of it.
    private func sided(_ side: CardSide, size: CGSize) -> some View {
        // Beside the content while that keeps room enough; over it when not.
        let over = SideLayout.floats(sideWidth, cardWidth: size.width)
        let widest = size.width < 2 * SideLayout.contentRoom ? size.width - 48 : size.width / 2
        let drawn = SideLayout.shown(sideWidth, widest: widest)
        let floating = over && sideWidth > SideLayout.railWidth
        let leading = (over ? SideLayout.railWidth : drawn) + 7
        let model = model, id = window.id, theme = theme
        return ZStack(alignment: .topLeading) {
            // Its own width, what is left of the card: what will not fit is
            // cut at its edge, never pushed past the window's (lab 11-30).
            main.environment(\.capsRows, true)
                .frame(width: max(size.width - leading, 0), height: size.height, alignment: .topLeading)
                .clipped()
                .padding(.leading, leading)
            sideRail(side, widest: widest)
                .frame(width: drawn + 7)
                .frame(maxHeight: .infinity)
                // Floating over the feed of a narrow card: nothing of it
                // shows through (the panel's fills are see-through).
                .background { if floating { SideMaterial(theme: theme) } }
                .shadow(color: .black.opacity(floating ? 0.35 : 0), radius: 8)
            // The plugin is told what is left beside it (`sideTakes`).
            Color.clear.frame(width: 0, height: 0)
                .onAppear { model.sideLeaves(size.width - leading, theme: theme, for: id) }
                .onChange(of: size.width - leading) { _, now in model.sideLeaves(now, theme: theme, for: id) }
            if boardOpen, side.board != nil {
                SideBoardView(side: side, theme: theme, pluginID: window.pluginID,
                              send: { event in
                                  shell.onInteract()
                                  model.residentEvent(window.pluginID, event, in: window.id)
                              },
                              close: { boardOpen = false })
            }
        }
    }

    private func sideRail(_ side: CardSide, widest: CGFloat) -> some View {
        SideRailView(side: side, theme: theme, pluginID: window.pluginID, width: $sideWidth, widest: widest,
                     send: { event in
                         shell.onInteract()
                         model.residentEvent(window.pluginID, event, in: window.id)
                     },
                     onWidthChosen: { keepSideWidth($0) },
                     onToggle: {
                         let to = SideLayout.toggled(sideWidth, last: sideOpened, widest: widest)
                         withAnimation(.easeOut(duration: 0.18)) { sideWidth = to }
                         keepSideWidth(to)
                     },
                     onBoard: {
                         shell.onInteract()
                         boardOpen = true
                     })
    }

    private var sideKey: String { "udeck.side.width." + window.id.uuidString }
    private var sideOpenedKey: String { "udeck.side.opened." + window.id.uuidString }
    private var sideOpened: CGFloat? {
        let value = UserDefaults.standard.double(forKey: sideOpenedKey)
        return value > 0 ? value : nil
    }

    private func readSideWidth() {
        guard !sideRead else { return }
        sideRead = true
        let kept = UserDefaults.standard.double(forKey: sideKey)
        if kept > 0 { sideWidth = kept }
    }

    private func keepSideWidth(_ width: CGFloat) {
        UserDefaults.standard.set(Double(width), forKey: sideKey)
        if width > SideLayout.railWidth { UserDefaults.standard.set(Double(width), forKey: sideOpenedKey) }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: theme.rowSpacing) {
            header
                // The window's size belongs to the grid, so a card with more to
                // say than fits must scroll — not squeeze the title out of the
                // frame, which is what an unconstrained stack does.
                .layoutPriority(1)

            if presentation.card?.hasFeed == true, case .allowed = model.launchDecision(for: window.pluginID) {
                // A conversation card: the feed scrolls inside, and what is
                // under it — the question, the field to answer in — stays in
                // view. Inside the window's own scroll a feed would be laid
                // out whole and push the field out of sight.
                body(for: presentation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView(.vertical) {
                    body(for: presentation)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollIndicators(.never)
            }
        }
        .padding(theme.windowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // A region of the panel's surface, not a second slab of material on top
        // of it. Each card used to make its own glass, which meant each one
        // asked the system for its own coat of tint — so the things inside the
        // panel came out a different colour from the panel, whichever way the
        // tint was set. One material, once, and a card is drawn on it (`body`).
    }

    // MARK: - Header

    /// A run that failed while the card is still fresh, when the card is what
    /// the window shows: the dot by the name says so at once (Q128), and the
    /// card's own line says when and why (`CardBodyView`).
    private var failureOnTheCard: FailureOnAFreshCard? {
        guard case .present = model.presence(of: window.pluginID),
              case .allowed = model.launchDecision(for: window.pluginID),
              presentation.card != nil else { return nil }
        return model.failureOnAFreshCard(for: window.pluginID)
    }

    /// The bar a card opens with, drawn as this title line (`Card.leadingBar`)
    /// — unless the window was given a name of its own, which stays.
    private var headerBar: BarRow? {
        guard window.title == nil, case .allowed = model.launchDecision(for: window.pluginID) else { return nil }
        return presentation.card?.leadingBar
    }

    private var header: some View {
        HStack(spacing: 8) {
            if failureOnTheCard != nil {
                Circle()
                    .fill(theme.warn)
                    .frame(width: 7, height: 7)
                    .accessibilityElement()
                    .accessibilityLabel(strings(.cardLastRunFailedDot))
                    .accessibilityIdentifier("card.\(window.pluginID.rawValue).failedDot")
                    .help(strings(.cardLastRunFailedDot))
            }
            if let bar = headerBar {
                BarRowView(bar: bar, theme: theme) { event in
                    shell.onInteract()
                    model.residentEvent(window.pluginID, event, in: window.id)
                }
                .widthCapped(side != nil)
                .simultaneousGesture(TapGesture().onEnded { shell.onInteract() })
            } else {
                Text(window.title ?? presentation.card?.title ?? manifest?.name ?? window.pluginID.rawValue)
                    .font(theme.titleFont)
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
            }

            // Code nobody verified — a branch's or a pull request's copy —
            // says so on its window too, not only in Settings: the card is
            // where its output is read and trusted.
            if model.cardSaysUnverified(window.pluginID) {
                Label(strings(.pluginMarkUnverified), systemImage: "exclamationmark.triangle")
                    .font(theme.chipFont)
                    .foregroundStyle(theme.warn)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityIdentifier("card.\(window.pluginID.rawValue).unverified")
            }

            if headerBar == nil { Spacer(minLength: 0) }

            if headerBar == nil, let chip = presentation.card?.chip {
                Text(chip)
                    .font(theme.chipFont)
                    .foregroundStyle(theme.color(for: presentation.state))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(theme.chipFill(for: presentation.state)))
            }

            staleBadge

            PlaceButton(model: model, theme: theme, window: window, onInteract: { shell.onInteract() })
        }
        .fixedSize(horizontal: false, vertical: true)
        // The header is the handle: dragging anywhere else would fight with a
        // card's own scrolling and selection.
        .contentShape(Rectangle())
        .gesture(
            // Measured in the grid's space, not the window's own — the window
            // moves while it is being dragged, and a drag measured against
            // something the drag is moving reports a translation that shrinks
            // by exactly what it just achieved. See `DeckGridView.dragSpace`.
            DragGesture(minimumDistance: 3, coordinateSpace: .named(DeckGridView.dragSpace))
                .onChanged { onDragChanged($0.translation) }
                .onEnded { _ in onGestureEnded() },
            isEnabled: !isPlaced
        )
        .help(isPlaced ? "" : strings(.cardDragToMove))
    }

    /// Says out loud when a card is older than it claims to be.
    ///
    /// Without this a stale "everything is fine" is indistinguishable from a
    /// current one, which is the failure that quietly retires a panel like this.
    @ViewBuilder
    private var staleBadge: some View {
        switch presentation.freshness {
        case .fresh:
            EmptyView()
        case .stale, .silent, .neverSpoke:
            Image(systemName: "clock.badge.questionmark")
                .font(.system(size: 10))
                .foregroundStyle(theme.dim)
                .help(presentation.note ?? "no fresh data")
        }
    }

    // MARK: - Body

    @ViewBuilder
    private func body(for presentation: CardPresentation) -> some View {
        switch model.presence(of: window.pluginID) {
        case .present:
            card(for: presentation)
        case .broken(let problems, let reinstallable):
            missing(problems: problems, reinstallable: reinstallable)
        case .missing(let reinstallable):
            missing(problems: [], reinstallable: reinstallable)
        }
    }

    /// A window whose plugin is not here to run. It stays where it is and says
    /// so — windows are never removed because a plugin is missing — with
    /// **Reinstall** when uDeck installed it and the official catalogue is on,
    /// and **Remove from tab** always.
    private func missing(problems: [String], reinstallable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if problems.isEmpty {
                note(strings(.windowNotInPluginsFolder(id: window.pluginID.rawValue,
                                                       path: model.pluginsDirectoryDisplayPath)), tint: theme.warn)
            } else {
                note(strings(.windowWillNotRun(id: window.pluginID.rawValue)), tint: theme.warn)
                ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                    Text(problem)
                        .font(theme.chipFont)
                        .foregroundStyle(theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // What **Reinstall** puts back, when that is code nobody verified:
            // a pull request's or a branch's copy, named.
            if reinstallable, let says = model.reinstallSays(window.pluginID) {
                note(strings(says), tint: theme.dim)
                    .accessibilityIdentifier("window.\(window.pluginID.rawValue).reinstallSays")
            }
            if let shown = confirmingReinstall {
                // The same warning, by the same rule, as every other button
                // that replaces a folder: something of the operator's goes to
                // the Trash (`OperatorsWork`); of a link, only the link.
                note(strings(PlaceWarning.replacingCopy(id: window.pluginID.rawValue, version: shown.arriving ?? "",
                                                        link: shown.link.map { model.displayPath($0) })),
                     tint: theme.warn)
            }
            HStack(spacing: 8) {
                if reinstallable {
                    Button(strings(.windowReinstall)) {
                        shell.onInteract()
                        if case .ask(let now) = model.reinstall(window.pluginID.rawValue, shown: confirmingReinstall) {
                            confirmingReinstall = now
                        } else {
                            confirmingReinstall = nil
                        }
                    }
                    .buttonStyle(GhostButtonStyle(theme: theme))
                }
                Button(strings(.cardRemoveFromTab)) {
                    shell.onInteract()
                    model.removeWindow(window.id, from: tabID)
                }
                .buttonStyle(GhostButtonStyle(theme: theme))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("window.\(window.pluginID.rawValue).missing")
    }

    @ViewBuilder
    private func card(for presentation: CardPresentation) -> some View {
        switch model.launchDecision(for: window.pluginID) {
        case .awaitingDecision where model.folderWouldNotHash(window.pluginID):
            // Held to its tree, and its folder would not hash: nothing can be
            // decided for it, and it says so rather than waiting in silence.
            note(strings(.permissionsFolderUnreadable(name: manifest?.name ?? window.pluginID.rawValue)), tint: theme.warn)
        case .awaitingDecision where model.waitsForItsTree(window.pluginID):
            // Code held to its tree is asked about once its folder is hashed,
            // a moment after the plugins folder is read: never before.
            note(presentation.note ?? "no data yet", tint: theme.dim)
        case .awaitingDecision(let pending):
            PermissionRequestView(
                model: model, theme: theme, pluginID: window.pluginID,
                manifest: manifest, pending: pending, tree: model.consentTree(for: window.pluginID),
                source: model.requiredSource(for: window.pluginID), shell: shell
            )
        case .refused(let denied):
            note("Not running: you declined \(denied.map(\.summary).joined(separator: ", "))", tint: theme.warn)
        case .disabled:
            note("Switched off", tint: theme.dim)
        case .allowed:
            if let card = presentation.card {
                CardBodyView(card: card, presentation: presentation, theme: theme,
                             pluginID: window.pluginID, windowID: window.id, model: model, shell: shell,
                             skipsLeadingBar: headerBar != nil)
            } else {
                note(presentation.note ?? "no data yet", tint: theme.dim)
            }
        }
    }

    private func note(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(theme.bodyFont)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Resize

    private var resizeGrip: some View {
        Image(systemName: "arrow.down.right")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(theme.grip(hovering: isHovering))
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
            .gesture(
                // Same reasoning as the header's drag: the grip is in the
                // corner of the thing it is resizing, so it moves with every
                // cell the resize gains.
                DragGesture(minimumDistance: 2, coordinateSpace: .named(DeckGridView.dragSpace))
                    .onChanged { onResizeChanged($0.translation) }
                    .onEnded { _ in onGestureEnded() }
            )
            .help(strings(.cardDragToResize))
    }
}
