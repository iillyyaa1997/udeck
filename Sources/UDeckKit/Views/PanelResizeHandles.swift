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
    /// The strip and the two bottom corners while the pointer is on the
    /// panel, nothing along the sides: a side lights as a thin line only with
    /// the pointer at it, and a corner under the pointer stretches along both
    /// edges with a soft light in it (the operator, 12-05: «боковые полоски
    /// мне не нравятся», then «2 и 3» and, for the corner, «2» —
    /// 82-mockups/13b, 13c).
    case stripCornersAndLitSides

    static let current: PanelHandleStyle = .stripCornersAndLitSides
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
    /// The panel's own corner, which the corners' marks follow.
    var radius: CGFloat = 18

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                switch style {
                case .stripAndEdges, .bareEdges:
                    sides(size)
                case .stripCornersAndLitSides:
                    sides(size)
                    // Along the panel's edge round the corner, as thin as the
                    // edges: not over the card's own corner just inside it.
                    zone(.bottomLeft, cursor: .crosshair, shape: CornerBand(left: true, side: Self.edge, bottom: Self.edge + 3))
                        .frame(width: Self.corner, height: Self.corner)
                        .position(x: Self.corner / 2, y: size.height - Self.corner / 2)
                    zone(.bottomRight, cursor: .crosshair, shape: CornerBand(left: false, side: Self.edge, bottom: Self.edge + 3))
                        .frame(width: Self.corner, height: Self.corner)
                        .position(x: size.width - Self.corner / 2, y: size.height - Self.corner / 2)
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

    /// The bottom edge between the corners, and the two sides under the top.
    @ViewBuilder
    private func sides(_ size: CGSize) -> some View {
        zone(.bottom, cursor: .resizeUpDown)
            .frame(width: max(0, size.width - 2 * Self.corner), height: Self.edge + 3)
            .position(x: size.width / 2, y: size.height - (Self.edge + 3) / 2)
        zone(.left, cursor: .resizeLeftRight)
            .frame(width: Self.edge, height: max(0, size.height - top - Self.corner))
            .position(x: Self.edge / 2, y: top + (size.height - top - Self.corner) / 2)
        zone(.right, cursor: .resizeLeftRight)
            .frame(width: Self.edge, height: max(0, size.height - top - Self.corner))
            .position(x: size.width - Self.edge / 2, y: top + (size.height - top - Self.corner) / 2)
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
                strip(size)
                ForEach([PanelResize.Handle.left, .right], id: \.self) { side in
                    Capsule()
                        .fill(over == side ? theme.text : tint.opacity(0.55))
                        .frame(width: 3, height: max(0, (size.height - top) * 0.36))
                        .position(x: side == .left ? 3 : size.width - 3, y: top + (size.height - top) / 2)
                }
            }
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: shown)
        case .stripCornersAndLitSides:
            ZStack(alignment: .topLeading) {
                strip(size)
                    .opacity(shown ? 1 : 0)
                ForEach([PanelResize.Handle.bottomLeft, .bottomRight], id: \.self) { corner in
                    PanelCornerMark(left: corner == .bottomLeft, radius: radius, lit: over == corner,
                                    idle: theme.muted, light: theme.accent)
                        .frame(width: max(radius, 18) + 44, height: max(radius, 18) + 44)
                        .position(x: corner == .bottomLeft ? (max(radius, 18) + 44) / 2 : size.width - (max(radius, 18) + 44) / 2,
                                  y: size.height - (max(radius, 18) + 44) / 2)
                        .opacity(shown ? 1 : 0)
                }
                ForEach([PanelResize.Handle.left, .right], id: \.self) { side in
                    LitSide(color: theme.accent)
                        .frame(width: 2, height: max(0, size.height - top - Self.corner - 8))
                        .position(x: side == .left ? 1 : size.width - 1, y: top + (size.height - top - Self.corner) / 2)
                        .opacity(over == side || resizingSide == side ? 1 : 0)
                }
            }
            .animation(.easeOut(duration: 0.15), value: shown)
            .animation(.easeOut(duration: 0.18), value: over)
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

    /// The strip at the bottom's middle: over the island's mark, where it is,
    /// so that the mark becomes the strip rather than a second bar beside it.
    private func strip(_ size: CGSize) -> some View {
        let mark = theme.islandIndicatorSize
        return Capsule()
            .fill(theme.text)
            .frame(width: max(mark.width, 46) + (over == .bottom ? 12 : 0),
                   height: mark.height + (over == .bottom ? 2 : 0))
            .position(x: size.width / 2, y: size.height - 1.5 * mark.height)
            .animation(.easeOut(duration: 0.12), value: over)
    }

    /// The side being dragged, kept lit while the window widens under the
    /// pointer and the hover comes and goes.
    @State private var resizingSide: PanelResize.Handle?

    /// A handle's place: takes a drag and a double click, sets the pointer.
    private func zone(_ handle: PanelResize.Handle, cursor: NSCursor, shape: some Shape = Rectangle()) -> some View {
        Color.clear
            .contentShape(shape)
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
                    .onChanged {
                        if handle == .left || handle == .right { resizingSide = handle }
                        onResize(handle, moved($0.translation), false)
                    }
                    .onEnded {
                        onResize(handle, moved($0.translation), true)
                        began = nil
                        resizingSide = nil
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                if handle == .bottom || handle == .bottomLeft || handle == .bottomRight { onReset() }
            })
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


