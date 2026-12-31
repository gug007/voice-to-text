import Foundation

/// The languages ElevenLabs' Scribe v3 models take as `language_code`.
///
/// The hint comes from the Language setting, which every engine shares and
/// `defaults write` can set to anything, and ElevenLabs refuses a request over
/// a code it doesn't know. So only a listed language is ever sent, and for the
/// rest Scribe hears the language itself.
nonisolated enum ScribeLanguage {
    /// ISO 639-3, from elevenlabs.io/docs/overview/capabilities/speech-to-text,
    /// December 2026.
    static let supported: Set<String> = [
        "afr", "amh", "ara", "hye", "asm", "ast", "aze", "bel", "ben", "bos", "bul", "mya", "yue",
        "cat", "ceb", "nya", "hrv", "ces", "dan", "nld", "eng", "est", "fil", "fin", "fra", "ful",
        "glg", "lug", "kat", "deu", "ell", "guj", "hau", "heb", "hin", "hun", "isl", "ibo", "ind",
        "gle", "ita", "jpn", "jav", "kea", "kan", "kaz", "khm", "kor", "kur", "kir", "lao", "lav",
        "lin", "lit", "luo", "ltz", "mkd", "msa", "mal", "mlt", "zho", "mri", "mar", "mon", "nep",
        "nso", "nor", "oci", "ori", "pus", "fas", "pol", "por", "pan", "ron", "rus", "srp", "sna",
        "snd", "sin", "slk", "slv", "som", "spa", "swa", "swe", "tam", "tgk", "tel", "tha", "tur",
        "ukr", "umb", "urd", "uzb", "vie", "cym", "wol", "xho", "zul",
    ]

    /// `raw` ("en", "eng") as the listed code to send, or nil to send none:
    /// nothing set, a language Scribe doesn't list, or not a bare code.
    static func code(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              (2...3).contains(raw.count), raw.allSatisfy({ $0.isASCII && $0.isLetter }),
              let code = Locale.LanguageCode(raw).identifier(.alpha3)
        else { return nil }
        return supported.contains(code) ? code : nil
    }

    /// What the Language menu offers for a Scribe v3 model: the languages both
    /// it and Whisper know. The setting is shared, and the Whisper models on
    /// OpenAI and Groq refuse a take sent with a code they don't list ("ga").
    static let menuCodes = Set(SpokenLanguages.whisperLanguageCodes.filter { code($0) != nil })
}
