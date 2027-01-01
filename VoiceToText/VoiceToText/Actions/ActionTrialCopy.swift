import Foundation

/// The words around "Try It". Foundation-only and `nonisolated`, like
/// `ReviewActionFailure`, so a harness compiles it standalone.
nonisolated enum ActionTrialCopy {
    /// Why an instruction can't be tried now.
    enum Obstacle: Equatable, Sendable {
        case noKey
        case noDictation
        /// None, and there won't be: History keeps no new ones.
        case dictationsNotSaved
    }

    static func obstacle(hasKey: Bool, hasDictation: Bool, savesDictations: Bool) -> Obstacle? {
        if !hasKey { return .noKey }
        if hasDictation { return nil }
        return savesDictations ? .noDictation : .dictationsNotSaved
    }

    /// The note beside the button.
    static func note(_ obstacle: Obstacle?) -> String {
        switch obstacle {
        case nil: return "Sends your last dictation to OpenAI. Nothing is saved or pasted."
        case .noKey: return "Add an OpenAI API key in Models to try it."
        case .noDictation: return "Dictate something first. It runs on your last dictation."
        case .dictationsNotSaved: return "There's no dictation to try it on: saving new ones is off in History."
        }
    }

    /// An error's own text can be a whole response body.
    static let longestDetailShown = 160

    /// `ReviewActionFailure` without the card: no transcript to reassure
    /// anyone about, and no Paste.
    static func failure(_ error: Error) -> String {
        guard let request = error as? ActionRequestError else {
            return ReviewActionFailure.clipped(error.localizedDescription, to: longestDetailShown)
        }
        if request.isTimeout { return "OpenAI didn't answer in time. Try again in a moment." }
        if TranscriptionFailure.namesMissingPermission(request.cause) {
            return "Your OpenAI API key isn't allowed to run actions. Change its permissions, or use another key."
        }
        switch request.failure {
        case .offline:
            return "You're offline. Try again once you're connected."
        case .quotaExhausted:
            return "OpenAI says your account is out of credit."
        case .unauthorized:
            return "OpenAI didn't accept your API key. Check it in Models."
        case .rateLimited, .server, .modelUnavailable, .other:
            return ReviewActionFailure.clipped(
                request.failure.message(provider: "OpenAI", fallback: request.detail),
                to: longestDetailShown
            )
        }
    }
}
