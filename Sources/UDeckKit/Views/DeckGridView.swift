import SwiftUI
import UDeckCore

/// A tab's windows, laid out on the 12-column grid.
///
/// Positions and sizes are cells, never points: the panel is one width on the
/// laptop screen and another on the external one, and an arrangement stored in
/// points would be wrong the moment the operator undocks. The conversion to
/// points happens here and nowhere else.
struct DeckGridView: View {
    /// The name of the space every drag in the grid is measured in. Shared with
    /// `DeckWindowView`, which is where the gestures actually live.
    static let dragSpace = "deck.grid"

    var model: DeckModel
    var theme: DeckTheme
    var tab: DeckTab
    @Bindable var shell: ShellState

    /// The window being dragged or resized, and where it would land. Held
    /// locally so the grid can preview the move without writing a layout file
    /// on every frame.
    @State private var draft: Draft?
    /// Where the pointer last was over the grid's free space: the cell a
    /// right-click's **Add plugin** puts the plugin at.
    @State private var pointer: CGPoint?
    @Environment(\.strings) private var strings

    private struct Draft: Equatable {
        var id: UUID
        var column: Int
        var row: Int
        var width: Int
        var height: Int
        var isResizing: Bool
        /// Resized to end over the panel's bottom, with nothing under it.
        var isShort = false
        /// Drawn down to the panel's bottom still: only its width is dragged.
        var reachesBottom = false
    }

    var body: some View {
        GeometryReader { geometry in
            let metrics = GridMetrics(
                contentWidth: geometry.size.width,
                columns: model.layout.columns,
                rowHeight: GridMetrics.rowHeight(available: geometry.size.height, rows: committedRows,
                                                 nominal: theme.gridRowHeight, spacing: theme.gridSpacing),
                spacing: theme.gridSpacing,
                available: geometry.size.height
            )

            ScrollView(.vertical) {
                ZStack(alignment: .topLeading) {
                    ForEach(windows) { window in
                        let placed = draftApplied(to: window)
                        if window.place.isAway {
                            // Shown elsewhere: the cell keeps its place and says where it went.
                            AwaySlot(model: model, theme: theme, window: window, title: model.awayTitle(of: window),
                                     onInteract: { shell.onInteract() })
                                .frame(width: metrics.width(cells: placed.width), height: metrics.height(cells: placed.height))
                                .contentShape(Rectangle())
                                .onTapGesture { shell.onInteract() }
                                .offset(x: metrics.x(column: placed.column), y: metrics.y(row: placed.row))
                        } else {
                        DeckWindowView(
                            model: model,
                            theme: theme,
                            window: window,
                            tabID: tab.id,
                            shell: shell,
                            isMoving: draft?.id == window.id,
                            onDragChanged: { translation in
                                update(window: window, translation: translation, metrics: metrics, resizing: false)
                            },
                            onResizeChanged: { translation in
                                update(window: window, translation: translation, metrics: metrics, resizing: true)
                            },
                            onGestureEnded: commit
                        )
                        .frame(
                            width: metrics.width(cells: placed.width),
                            height: height(of: window, metrics)
                        )
                        .offset(
                            x: metrics.x(column: placed.column),
                            y: metrics.y(row: placed.row)
                        )
                        .onChange(of: rowsShown(window, metrics), initial: true) { _, rows in
                            model.cardShows(rows, for: window.id)
                        }
                        .zIndex(draft?.id == window.id ? 1 : 0)
                        }
                    }
                }
                .frame(
                    maxWidth: .infinity,
                    minHeight: max(geometry.size.height, metrics.height(cells: max(1, totalRows))),
                    alignment: .topLeading
                )
                // The free space between and below the windows: right-clicked,
                // **Add plugin** puts a plugin at the cell under the pointer
                // (0.8.7); a window's own right-click is its own menu. On the
                // grid itself — a transparent layer of its own under the
                // windows made the lab's accessibility walk of the panel end in
                // an exception (run 44263870523; without it, 44263874858, none).
                //
                // The menu is AppKit's, made at the right-click (`HoverMenus`):
                // a SwiftUI context menu is made again whenever the grid is
                // drawn again — and the panel is drawn again all the time while
                // chats work — so the open **Add plugin ›** list closed and
                // opened under the pointer (12-07: «появляется то исчезает и
                // просто моргает»).
                .contentShape(Rectangle())
                .onContinuousHover(coordinateSpace: .named(DeckGridView.dragSpace)) { phase in
                    switch phase {
                    case .active(let point):
                        pointer = point
                        HoverMenus.offer("grid.\(tab.id)", menu(at: point, metrics, over: cards(metrics)))
                    case .ended:
                        HoverMenus.withdraw("grid.\(tab.id)")
                    }
                }
                .onTapGesture(coordinateSpace: .named(DeckGridView.dragSpace)) { point in
                    EmptySpaceClick.isBetween(cards(metrics), point) ? shell.onInteract() : shell.onEmptySpace()
                }
                // The space a drag is measured in, and the reason it is named.
                //
                // A `DragGesture` with no coordinate space reports translation
                // in the space of the view it is attached to — and the view a
                // window's drag is attached to is the window, which moves as the
                // drag snaps it from cell to cell. Every snap therefore changed
                // the number the snap was computed from, by exactly the distance
                // it had just moved, and the window shook between two cells for
                // as long as it was held. Measured against the grid, which does
                // not move, the translation means what it says.
                .coordinateSpace(name: DeckGridView.dragSpace)
                .animation(.easeOut(duration: 0.12), value: draft)
            }
            .scrollIndicators(.never)
            .onAppear { model.boardColumnWidth(metrics.columnWidth) }
            .onChange(of: metrics.columnWidth) { _, width in model.boardColumnWidth(width) }
        }
    }

