import Foundation

/// Return pressed twice in a field (the release after 0.9.55; 12-07, the
/// operator: «двойное нажатие … что нужно отправлять сейчас»): the second
/// Return counts when it comes within the Mac's double-click interval of the
/// first — and a third is a first again.
public enum DoubleReturn {
    /// Whether a Return at `now` is the second of two, the one before it at
    /// `previous`.
    public static func isSecond(previous: Date?, now: Date, interval: TimeInterval) -> Bool {
        guard let previous else { return false }
        let gap = now.timeIntervalSince(previous)
        return gap >= 0 && gap <= interval
    }
}
