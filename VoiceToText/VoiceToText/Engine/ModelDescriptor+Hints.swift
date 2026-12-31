import Foundation

/// What a model's engine does with the two hints Settings offers — the
/// spoken language (General → Language) and the vocabulary (Corrections →
/// Vocabulary) — so each setting's caption can say whether the dictation
/// model uses it rather than let it look like it does. Each answer mirrors
/// what the engine actually sends; change the engine and this with it.
extension ModelDescriptor {
    enum VocabularyHintKind {
        /// Listed after the standing prompt (`VocabularyHint`).
        case prompt
        /// Sent as `keywords` (`OpenAIModelCapabilities.keywords`).
        case keywords
        /// Not sent, but a listed word the model got wrong only in its
        /// capitals, spaces or hyphens is put right (`VocabularySpelling`).
        case spelling
        /// Not used: only the corrections apply.
        case none
    }

    /// How this model's engine is sent the vocabulary.
    ///
    /// - Whisper, through WhisperKit or transcribe.cpp on Intel: the prompt.
    /// - Parakeet: spelling only. FluidAudio can bias the decode towards the
    ///   words (0.18.7 and up), but on saved recordings that changed more
    ///   ordinary words than it fixed names, at any strength; its other way
    ///   needs a second, English-only model alongside the one the app
    ///   downloads.
    /// - ElevenLabs: none. Scribe would take them as `keyterms`, but ElevenLabs
    ///   charges extra for a request that has any, so none are sent.
    /// - OpenAI and Groq batch: keywords on the models that take them, the
    ///   prompt on the others, none on the diarizing model, which takes
    ///   neither.
    /// - OpenAI realtime: keywords on the models that take them. The others
    ///   keep the exact session they shipped with: no prompt, no keywords.
    var vocabularyHintKind: VocabularyHintKind {
        switch backend {
        case .whisperKit:
            return .prompt
        case .fluidAudio:
            return .spelling
        case .elevenLabs, .elevenLabsBatch:
            return .none
        case .openAI, .groq:
            let capabilities = OpenAIModelCapabilities.forModel(backendModelId)
            if capabilities.supportsKeywords { return .keywords }
            return capabilities.supportsPrompt ? .prompt : .none
        case .openAIRealtime:
            return OpenAIModelCapabilities.forModel(backendModelId).supportsKeywords ? .keywords : .none
        }
    }

    /// Whether forcing `decoder.language` changes what this model's engine
    /// does.
    ///
    /// - Whisper: yes. WhisperKit prefills the language token instead of
    ///   detecting one; transcribe.cpp is passed it.
    /// - Parakeet: no. FluidAudio's `AsrManager.transcribe` takes no language,
    ///   and transcribe.cpp's Parakeet run is passed none.
    /// - ElevenLabs: yes on the Scribe v3 models, for a language they list
    ///   (`ScribeLanguage`); Scribe v2 Realtime's session carries none.
    /// - OpenAI and Groq batch: yes, as `language` or `languages[]`
    ///   (`OpenAIModelCapabilities.batchLanguage`), the diarizing model's
    ///   requests included.
    /// - OpenAI realtime: only on the models that take `languages`; the
    ///   others' sessions carry no language.
    var takesSpokenLanguage: Bool {
        switch backend {
        case .whisperKit, .openAI, .elevenLabsBatch, .groq:
            return true
        case .fluidAudio:
            return false
        case .elevenLabs:
            return ScribeRequest.takesLanguage(liveModelId: backendModelId)
        case .openAIRealtime:
            return OpenAIModelCapabilities.forModel(backendModelId).usesPluralLanguages
        }
    }
}
