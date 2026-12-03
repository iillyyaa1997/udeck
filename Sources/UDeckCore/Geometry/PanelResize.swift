import CoreGraphics
import Foundation

/// The open panel's size, as the person drags it (Q271 «1»): what a drag of
/// a handle makes of it, and how far it may go. Kept apart from the handles
/// themselves — a strip at the bottom and the side edges now, corners or bare
/// edges if the operator chooses so (the mock-up's variants 2 and 3) — so that
/// trying another look changes the handles and nothing here.
///
/// The panel hangs centred under the notch: it widens to both sides at once
/// and grows downwards only, the top staying where it hangs from.
public enum PanelResize {
    /// What is dragged.
    public enum Handle: Hashable, Sendable {
        /// The bottom edge: taller or shorter.
        case bottom
        /// A side edge: wider or narrower, by twice the drag — the other side
        /// moves as far the other way.
        case left, right
        /// A bottom corner: both at once.
        case bottomLeft, bottomRight
    }

    /// How small and how large the open panel may be on a screen.
    public struct Limits: Equatable, Sendable {
        public var min: CGSize
        public var max: CGSize

        public init(min: CGSize, max: CGSize) {
            self.min = min
            self.max = CGSize(width: Swift.max(min.width, max.width), height: Swift.max(min.height, max.height))
        }

        public func clamped(_ size: CGSize) -> CGSize {
            CGSize(width: Swift.min(Swift.max(size.width, min.width), max.width),
                   height: Swift.min(Swift.max(size.height, min.height), max.height))
        }
    }

    /// The size after `handle` has moved by `translation` from where the drag
    /// began, at `start` — `translation` as a drag reports it, `y` down.
    public static func size(from start: CGSize, dragging handle: Handle, by translation: CGSize,
                            within limits: Limits) -> CGSize {
        var size = start
        switch handle {
        case .bottom:
            size.height += translation.height
        case .left:
            size.width -= 2 * translation.width
        case .right:
            size.width += 2 * translation.width
        case .bottomLeft:
            size.width -= 2 * translation.width
            size.height += translation.height
        case .bottomRight:
            size.width += 2 * translation.width
            size.height += translation.height
        }
        return limits.clamped(CGSize(width: size.width.rounded(), height: size.height.rounded()))
    }

    /// What is said while it is dragged: «880 × 600».
    public static func label(_ size: CGSize) -> String {
        "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
    }
}

/// An open panel's size chosen for one screen: its width and the height of
/// its content, in points.
public struct PanelSize: Codable, Equatable, Sendable {
    public var width: CGFloat
    public var height: CGFloat

    public init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }

    public init(_ size: CGSize) { self.init(width: size.width, height: size.height) }

    public var cgSize: CGSize { CGSize(width: width, height: height) }
}
