import AppKit

enum Trash {
    /// Folders macOS needs, protected together with everything inside them.
    private static let systemFolders = [
        "/System", "/usr", "/bin", "/sbin", "/dev", "/private/etc", "/private/var", "/Library/Apple",
    ]

    /// Whether to offer deletion. macOS permissions still apply on top of this.
    static func canDelete(_ node: Node, home: String = NSHomeDirectory()) -> Bool {
        guard node.kind != .smallFiles else { return false }
        let path = node.path
        // "/" itself and everything directly inside it, such as /Users and /Applications.
        if path.split(separator: "/").count < 2 { return false }
        // Every account's home folder, including other people's.
        if (path as NSString).deletingLastPathComponent == "/Users" { return false }
        // The home folder, whatever contains it, and its Library as a whole.
        if isInside(home, path) || path == home + "/Library" { return false }
        // Already in the Trash.
        if isInside(path, home + "/.Trash") { return false }
        if isInside(path, "/usr/local"), path != "/usr/local" { return true }
        return !systemFolders.contains { isInside(path, $0) }
    }

    /// True if `path` is `folder` or lies somewhere below it.
    static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    /// Moves the item to the Trash and returns where it ended up.
    @discardableResult
    static func move(_ path: String) async throws -> URL? {
        try await NSWorkspace.shared.recycle([URL(filePath: path)]).values.first
    }
}
