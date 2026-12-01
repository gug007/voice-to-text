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
        /// Not sent: only the corrections apply.
        case none
    }

    /// How this model's engine is sent the vocabulary.
    ///
    /// - Whisper, through WhisperKit or transcribe.cpp on Intel: the prompt.
    /// - Parakeet: none. FluidAudio's own custom-vocabulary rescoring needs
    ///   a second, CTC model alongside the one the app downloads.
    /// - ElevenLabs: none; its session is opened with no prompt or terms.
    /// - OpenAI and Groq batch: keywords on the models that take them, the
    ///   prompt on the others, none on the diarizing model, which takes
    ///   neither.
    /// - OpenAI realtime: keywords on the models that take them. The others
    ///   keep the exact session they shipped with: no prompt, no keywords.
    var vocabularyHintKind: VocabularyHintKind {
        switch backend {
        case .whisperKit:
            return .prompt
        case .fluidAudio, .elevenLabs:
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
    /// - ElevenLabs: no; its session is opened without `language_code`.
    /// - OpenAI and Groq batch: yes, as `language` or `languages[]`
    ///   (`OpenAIModelCapabilities.batchLanguage`), the diarizing model's
    ///   requests included.
    /// - OpenAI realtime: only on the models that take `languages`; the
    ///   others' sessions carry no language.
    var takesSpokenLanguage: Bool {
        switch backend {
        case .whisperKit, .openAI, .groq:
            return true
        case .fluidAudio, .elevenLabs:
            return false
        case .openAIRealtime:
            return OpenAIModelCapabilities.forModel(backendModelId).usesPluralLanguages
        }
    }
}
