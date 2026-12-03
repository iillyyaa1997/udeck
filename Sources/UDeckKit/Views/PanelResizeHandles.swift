import AppKit
import SwiftUI
import UDeckCore

/// How the open panel's handles look. The operator chose the strip and the
/// edges (Q271 «1») — «давай попробуем, но запомни и другие варианты» — so the
/// mock-up's other two are kept here: what a drag does is `PanelResize`'s and
/// the controller's, the same for all three, and trying another is this one
/// value.
enum PanelHandleStyle {
    /// A strip at the bottom's middle and thin side edges, shown while the
    /// pointer is on the panel (variant 1).
    case stripAndEdges
    /// The two bottom corners, as a window's (variant 2).
    case corners
    /// Nothing drawn: the edges take a drag, the pointer says so (variant 3).
    case bareEdges

    static let current: PanelHandleStyle = .stripAndEdges
}

/// The open panel's handles, over its edges: drag the bottom — taller, the
/// sides — wider to both sides at once, as it hangs centred under the notch;
/// the size said while dragging; a double click on the strip — the screen's
/// own size again.
struct PanelResizeHandles: View {
    let style: PanelHandleStyle
    let theme: DeckTheme
    /// The pointer is on the panel: the strip and the edges show.
    let pointerOnPanel: Bool
    /// Where the panel's own content begins, below what it reaches above the menu bar.
    let top: CGFloat
    let resizing: CGSize?
    let onResize: (PanelResize.Handle, CGSize, Bool) -> Void
    let onReset: () -> Void

    @State private var over: PanelResize.Handle?
    /// Where the pointer was, on the screen, as the drag began.
    @State private var began: CGPoint?

    private static let edge: CGFloat = 7
    private static let corner: CGFloat = 18

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                switch style {
                case .stripAndEdges, .bareEdges:
                    zone(.bottom, cursor: .resizeUpDown)
                        .frame(width: max(0, size.width - 2 * Self.corner), height: Self.edge + 3)
                        .position(x: size.width / 2, y: size.height - (Self.edge + 3) / 2)
                    zone(.left, cursor: .resizeLeftRight)
                        .frame(width: Self.edge, height: max(0, size.height - top - Self.corner))
                        .position(x: Self.edge / 2, y: top + (size.height - top - Self.corner) / 2)
                    zone(.right, cursor: .resizeLeftRight)
                        .frame(width: Self.edge, height: max(0, size.height - top - Self.corner))
                        .position(x: size.width - Self.edge / 2, y: top + (size.height - top - Self.corner) / 2)
                case .corners:
                    zone(.bottomLeft, cursor: .crosshair)
                        .frame(width: Self.corner, height: Self.corner)
                        .position(x: Self.corner / 2, y: size.height - Self.corner / 2)
                    zone(.bottomRight, cursor: .crosshair)
                        .frame(width: Self.corner, height: Self.corner)
                        .position(x: size.width - Self.corner / 2, y: size.height - Self.corner / 2)
                }
                marks(size)
                    .allowsHitTesting(false)
                if let resizing {
                    Text(PanelResize.label(resizing))
                        .font(theme.smallFont.monospacedDigit())
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(theme.windowFill.opacity(0.92)))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                        .position(x: size.width / 2, y: size.height - 30)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityIdentifier("panel.resize.size")
                        .accessibilityLabel(PanelResize.label(resizing))
                }
            }
        }
    }

    /// How far the pointer has gone since the drag began, on the screen: the
    /// gesture counts in the window's own coordinates, and the window widens
    /// to both sides under the drag — its answer ran away, 900 points wider
    /// for 60 dragged (lab 47023876718).
    private func moved(_ translation: CGSize) -> CGSize {
        let now = NSEvent.mouseLocation
        let start = began ?? CGPoint(x: now.x - translation.width, y: now.y + translation.height)
        if began == nil { began = start }
        return CGSize(width: now.x - start.x, height: start.y - now.y)
    }

    /// What is drawn: the strip and the edges while the pointer is on the
    /// panel, brighter on the one it is over; the corners likewise.
    @ViewBuilder
    private func marks(_ size: CGSize) -> some View {
        let shown = pointerOnPanel || over != nil || resizing != nil
        let tint = theme.muted
        switch style {
        case .stripAndEdges:
            ZStack(alignment: .topLeading) {
                // Over the island's mark, where it is, so that the mark
                // becomes the strip rather than a second bar beside it.
                let mark = theme.islandIndicatorSize
                Capsule()
                    .fill(theme.text)
                    .frame(width: max(mark.width, 46) + (over == .bottom ? 12 : 0),
                           height: mark.height + (over == .bottom ? 2 : 0))
                    .position(x: size.width / 2, y: size.height - 1.5 * mark.height)
                    .animation(.easeOut(duration: 0.12), value: over)
                ForEach([PanelResize.Handle.left, .right], id: \.self) { side in
                    Capsule()
                        .fill(over == side ? theme.text : tint.opacity(0.55))
                        .frame(width: 3, height: max(0, (size.height - top) * 0.36))
                        .position(x: side == .left ? 3 : size.width - 3, y: top + (size.height - top) / 2)
                }
            }
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: shown)
        case .corners:
            ZStack(alignment: .topLeading) {
                ForEach([PanelResize.Handle.bottomLeft, .bottomRight], id: \.self) { corner in
                    CornerMark(left: corner == .bottomLeft)
                        .stroke(over == corner ? theme.text : tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .frame(width: 11, height: 11)
                        .position(x: corner == .bottomLeft ? 9 : size.width - 9, y: size.height - 9)
                }
            }
            .opacity(shown ? 1 : 0)
        case .bareEdges:
            EmptyView()
        }
    }

    /// A handle's place: takes a drag and a double click, sets the pointer.
    private func zone(_ handle: PanelResize.Handle, cursor: NSCursor) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onHover { inside in
                if inside {
                    over = handle
                    cursor.push()
                } else if over == handle {
                    over = nil
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { onResize(handle, moved($0.translation), false) }
                    .onEnded {
                        onResize(handle, moved($0.translation), true)
                        began = nil
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { if handle == .bottom || style == .corners { onReset() } })
            .accessibilityElement()
            .accessibilityIdentifier("panel.resize." + Self.name(handle))
            .accessibilityLabel(Self.name(handle))
            .accessibilityAddTraits(.isButton)
    }

    static func name(_ handle: PanelResize.Handle) -> String {
        switch handle {
        case .bottom: "bottom"
        case .left: "left"
        case .right: "right"
        case .bottomLeft: "bottomLeft"
        case .bottomRight: "bottomRight"
        }
    }
}

/// A corner's two strokes, as a window's resize corner draws them.
private struct CornerMark: Shape {
    let left: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if left {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        } else {
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        return path
    }
}

