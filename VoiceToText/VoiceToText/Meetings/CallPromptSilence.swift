import Foundation

/// The call apps the person never wants a recording suggested for: Never for
/// Slack on the call prompt, or a switch in Recording Options. Stored as
/// `CallApp` ids, so a renamed app stays silenced.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone.
nonisolated enum CallPromptSilence {
    static let defaultsKey = "conversation.silencedCallApps"

    static func read(in defaults: UserDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: defaultsKey) ?? [])
    }

    /// With nothing silenced the key goes, as if it had never been set.
    static func write(_ ids: Set<String>, in defaults: UserDefaults) {
        if ids.isEmpty {
            defaults.removeObject(forKey: defaultsKey)
        } else {
            defaults.set(ids.sorted(), forKey: defaultsKey)
        }
    }

    /// The apps Settings lists, in catalog order: those installed here, and
    /// any silenced one even if it has since been removed.
    static func listed(
        catalog: [CallApp] = CallApp.catalog,
        silenced: Set<String>,
        isInstalled: (CallApp) -> Bool
    ) -> [CallApp] {
        catalog.filter { silenced.contains($0.id) || isInstalled($0) }
    }

    /// What the folded list says of itself: "All apps", "All but Slack",
    /// "All but Slack and Zoom", "All but 3 apps", "No apps".
    static func summary(listed: [CallApp], silenced: Set<String>) -> String {
        let off = listed.filter { silenced.contains($0.id) }.map { $0.shortName ?? $0.name }
        switch off.count {
        case 0: return "All apps"
        case listed.count: return "No apps"
        case 1: return "All but \(off[0])"
        case 2: return "All but \(off[0]) and \(off[1])"
        default: return "All but \(off.count) apps"
        }
    }
}
