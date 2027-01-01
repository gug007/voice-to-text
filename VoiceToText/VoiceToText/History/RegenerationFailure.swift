import Foundation

/// Why transcribing a recording again gave nothing new, as its row says it,
/// and the one button that gets past it.
///
/// Foundation-only and `nonisolated`, like `TranscriptionFailure`, so
/// `Tests/RegenerationFailureHarness.swift` can hold every sentence.
nonisolated struct RegenerationFailure: Equatable, Sendable {
    enum Remedy: Equatable, Sendable {
        /// The model's provider has no key yet.
        case addKey(CloudProvider)
        /// It has one, which was refused.
        case checkKey(CloudProvider)
        /// The same model once more.
        case tryAgain
    }

    let message: String
    /// The model that was tried, which Try Again tries again.
    let modelID: String
    /// Nil when trying this model again wouldn't help.
    var remedy: Remedy?

    /// The model can't run without a key.
    static func needsKey(
        _ provider: CloudProvider, modelID: String, modelName: String, hasTranscript: Bool
    ) -> RegenerationFailure {
        RegenerationFailure(
            message: "\(lead(hasTranscript)) \(modelName) needs \(provider.apiKeyPhrase).",
            modelID: modelID,
            remedy: .addKey(provider)
        )
    }

    /// The request failed. `description` is the engine's own message, for the
    /// failures it says best.
    static func refused(
        _ failure: TranscriptionFailure,
        provider: CloudProvider?,
        description: String,
        modelID: String,
        hasTranscript: Bool
    ) -> RegenerationFailure {
        let reason: String
        switch failure {
        // Without what else to do about it: the button beside it says that.
        case .offline: reason = "You're offline."
        case .quotaExhausted: reason = "\(provider?.displayName ?? "The transcription service") says your account is out of credit."
        case .unauthorized, .rateLimited, .server, .modelUnavailable, .other:
            reason = failure.message(provider: provider?.displayName, fallback: withoutLead(description))
        }
        let remedy: Remedy?
        switch failure {
        case .unauthorized: remedy = provider.map(Remedy.checkKey) ?? .tryAgain
        case .modelUnavailable: remedy = nil
        case .offline, .rateLimited, .quotaExhausted, .server, .other: remedy = .tryAgain
        }
        return RegenerationFailure(message: "\(lead(hasTranscript)) \(reason)", modelID: modelID, remedy: remedy)
    }

    private static func lead(_ hasTranscript: Bool) -> String {
        hasTranscript ? "Couldn't transcribe again." : "Couldn't transcribe."
    }

    /// The engine's message without its "Transcription failed: ", which would
    /// only say the lead again.
    private static func withoutLead(_ description: String) -> String {
        String(description.trimmingPrefix("Transcription failed: "))
    }
}