/// Where a corner takes a drag: a band along the panel's edge round it, as
/// thin as the edges — the card's own corner, just inside, keeps its drag.
struct CornerBand: Shape {
    let left: Bool
    /// How thick the band is along the side, and along the bottom.
    let side: CGFloat
    let bottom: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(CGRect(x: rect.minX, y: rect.maxY - bottom, width: rect.width, height: bottom))
        path.addRect(CGRect(x: left ? rect.minX : rect.maxX - side, y: rect.minY, width: side, height: rect.height))
        return path
    }
}

/// A bottom corner's mark, following the panel's own round corner: a short
/// rounded L while the pointer is on the panel; under the pointer it
/// stretches along both edges, fading out, with a soft light in the corner
/// (82-mockups/13c, «2»).
struct PanelCornerMark: View {
    let left: Bool
    let radius: CGFloat
    let lit: Bool
    let idle: Color
    let light: Color

    /// How far in from the panel's edge the mark runs.
    static let inset: CGFloat = 4
    /// How far each arm reaches past the round, at rest and lit.
    static let arm: CGFloat = 6
    static let litArm: CGFloat = 40

    var body: some View {
        let reach = lit ? Self.litArm : Self.arm
        ZStack {
            if lit {
                RadialGradient(colors: [light.opacity(0.32), light.opacity(0)], center: left ? .bottomLeading : .bottomTrailing,
                               startRadius: 0, endRadius: radius + 30)
                    .blur(radius: 6)
                    .allowsHitTesting(false)
            }
            CornerArc(left: left, radius: max(2, radius - Self.inset), inset: Self.inset, arm: reach)
                .stroke(lit ? AnyShapeStyle(fading) : AnyShapeStyle(idle),
                        style: StrokeStyle(lineWidth: lit ? 3 : 2.5, lineCap: .round))
                .shadow(color: lit ? light.opacity(0.8) : .clear, radius: lit ? 4 : 0)
        }
        .animation(.easeOut(duration: 0.18), value: lit)
    }

    /// Full at the round, gone at both ends.
    private var fading: some ShapeStyle {
        let corner = UnitPoint(x: left ? 0 : 1, y: 1)
        let away = UnitPoint(x: left ? 1 : 0, y: 0)
        return LinearGradient(stops: [.init(color: light, location: 0), .init(color: light, location: 0.35),
                                      .init(color: light.opacity(0), location: 0.95)],
                              startPoint: corner, endPoint: away)
    }
}

/// The L of a corner's mark: up the side, round the corner, along the bottom.
struct CornerArc: Shape {
    let left: Bool
    let radius: CGFloat
    let inset: CGFloat
    /// How far each arm reaches past the round: it stretches as the corner lights.
    var arm: CGFloat

    var animatableData: CGFloat {
        get { arm }
        set { arm = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let y = rect.maxY - inset
        if left {
            let x = rect.minX + inset
            path.move(to: CGPoint(x: x, y: y - radius - arm))
            path.addLine(to: CGPoint(x: x, y: y - radius))
            path.addArc(center: CGPoint(x: x + radius, y: y - radius), radius: radius,
                        startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
            path.addLine(to: CGPoint(x: x + radius + arm, y: y))
        } else {
            let x = rect.maxX - inset
            path.move(to: CGPoint(x: x, y: y - radius - arm))
            path.addLine(to: CGPoint(x: x, y: y - radius))
            path.addArc(center: CGPoint(x: x - radius, y: y - radius), radius: radius,
                        startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
            path.addLine(to: CGPoint(x: x - radius - arm, y: y))
        }
        return path
    }
}

/// A side lit under the pointer: a thin line along the panel's edge, fading
/// out at both ends.
struct LitSide: View {
    let color: Color

    var body: some View {
        Capsule()
            .fill(LinearGradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color, location: 0.3),
                                         .init(color: color, location: 0.7), .init(color: color.opacity(0), location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .shadow(color: color.opacity(0.8), radius: 4)
            .allowsHitTesting(false)
    }
}
