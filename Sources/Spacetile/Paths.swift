import Foundation

/// Where Spacetile keeps its files. `SPACETILE_HOME`, set for a live test run, moves all of them
/// into that directory so the run never reads or writes the user's own.
enum Paths {
    private static let home = ProcessInfo.processInfo.environment["SPACETILE_HOME"].map { URL(filePath: $0, directoryHint: .isDirectory) }

    /// `~/.config/spacetile`: settings and profiles, which people edit and keep in dotfiles.
    static let config = home?.appending(path: "config", directoryHint: .isDirectory)
        ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/spacetile", directoryHint: .isDirectory)

    /// `~/Library/Application Support/<bundle ID>`: what Spacetile keeps for itself, per build, so a
    /// development build and the release don't share it.
    static let support = home?.appending(path: "support", directoryHint: .isDirectory)
        ?? URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "com.kodehort.spacetile", directoryHint: .isDirectory)

    /// Writes `data` to `file` readable by this user alone, creating its directory.
    static func writePrivately(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
