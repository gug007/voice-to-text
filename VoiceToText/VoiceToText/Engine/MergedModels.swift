import Foundation

/// Models with two names for the same weights, which the catalog lists once.
///
/// Argmax's `large-v3-v20240930` and `large-v3-v20240930_turbo` both hold
/// OpenAI's Turbo model; the second is only compiled to run faster. Up to
/// v0.3.25 an Apple Silicon Mac could download the first as "Whisper Large
/// v3", so that id is still in stored picks and in History, and that folder
/// still on disk. On Intel the id is the real Large v3 (`TranscribeCppModel`),
/// a model of its own, so nothing is merged there.
nonisolated enum MergedModels {
    #if arch(x86_64)
    static let ids: [String: String] = [:]
    static let olderVariants: [String: String] = [:]
    #else
    /// A merged catalog id, to the id of the model it stands for.
    static let ids = ["whisper-large-v3": "whisper-large-v3-turbo"]
    /// The WhisperKit variant the app downloads, to the other one with its
    /// weights.
    static let olderVariants = [
        "openai_whisper-large-v3-v20240930_turbo": "openai_whisper-large-v3-v20240930",
    ]
    #endif

    /// The id in the catalog for one stored earlier: `id` itself, unless it
    /// was merged.
    static func currentID(for id: String) -> String {
        ids[id] ?? id
    }

    /// Stores the current id under `key` in place of a merged one.
    static func updateStoredID(forKey key: String, in defaults: UserDefaults = .standard) {
        guard let current = defaults.string(forKey: key).flatMap({ ids[$0] }) else { return }
        defaults.set(current, forKey: key)
    }
}
