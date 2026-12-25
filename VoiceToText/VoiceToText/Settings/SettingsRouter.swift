import Observation

/// Lets code outside the window ask `SettingsView` to show a particular pane.
///
/// `SettingsView` owns its own `selection`, and the window may not exist yet
/// when the request is made — the dictation failure card's "Add API Key" is the
/// case that matters. So the request is parked here, and `SettingsView` picks it
/// up whether it is already on screen or about to be created by `openWindow`.
@Observable
@MainActor
final class SettingsRouter {
    static let shared = SettingsRouter()

    var pendingSection: SettingsView.Section?
    /// The provider whose API key a pending visit to Models is about.
    private(set) var pendingKeyProvider: CloudProvider?

    /// Asks for Models, landing on `provider`'s API key: the field, or the
    /// row when a key is already saved. Nil lands on the pane.
    func showAPIKey(of provider: CloudProvider?) {
        pendingKeyProvider = provider
        pendingSection = .models
    }

    /// The pending request, handed over once.
    func takePending() -> (section: SettingsView.Section, keyProvider: CloudProvider?)? {
        guard let section = pendingSection else { return nil }
        let provider = section == .models ? pendingKeyProvider : nil
        pendingSection = nil
        pendingKeyProvider = nil
        return (section, provider)
    }

    private init() {}
}
