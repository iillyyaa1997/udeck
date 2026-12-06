import SwiftUI
import UDeckCore

/// The working panel: tabs across the top, a grid of windows below.
struct WorkspaceView: View {
    @Environment(\.strings) private var strings
    @Bindable var shell: ShellState
    var model: DeckModel
    var theme: DeckTheme

    /// **+ Plugin**'s list, open under it.
    @State private var addPluginOpen = false
    /// How wide the tabs are side by side.
    @State private var tabsWidth: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            if let band = shell.band {
                bandBar(band)
            } else {
                Color.clear.frame(height: shell.topOverhang)
            }
            VStack(spacing: theme.rowSpacing) {
                if shell.band == nil { tabBar }
                content
            }
            .padding(.top, shell.band == nil ? theme.panelPadding : theme.rowSpacing)
            .padding([.horizontal, .bottom], theme.panelPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .topTrailing) { addPluginList }
    }

    // MARK: - Tabs

    /// The tabs beside the notch, on its left, and the panel's buttons at the
    /// right edge (Q280 «3»). Both keep their place from the middle when a
    /// tab's own size makes the panel wider or narrower, so that the pointer
    /// stays on the tab it pressed. On a screen without a notch the tabs are
    /// in the middle.
    private func bandBar(_ band: PanelBand) -> some View {
        let width = shell.workspaceSize.width
        return HStack(spacing: band.gap > 0 ? band.gap : theme.panelPadding) {
            if band.gap > 0 {
                tabsThatFit(in: band.side(of: width, inset: theme.panelPadding))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                tabsThatFit(in: width - 2 * (theme.panelPadding + Self.leastControls)).layoutPriority(1)
            }
            controlsThatFit.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, theme.panelPadding)
        .padding(.top, band.hidden)
        .frame(height: band.height)
    }

    /// What the panel's fewest buttons take, with room around them.
    private static let leastControls: CGFloat = 100
    /// What ＋ takes, with the space before it.
    private static let addTabWidth: CGFloat = 32

    /// The tabs side by side or, more than there is room for, scrolled — the
    /// one shown in sight, the last one fading out; ＋ always there. One view
    /// either way: a name being typed keeps its field.
    private func tabsThatFit(in room: CGFloat) -> some View {
        let room = max(0, room - Self.addTabWidth)
        return HStack(spacing: 5) {
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    tabs.fixedSize()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tabsWidth = $0 }
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .frame(width: min(tabsWidth, room))
                .mask {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, tabsWidth > room ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 12)
                    }
                }
                .onAppear { scroll.scrollTo(model.panelTab) }
                .onChange(of: model.panelTab) { scroll.scrollTo(model.panelTab) }
            }
            addTab
        }
    }

    private var controlsThatFit: some View {
        ViewThatFits(in: .horizontal) {
            controls(.all)
            controls(.short)
            controls(.least)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 5) {
            tabs
            addTab
            Spacer(minLength: 8)
            controls(.all)
        }
    }

    private var tabs: some View {
        HStack(spacing: 5) {
            ForEach(model.layout.tabs) { tab in
                tabButton(tab).id(tab.id.uuidString)
            }
            // A card shown as a whole tab has a tab of its own, after the board's.
            ForEach(model.layout.windowsAway.filter { $0.place == .tab }) { window in
                placedTabButton(window).id(window.id.uuidString)
            }
        }
    }

    private var addTab: some View {
        Button {
            shell.onInteract()
            let id = model.addTab(named: "New tab")
            shell.tabRename = ShellState.TabRename(tabID: id, text: "New tab")
        } label: {
            Text("+").font(theme.monoFont).foregroundStyle(theme.dim)
                .padding(.horizontal, 9).padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .help(strings(.tabAdd))
        .accessibilityIdentifier("panel.tab.add")
    }

    @ViewBuilder
    private func tabButton(_ tab: DeckTab) -> some View {
        let isSelected = tab.id == model.layout.selectedTabID && model.tabShown == nil

        if shell.tabRename?.tabID == tab.id {
            // Losing the keyboard commits rather than discards. Clicking away
            // from a half-typed name used to throw it away silently — the only
            // way to keep it was to notice that Return was required.
            TabNameField(text: Binding(
                get: { shell.tabRename?.text ?? tab.name },
                set: { shell.tabRename = ShellState.TabRename(tabID: tab.id, text: $0) }
            ), font: .systemFont(ofSize: theme.textSize), color: NSColor(theme.text)) {
                if shell.tabRename?.tabID == tab.id { commitRename(tab.id) }
            }
                .frame(width: 110)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 9).fill(theme.recess))
                .accessibilityLabel(strings(.tabName))
        } else {
            Button {
                shell.onInteract()
                if isSelected {
                    shell.tabRename = ShellState.TabRename(tabID: tab.id, text: tab.name)
                } else {
                    model.selectTab(tab.id)
                }
            } label: {
                Text(tab.name)
                    .font(theme.bodyFont)
                    .foregroundStyle(isSelected ? theme.text : theme.muted)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 9).fill(theme.selection)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help(isSelected ? strings(.tabClickAgainToRename) : strings(.tabShowThis))
            .accessibilityIdentifier("panel.tab.\(tab.id.uuidString)")
            .contextMenu {
                Button(strings(.tabRename)) {
                    shell.tabRename = ShellState.TabRename(tabID: tab.id, text: tab.name)
                }
                Button(strings(.tabClose), role: .destructive) { model.removeTab(tab.id) }
                    .disabled(model.layout.tabs.count <= 1)
            }
        }
    }

    /// The tab of a card shown as a whole tab: named after it; its
    /// right-click brings it back to its cell.
    private func placedTabButton(_ window: GridWindow) -> some View {
        let isSelected = model.tabShown == window.id
        let name = model.title(of: window)
        return Button {
            shell.onInteract()
            model.selectTabShown(window.id)
        } label: {
            Text(name.count > 28 ? String(name.prefix(27)) + "…" : name)
                .font(theme.bodyFont)
                .foregroundStyle(isSelected ? theme.text : theme.muted)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background {
                    if isSelected { RoundedRectangle(cornerRadius: 9).fill(theme.selection) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tab.placed.\(window.pluginID.rawValue)")
        .contextMenu {
            Button(strings(.placeBringBack(.tab))) { model.show(window.id, in: .card) }
            if model.layout.isApart(window.id) {
                Button(strings(.placeClose)) { model.closePlace(window.id) }
            }
        }
    }

    private func commitRename(_ id: UUID) {
        let trimmed = (shell.tabRename?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { model.renameTab(id, to: trimmed) }
        shell.tabRename = nil
    }

    // MARK: - Controls

    /// The panel's own buttons. Density is not one of them: it is set in
    /// Settings → Look, and a button that only stepped through it was taken
    /// off the panel (the operator, 2026-10-05). Each carries an identifier,
    /// so the lab reads which are there. Beside the notch of a narrow panel
    /// fewer fit: what a key or the menu bar does too goes first.
    private enum Controls { case all, short, least }

    private func controls(_ shown: Controls) -> some View {
        HStack(spacing: 5) {
            addPlugin(short: shown != .all)
            if shown != .least {
                iconButton("arrow.clockwise", help: strings(.controlRefresh), identifier: "panel.refresh") {
                    model.refreshAll(reason: .manual)
                }
            }
            iconButton("gearshape", help: strings(.controlSettings), identifier: "panel.settings") {
                shell.onOpenSettings()
            }
            if shown != .least {
                iconButton("chevron.up", help: strings(.controlSendAway), identifier: "panel.sendAway") {
                    shell.onCollapse()
                }
            }
            iconButton(
                shell.phase == .fullscreen
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right",
                help: shell.phase == .fullscreen ? "Back to the working size" : "Fill the screen",
                identifier: "panel.fullscreen"
            ) {
                shell.onToggleFullscreen()
            }
        }
    }

    private func iconButton(_ symbol: String, help: String, identifier: String,
                            action: @escaping () -> Void) -> some View {
        Button {
            shell.onInteract()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.muted)
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: 7).fill(theme.subtleFill))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(theme.line))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityIdentifier(identifier)
    }

    /// **+ Plugin** (0.8.7): the installed plugins that can run, as the empty
    /// tab lists them, and the one chosen put on the tab showing, in its first
    /// gap. Until 0.8.7 a plugin could be put only on an empty tab: the
    /// operator could not find how to add a second (2026-11-18). A list drawn
    /// in the panel rather than a menu: a SwiftUI `Menu` there made the lab's
    /// accessibility walk of the panel end in an exception (run 44262899356).
    private var usablePlugins: [DiscoveredPlugin] {
        model.plugins.filter { $0.isUsable && $0.manifest != nil }
    }

    @ViewBuilder
    private func addPlugin(short: Bool) -> some View {
        if model.layout.selectedTab != nil, !usablePlugins.isEmpty {
            Button {
                shell.onInteract()
                addPluginOpen.toggle()
            } label: {
                Text(short ? "+" : strings(.controlAddPlugin)).font(theme.chipFont)
                    .foregroundStyle(addPluginOpen ? theme.text : theme.muted)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 7).fill(addPluginOpen ? theme.selection : theme.subtleFill))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(theme.line))
            }
            .buttonStyle(.plain)
            .help(strings(.controlAddPluginHelp))
            .accessibilityIdentifier("panel.addPlugin")
        }
    }

    @ViewBuilder
    private var addPluginList: some View {
        if addPluginOpen, let tabID = model.layout.selectedTab?.id {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(usablePlugins, id: \.id) { plugin in
                    Button {
                        shell.onInteract()
                        addPluginOpen = false
                        if let id = plugin.manifest?.id { model.addWindow(pluginID: id, to: tabID) }
                    } label: {
                        Text(model.displayManifest(for: plugin)?.name ?? plugin.folderName)
                            .font(theme.bodyFont).foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("panel.addPlugin.\(plugin.manifest?.id.rawValue ?? plugin.folderName)")
                }
            }
            .padding(5)
            .frame(width: 220)
            .background(RoundedRectangle(cornerRadius: 10).fill(theme.windowFill))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line))
            .shadow(radius: 8)
            .padding(.top, shell.band?.height ?? shell.topOverhang + theme.panelPadding + 30)
            .padding(.trailing, theme.panelPadding + 120)
            .onExitCommand { addPluginOpen = false }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if let shown = model.tabShown, model.layout.window(withID: shown)?.window.place == .tab {
            PlacedCard(model: model, theme: theme, windowID: shown, shell: shell)
        } else if let tab = model.layout.selectedTab {
            if tab.windows.isEmpty {
                EmptyDeckView(model: model, theme: theme, tabID: tab.id, shell: shell)
            } else {
                DeckGridView(model: model, theme: theme, tab: tab, shell: shell)
            }
        } else {
            EmptyDeckView(model: model, theme: theme, tabID: nil, shell: shell)
        }
    }
}
