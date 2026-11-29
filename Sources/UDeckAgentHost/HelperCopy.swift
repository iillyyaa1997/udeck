import CryptoKit
import Foundation

/// The helper runs from a copy of itself outside the bundle (11-29).
///
/// An update replaces the bundle, the helper's file with it, and a running
/// program whose file was replaced no longer passes a check of its signature
/// (measured 11-29: «dynamically valid», then «invalid signature (code or
/// signature have been modified)»). The updated uDeck checks the helper on
/// every message, so it cut each connection to the helper of the version
/// before, six times in a row, and started the helper again — every agent
/// under it with it: the operator's sessions came back without their
/// monitors and shells after every update.
///
/// So launchd's job — the helper in the bundle — copies itself into a folder
/// of its own build, named by its content's hash, and runs that copy in its
/// place (`exec`): an update leaves the running helper's file as it is, the
/// updated uDeck reaches it, and nothing under it stops.
public enum HelperCopy {
    /// `~/Library/Application Support/<app's bundle id>/agentd`.
    public static func folder(appIdentifier: String, home: URL = HostPaths.home) -> URL {
        home.appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(appIdentifier, isDirectory: true)
            .appendingPathComponent("agentd", isDirectory: true)
    }

    /// The first 16 hex digits of the SHA-256 of `data`: a build's folder.
    public static func name(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined().prefix(16).description
    }

    /// The copy of `executable` to run: written when it is not there as it
    /// is — written beside and moved in, so that a copy is never half there —
    /// and the folders of other builds removed: only launchd's one job runs,
    /// so none of them is in use.
    public static func prepare(executable: URL, appIdentifier: String, home: URL = HostPaths.home) throws -> URL {
        let data = try Data(contentsOf: executable)
        let base = folder(appIdentifier: appIdentifier, home: home)
        let build = base.appendingPathComponent(name(of: data), isDirectory: true)
        let copy = build.appendingPathComponent(executable.lastPathComponent)
        let files = FileManager.default
        if (try? Data(contentsOf: copy)) != data {
            try files.createDirectory(at: build, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let beside = build.appendingPathComponent("." + executable.lastPathComponent + "." + UUID().uuidString)
            try data.write(to: beside)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: beside.path)
            if files.fileExists(atPath: copy.path) { try files.removeItem(at: copy) }
            try files.moveItem(at: beside, to: copy)
        }
        for other in (try? files.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
            where other.lastPathComponent != build.lastPathComponent
        {
            try? files.removeItem(at: other)
        }
        return copy
    }
}
