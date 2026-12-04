import AppKit
import SpacetileCore

/// Profiles as pretty-printed JSON files in `~/.config/spacetile/profiles/`, one per profile, so they
/// can be read, edited and kept in dotfiles.
enum ProfileStore {
    static let directory = Paths.config.appending(path: "profiles", directoryHint: .isDirectory)

    /// A profile file that doesn't load, kept so Settings can say why instead of hiding it.
    struct Problem: Hashable {
        let file: URL
        let message: String
    }

    static var all: [Profile] { load().profiles }

    static func load() -> (profiles: [Profile], problems: [Problem]) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var profiles: [Profile] = []
        var problems: [Problem] = []
        for file in files where file.pathExtension == "json" {
            do {
                profiles.append(try JSONDecoder().decode(Profile.self, from: Data(contentsOf: file)))
            } catch {
                problems.append(Problem(file: file, message: ConfigStore.describe(error)))
            }
        }
        return (profiles.sorted { $0.name < $1.name }, problems.sorted { $0.file.lastPathComponent < $1.file.lastPathComponent })
    }

    static func file(of profile: Profile) -> URL {
        directory.appending(path: profileFileName(profile.name))
    }

    static func named(_ name: String) -> Profile? { all.first { $0.name == name } }

    static func save(_ profile: Profile) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profile).write(to: file(of: profile), options: .atomic)
    }
}

extension Profile {
    /// The icon to draw: the profile's, or the default when it has none or names no SF Symbol.
    var symbol: String {
        icon.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil ? nil : $0 } ?? Self.defaultIcon
    }
}

/// Each profile's `WindowHint`s, the titles and document paths that tell an app's windows apart,
/// in `profile-hints/` in Spacetile's support directory, readable by this user alone. Kept out of
/// the profile so a profile file can be shared without them.
enum ProfileHints {
    static let directory = Paths.support.appending(path: "profile-hints", directoryHint: .isDirectory)

    private static func file(_ name: String) -> URL { directory.appending(path: profileFileName(name)) }

    static func load(_ name: String) -> [String: WindowHint] {
        (try? Data(contentsOf: file(name))).flatMap { try? JSONDecoder().decode([String: WindowHint].self, from: $0) } ?? [:]
    }

    static func save(_ hints: [String: WindowHint], for name: String) {
        guard !hints.isEmpty else { return remove(name) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try Paths.writePrivately(encoder.encode(hints), to: file(name)) } catch {
            log.error("saving window hints: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func remove(_ name: String) {
        try? FileManager.default.removeItem(at: file(name))
    }

    /// After the profile editor renumbered `from`'s refs and saved it as `to`.
    static func follow(from: String, to: String, mapping: [SpacetileCore.WindowRef: SpacetileCore.WindowRef]) {
        let hints = WindowHint.remap(load(from), mapping)
        if from != to { remove(from) }
        save(hints, for: to)
    }
}