    /// Where the tab's cards are, in the grid's space.
    private func cards(_ metrics: GridMetrics) -> [CGRect] {
        windows.map { CGRect(x: metrics.x(column: $0.column), y: metrics.y(row: $0.row),
                             width: metrics.width(cells: $0.width), height: height(of: $0, metrics)) }
    }

    /// Whether a window goes down to the panel's bottom, whatever its rows.
    private func reachesBottom(_ window: GridWindow) -> Bool {
        model.conversations.contains(window.id) && GridRows.reachesBottom(window, among: windows)
    }

    /// How tall a window is drawn: its rows — or down to the panel's bottom,
    /// unless it is being moved, or made taller or shorter, itself.
    private func height(of window: GridWindow, _ metrics: GridMetrics) -> CGFloat {
        let own = metrics.height(cells: draftApplied(to: window).height)
        let reaches = draft?.id == window.id ? draft?.reachesBottom == true : reachesBottom(window)
        return reaches ? max(own, metrics.available - metrics.y(row: window.row)) : own
    }

    /// The rows from a window's top down to the panel's bottom.
    private func room(_ window: GridWindow, _ metrics: GridMetrics) -> Int {
        metrics.rows(forHeight: metrics.available - metrics.y(row: window.row) + metrics.spacing)
    }

    /// The rows a window at rest takes: its own, or as many as there are down
    /// to the panel's bottom.
    private func rowsShown(_ window: GridWindow, _ metrics: GridMetrics) -> Int {
        reachesBottom(window) ? max(window.height, room(window, metrics)) : window.height
    }

    /// The free space's menu at `point` — **Add plugin ›** and the plugins
    /// that can run — or none over a card, whose own menu it is, or with no
    /// plugin to add. Made when asked, at the right-click, from what is there
    /// then; nothing redraws it while it is open.
    private func menu(at point: CGPoint, _ metrics: GridMetrics, over cards: [CGRect]) -> () -> NSMenu? {
        let tabID = tab.id
        let dark = theme.colorScheme == .dark
        return { [model, shell, strings] in
            guard !cards.contains(where: { $0.contains(point) }) else { return nil }
            let usable = model.plugins.filter { $0.isUsable && $0.manifest != nil }
            guard !usable.isEmpty else { return nil }
            let list = NSMenu()
            for plugin in usable {
                guard let id = plugin.manifest?.id else { continue }
                let name = model.displayManifest(for: plugin)?.name ?? plugin.folderName
                list.addItem(ActionMenuItem(title: name, identifier: "panel.addPluginHere.\(id.rawValue)") {
                    shell.onInteract()
                    let cell = GridCell.at(x: point.x, y: point.y, columnWidth: metrics.columnWidth,
                                           rowHeight: metrics.rowHeight, spacing: metrics.spacing, columns: metrics.columns)
                    model.addWindow(pluginID: id, to: tabID, at: cell)
                })
            }
            let add = NSMenuItem(title: strings(.controlAddPluginHere), action: nil, keyEquivalent: "")
            add.identifier = NSUserInterfaceItemIdentifier("panel.addPluginHere")
            add.setAccessibilityIdentifier("panel.addPluginHere")
            add.submenu = list
            let menu = NSMenu()
            // In the panel's appearance, not the Mac's: a dark panel's menu dark.
            menu.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            menu.addItem(add)
            return menu
        }
    }

