import Foundation

/// What a profile window showed when captured, to tell an app's windows apart when it reopens them
/// in another order: its document path where the app reports one, and its title. Titles and paths
/// can be private, so these live in a file only the user can read, not in the shareable profile,
/// and only for apps with two or more windows in the profile.
public struct WindowHint: Codable, Equatable, Sendable {
    public var document: String?
    public var title: String?

    public init(document: String?, title: String?) {
        self.document = document
        self.title = title.map(Self.normalize).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// A title without the markers apps add while it has unsaved changes.
    public static func normalize(_ title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespaces)
        for suffix in [" — Edited", " – Edited", " - Edited", " (Edited)", " •", " ●", " *"] where text.hasSuffix(suffix) {
            text.removeLast(suffix.count)
        }
        for prefix in ["• ", "● ", "* "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Whether a live window showing `other` shows the same document.
    public func sameDocument(as other: WindowHint) -> Bool {
        document != nil && document == other.document
    }

    /// Whether a live window showing `other` has the same title, when neither shows a document
    /// that tells them apart.
    public func sameTitle(as other: WindowHint) -> Bool {
        guard document == nil || other.document == nil || document == other.document else { return false }
        return title != nil && title == other.title
    }

    /// Hints worth keeping for a profile: those of apps with two or more windows in it, keyed as
    /// the profile writes refs.
    public static func kept(refs: [WindowID: WindowRef], live: [WindowID: WindowHint]) -> [String: WindowHint] {
        let counts = Dictionary(grouping: refs.values, by: \.app).mapValues(\.count)
        return Dictionary(uniqueKeysWithValues: refs.compactMap { id, ref -> (String, WindowHint)? in
            guard counts[ref.app, default: 0] >= 2, let hint = live[id], hint.document != nil || hint.title != nil else { return nil }
            return (ref.key, hint)
        })
    }

    /// Hints keyed by the refs `mapping` gives their old ones, after a profile is renumbered.
    /// Hints of refs the profile no longer has go.
    public static func remap(_ hints: [String: WindowHint], _ mapping: [WindowRef: WindowRef]) -> [String: WindowHint] {
        let byKey = Dictionary(mapping.map { ($0.key.key, $0.value.key) }, uniquingKeysWith: { a, _ in a })
        return Dictionary(hints.compactMap { key, hint in byKey[key].map { ($0, hint) } }, uniquingKeysWith: { a, _ in a })
    }
}

extension WindowRef {
    /// `"bundle.id#index"`, as profiles write it.
    public var key: String { "\(app)#\(index)" }
}
