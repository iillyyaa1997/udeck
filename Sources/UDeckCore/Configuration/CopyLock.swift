import Darwin
import Foundation

/// Held by the one uDeck that runs the plugins of a home folder, for as long as
/// it runs: let go by the system however it ends. Not inherited by what uDeck
/// starts, which can outlive it.
public final class CopyLock: @unchecked Sendable {
    private let file: Int32

    /// Nil while another holds it. A folder that cannot be written to holds
    /// nobody back: uDeck then runs as it did before there was a lock.
    public init?(in root: URL) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        file = open(root.appendingPathComponent("uDeck.lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard file >= 0, flock(file, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK else { return }
        close(file)
        return nil
    }

    deinit { if file >= 0 { close(file) } }
}
