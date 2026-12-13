import Foundation

// UserDefaults keys exposed to settings-ui:
//   decoder.language                  – String? (e.g. "en"; nil = auto-detect;
//                                       written by Settings → General → Language)
//   decoder.initialPrompt             – String? (freeform context hint)
//   decoder.keywords                  – String (comma-separated biasing hints,
//                                       e.g. "SwiftUI,CoreAudio,AC-42"; OpenAI
//                                       gpt-transcribe / gpt-live-transcribe only)
//   decoder.temperatureFallbackCount  – Int (default 5)
//   decoder.compressionRatioThreshold – Float? (default 2.4)
//   decoder.logProbThreshold          – Float? (default -1.0)
//   decoder.suppressBlank             – Bool (default true)
//   decoder.withoutTimestamps         – Bool (default true)
//   decoder.suppressTokens            – String (comma-separated Whisper token IDs, default "")
//   decoder.noSpeechThreshold         – Float? (default 0.6)

struct TranscriptionDecoderOptions {
    var language: String?
    var initialPrompt: String?
    /// Raw, unsanitized keyword hints exactly as the user typed them, so the
    /// value round-trips in settings. Illegal characters are stripped at the
    /// request boundary (`OpenAIModelCapabilities.sanitizedKeywords`), not here.
    var keywords: [String]
    /// The user's vocabulary (Settings → Corrections), empty when they turned
    /// hinting off. Not a key of its own: read from the corrections store's
    /// (`TermCorrectionStore.hintedVocabulary`), after the words an app
    /// asked to hint for this take (`VocabularyHint.take`). Each engine that
    /// takes a hint adds it to the prompt or keywords it already sends, after
    /// the user's own (`VocabularyHint`, `OpenAIModelCapabilities.keywords`).
    var vocabulary: [String]
    var temperatureFallbackCount: Int
    var compressionRatioThreshold: Float?
    var logProbThreshold: Float?
    var suppressBlank: Bool
    var withoutTimestamps: Bool
    var suppressTokens: [Int]
    var noSpeechThreshold: Float?

    /// Read per engine call, in the caller's task, never at load time or in
    /// a detached task: `VocabularyHint.take` is task-local.
    nonisolated static var current: TranscriptionDecoderOptions {
        let ud = UserDefaults.standard
        return TranscriptionDecoderOptions(
            language: ud.nonEmptyString(forKey: "decoder.language"),
            initialPrompt: ud.nonEmptyString(forKey: "decoder.initialPrompt"),
            keywords: ud.stringListCSV(forKey: "decoder.keywords"),
            vocabulary: TermCorrectionStore.hintedVocabulary(in: ud, take: VocabularyHint.take),
            temperatureFallbackCount: ud.int(forKey: "decoder.temperatureFallbackCount", default: 5),
            compressionRatioThreshold: ud.float(forKey: "decoder.compressionRatioThreshold", default: 2.4),
            logProbThreshold: ud.float(forKey: "decoder.logProbThreshold", default: -1.0),
            suppressBlank: ud.bool(forKey: "decoder.suppressBlank", default: true),
            withoutTimestamps: ud.bool(forKey: "decoder.withoutTimestamps", default: true),
            suppressTokens: ud.intListCSV(forKey: "decoder.suppressTokens"),
            noSpeechThreshold: ud.float(forKey: "decoder.noSpeechThreshold", default: 0.6)
        )
    }
}

private extension UserDefaults {
    func nonEmptyString(forKey key: String) -> String? {
        guard let value = string(forKey: key), !value.isEmpty else { return nil }
        return value
    }

    func int(forKey key: String, default fallback: Int) -> Int {
        object(forKey: key) != nil ? integer(forKey: key) : fallback
    }

    func bool(forKey key: String, default fallback: Bool) -> Bool {
        object(forKey: key) != nil ? bool(forKey: key) : fallback
    }

    func float(forKey key: String, default fallback: Float) -> Float {
        if let raw = object(forKey: key) as? Double {
            return Float(raw)
        }
        return fallback
    }

    func intListCSV(forKey key: String) -> [Int] {
        guard let raw = string(forKey: key), !raw.isEmpty else { return [] }
        return raw
            .split(separator: ",")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    func stringListCSV(forKey key: String) -> [String] {
        guard let raw = string(forKey: key), !raw.isEmpty else { return [] }
        return raw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

