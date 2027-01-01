import Foundation

/// The iPhone that last reached this Mac, for the iPhone pane's status line.
/// Kept across quits, so a phone set up months ago isn't asked for again: its
/// name and when it was here, nothing else. Foundation-only, for the harness.
nonisolated struct RemoteClient: Equatable, Sendable {
    let name: String
    let at: Date

    static let nameKey = "remote.lastClientName"
    static let dateKey = "remote.lastClientAt"

    static func stored(in defaults: UserDefaults) -> RemoteClient? {
        guard let name = defaults.string(forKey: nameKey),
              let at = defaults.object(forKey: dateKey) as? Date else { return nil }
        return RemoteClient(name: name, at: at)
    }

    /// Nil forgets it.
    static func store(_ client: RemoteClient?, in defaults: UserDefaults) {
        defaults.set(client?.name, forKey: nameKey)
        defaults.set(client?.at, forKey: dateKey)
    }
}
