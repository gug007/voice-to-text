import Foundation

/// The Updates pane's one line about an update that didn't go through: what
/// failed, then why. A check and an install fail differently, so each says
/// which it was. Foundation-only, for the harness.
nonisolated enum UpdateFailureCopy {
    /// "Couldn't install 0.3.27. The network connection was lost."
    static func install(version: String, reason: String) -> String {
        sentences("Couldn't install \(version)", reason)
    }

    /// "Couldn't check for updates. The request timed out. Last checked 2 hr ago."
    static func check(reason: String, lastChecked: String?) -> String {
        sentences("Couldn't check for updates", reason, lastChecked.map { "Last checked \($0)" })
    }

    /// System errors end in a full stop; the updater's own don't always.
    private static func sentences(_ parts: String?...) -> String {
        parts.compactMap { part in
            guard let text = part?.trimmingCharacters(in: .whitespacesAndNewlines), let last = text.last else { return nil }
            return ".!?…".contains(last) ? text : text + "."
        }
        .joined(separator: " ")
    }
}
