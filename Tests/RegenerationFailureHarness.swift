import Foundation

struct RegenerationFailureHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw RegenerationFailureHarnessFailure(description: message) }
}

/// The note under a recording that couldn't be transcribed again: what went
/// wrong, in short, and the button that gets past it.
@main
struct RegenerationFailureHarness {
    static func main() throws {
        try aMissingKeyIsAskedFor()
        try eachFailureOffersWhatHelps()
        try theEnginesWordsAreNotSaidTwice()
        try aFirstTranscriptIsNotAgain()
        print("Regeneration failure harness passed")
    }

    private static func refused(
        _ cause: CloudTranscriptionError.Cause, provider: CloudProvider? = .openAI, reason: String = "HTTP 400", hasTranscript: Bool = true
    ) -> RegenerationFailure {
        let error = CloudTranscriptionError(cause: cause, reason: reason)
        return .refused(
            .classify(error), provider: provider, description: error.localizedDescription,
            modelID: "model", hasTranscript: hasTranscript
        )
    }

    private static func http(_ status: Int, retryAfter: TimeInterval? = nil, code: String? = nil) -> CloudTranscriptionError.Cause {
        .http(status: status, retryAfter: retryAfter, apiCode: code)
    }

    private static func aMissingKeyIsAskedFor() throws {
        let groq = RegenerationFailure.needsKey(.groq, modelID: "groq-whisper-large-v3", modelName: "Whisper Large v3", hasTranscript: true)
        try expect(groq.message == "Couldn't transcribe again. Whisper Large v3 needs a Groq API key.", groq.message)
        try expect(groq.remedy == .addKey(.groq) && groq.modelID == "groq-whisper-large-v3", "its button adds that key, then tries that model")
        let scribe = RegenerationFailure.needsKey(.elevenLabs, modelID: "s", modelName: "Scribe v3", hasTranscript: true)
        try expect(scribe.message == "Couldn't transcribe again. Scribe v3 needs an ElevenLabs API key.", scribe.message)
    }

    private static func eachFailureOffersWhatHelps() throws {
        let offline = refused(.transport(.notConnectedToInternet), reason: "Network error: The Internet connection appears to be offline.")
        try expect(offline.message == "Couldn't transcribe again. You're offline.", offline.message)
        try expect(offline.remedy == .tryAgain, "offline passes")

        let broke = refused(http(429, code: "insufficient_quota"))
        try expect(broke.message == "Couldn't transcribe again. OpenAI says your account is out of credit.", broke.message)
        try expect(broke.remedy == .tryAgain, "for after a top-up")

        let limited = refused(http(429, retryAfter: 20))
        try expect(limited.message == "Couldn't transcribe again. OpenAI is rate-limiting requests. Retry in 20s.", limited.message)
        try expect(limited.remedy == .tryAgain, "so does a limit")
        try expect(refused(http(503)).remedy == .tryAgain, "and the provider's own trouble")

        let key = refused(http(401, code: "invalid_api_key"))
        try expect(key.message == "Couldn't transcribe again. OpenAI didn't accept your API key.", key.message)
        try expect(key.remedy == .checkKey(.openAI), "a refused key is refused again until it is changed")

        let gone = refused(http(404, code: CloudTranscriptionError.missingModelCode), reason: "GPT-4o Transcribe is no longer available.")
        try expect(gone.message == "Couldn't transcribe again. GPT-4o Transcribe is no longer available.", gone.message)
        try expect(gone.remedy == nil, "a model that is gone stays gone")
    }

    private static func theEnginesWordsAreNotSaidTwice() throws {
        let slow = refused(.transport(.timedOut), reason: "Network error: The request timed out.")
        try expect(slow.message == "Couldn't transcribe again. Network error: The request timed out.", slow.message)
        let local = RegenerationFailure.refused(
            .other, provider: nil, description: "The audio is damaged.", modelID: "m", hasTranscript: true
        )
        try expect(local.message == "Couldn't transcribe again. The audio is damaged." && local.remedy == .tryAgain, local.message)
    }

    private static func aFirstTranscriptIsNotAgain() throws {
        let first = refused(.transport(.notConnectedToInternet), hasTranscript: false)
        try expect(first.message == "Couldn't transcribe. You're offline.", first.message)
        let keyless = RegenerationFailure.needsKey(.openAI, modelID: "m", modelName: "GPT Transcribe", hasTranscript: false)
        try expect(keyless.message == "Couldn't transcribe. GPT Transcribe needs an OpenAI API key.", keyless.message)
    }
}