    private var windows: [GridWindow] {
        model.layout.tabs.first { $0.id == tab.id }?.windows ?? []
    }

    /// The tab's rows as laid out, without a drag in flight: the row height
    /// follows these, so a window dragged taller does not shrink every row
    /// under the pointer.
    private var committedRows: Int {
        windows.map { $0.row + $0.height }.max() ?? 1
    }

    private var totalRows: Int {
        windows.map { window in
            let placed = draftApplied(to: window)
            return placed.row + placed.height
        }.max() ?? 1
    }

    /// A window's position, with the in-flight drag applied if it is the one
    /// being moved.
    private func draftApplied(to window: GridWindow) -> (column: Int, row: Int, width: Int, height: Int) {
        guard let draft, draft.id == window.id else {
            return (window.column, window.row, window.width, window.height)
        }
        return (draft.column, draft.row, draft.width, draft.height)
    }

    private func update(window: GridWindow, translation: CGSize, metrics: GridMetrics, resizing: Bool) {
        let columns = model.layout.columns
        let hints = model.plugin(withID: window.pluginID)?.manifest?.window ?? WindowHints()

        if resizing {
            let width = clamp(
                window.width + metrics.columns(forWidth: translation.width),
                min: max(1, hints.minimumWidth), max: columns - window.column
            )
            let reaches = reachesBottom(window)
            let under = windows.contains { $0.id != window.id && $0.row >= window.row + window.height && $0.columnRange.overlaps(window.columnRange) }
            let height = GridRows.dragged(
                window, by: metrics.rows(forHeight: translation.height), room: under ? 0 : room(window, metrics), reaching: reaches,
                within: max(1, hints.minimumHeight)...max(hints.minimumHeight, DeckLayout.maximumWindowHeight)
            )
            draft = Draft(id: window.id, column: window.column, row: window.row,
                          width: width, height: height.rows, isResizing: true, isShort: height.isShort,
                          reachesBottom: reaches && height.rows == window.height && height.isShort == (window.isShort == true))
        } else {
            let column = clamp(
                window.column + metrics.columns(forWidth: translation.width),
                min: 0, max: columns - window.width
            )
            let row = max(0, window.row + metrics.rows(forHeight: translation.height))
            draft = Draft(id: window.id, column: column, row: row,
                          width: window.width, height: window.height, isResizing: false)
        }
    }

    private func commit() {
        guard let draft else { return }
        shell.onInteract()
        model.place(
            windowID: draft.id, in: tab.id,
            column: draft.column, row: draft.row,
            width: draft.width, height: draft.height,
            isShort: draft.isResizing ? draft.isShort : nil
        )
        self.draft = nil
    }

    private func clamp(_ value: Int, min lower: Int, max upper: Int) -> Int {
        Swift.min(Swift.max(value, lower), Swift.max(lower, upper))
    }
}

/// Converts between cells and points. One place, so the grid and the drag
/// arithmetic can never disagree about where a cell is.
struct GridMetrics {
    var contentWidth: CGFloat
    var columns: Int
    var rowHeight: CGFloat
    var spacing: CGFloat
    /// The panel's height for the cards.
    var available: CGFloat

    var columnWidth: CGFloat {
        max(1, (contentWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    func x(column: Int) -> CGFloat { CGFloat(column) * (columnWidth + spacing) }
    func y(row: Int) -> CGFloat { CGFloat(row) * (rowHeight + spacing) }
    func width(cells: Int) -> CGFloat { CGFloat(cells) * columnWidth + CGFloat(cells - 1) * spacing }
    func height(cells: Int) -> CGFloat { CGFloat(cells) * rowHeight + CGFloat(cells - 1) * spacing }

    /// How many whole columns a horizontal drag covers. Rounding rather than
    /// truncating means a window follows the cursor instead of lagging half a
    /// cell behind it.
    func columns(forWidth width: CGFloat) -> Int {
        Int((width / (columnWidth + spacing)).rounded())
    }

    func rows(forHeight height: CGFloat) -> Int {
        Int((height / (rowHeight + spacing)).rounded())
    }

    /// The row height that shows a tab's `rows` in `available` points (`GridRows`).
    static func rowHeight(available: CGFloat, rows: Int, nominal: CGFloat, spacing: CGFloat) -> CGFloat {
        GridRows.height(available: available, rows: rows, nominal: nominal, spacing: spacing)
    }
}
