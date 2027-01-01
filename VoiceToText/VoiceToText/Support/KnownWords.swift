import AppKit
import NaturalLanguage

/// Whether a word is an ordinary dictionary word in one of the user's
/// languages. `TermCorrectionLearner.isTermFix(_:isKnownWord:)` asks before
/// it bothers the user with an offer to remember a fix, and
/// `VocabularySpelling` before it spells a word the way the vocabulary does.
/// A yes leaves the word alone in both. The correction editor warns about an
/// ordinary word typed there (`OrdinaryWordNote`).
enum KnownWords {
    /// `word` is lowercased. True when a spelling dictionary of one of the
    /// user's own languages, in the word's alphabet, has it — and when no
    /// such dictionary exists, since then nothing can tell a term from a
    /// plain word and the offer would only be noise.
    ///
    /// Only the user's languages are asked, and only about their own
    /// alphabet: a dictionary passes every word written in another one, and
    /// the dozens of languages macOS checks by default pass almost anything
    /// between them ("nginx" is fine by the Finnish one).
    ///
    /// `language` is one more to ask, for a word from a text whose language is
    /// known: someone may dictate German on a Mac set to English.
    static func contains(_ word: String, alsoIn language: String? = nil) -> Bool {
        judgement(of: word, alsoIn: language) ?? true
    }

    /// The same, but nil when no dictionary can judge the word, for a caller
    /// that would rather say nothing than call every such word ordinary.
    static func judgement(of word: String, alsoIn language: String? = nil) -> Bool? {
        guard let script = script(of: word) else { return nil }
        let judges = dictionaries(writtenIn: script, alsoIn: language)
        guard !judges.isEmpty else { return nil }
        let checker = NSSpellChecker.shared
        return judges.contains { language in
            checker.checkSpelling(
                of: word,
                startingAt: 0,
                language: language,
                wrap: false,
                inSpellDocumentWithTag: 0,
                wordCount: nil
            ).location == NSNotFound
        }
    }

    /// The spelling dictionaries for the languages the Mac is set to, among
    /// those written in `script`, and the ones for `language`.
    private static func dictionaries(writtenIn script: String, alsoIn language: String?) -> [String] {
        let own = Set((Locale.preferredLanguages + [language].compactMap { $0 })
            .compactMap { Locale.Language(identifier: $0).languageCode?.identifier })
        return NSSpellChecker.shared.availableLanguages.filter { identifier in
            let language = Locale.Language(identifier: identifier)
            guard let code = language.languageCode?.identifier, own.contains(code) else { return false }
            return Locale.Language(identifier: language.maximalIdentifier).script?.identifier == script
        }
    }

    /// The ISO 15924 code of the one alphabet `word` is written in, for the
    /// two the app's users mix; nil for any other and for a word in both.
    private static func script(of word: String) -> String? {
        var scripts = Set<String>()
        for scalar in word.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case ..<0x250, 0x1E00...0x1EFF: scripts.insert("Latn")
            case 0x400...0x52F: scripts.insert("Cyrl")
            default: return nil
            }
        }
        return scripts.count == 1 ? scripts.first : nil
    }
}

extension VocabularySpelling {
    /// `transcript` with the listed words spelled as listed, judged by the
    /// dictionaries of the user's languages and of the text's own.
    nonisolated static func applied(_ vocabulary: [String], to transcript: TimedTranscript) async -> TimedTranscript {
        let text = transcript.text
        let matches = matches(of: vocabulary, in: text)
        guard !matches.isEmpty else { return transcript }
        let language = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
        let words = Set(matches.flatMap { $0.pieces + [$0.joined] })
        let known = await MainActor.run { words.filter { KnownWords.contains($0, alsoIn: language) } }
        return TimedTranscript(
            text: apply(matches, to: text, knownWords: known),
            pauses: transcript.pauses.map { pauses($0, applying: matches, to: text, knownWords: known) }
        )
    }
}
