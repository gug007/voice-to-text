import Foundation

/// What the correction editor says under the first field when it holds one
/// ordinary dictionary word: the correction would change that word wherever it
/// is said, in every later transcript. Whether a word is ordinary is asked of
/// the caller (`KnownWords`), so a harness can compile this on its own.
nonisolated enum OrdinaryWordNote {
    /// The one word in `heard`, as typed; nil for a phrase, and for anything
    /// a dictionary has no say in, such as "gpt4" or "next.js".
    static func word(in heard: String) -> String? {
        let phrase = TermCorrections.normalized(heard)
        guard phrase.contains(where: \.isLetter),
              phrase.allSatisfy({ $0.isLetter || "'’-".contains($0) })
        else { return nil }
        return phrase
    }

    /// "“cloud” is an ordinary word. Every “cloud” you say will be written
    /// “Claude”. A phrase like “cloud code” is safer." Until there is
    /// something to write instead, it says only that the word will change.
    static func text(word: String, replacement: String) -> String {
        let replacement = TermCorrections.normalized(replacement)
        let change = replacement.isEmpty ? "will change" : "will be written “\(replacement)”"
        return "“\(word)” is an ordinary word. Every “\(word)” you say \(change). "
            + "A phrase like “\(examplePhrase(with: word))” is safer."
    }

    /// `word` with a second one that goes after a noun, a verb or a name
    /// alike, in the word's own alphabet.
    static func examplePhrase(with word: String) -> String {
        let isCyrillic = word.unicodeScalars.contains { (0x400...0x52F).contains($0.value) }
        let second = isCyrillic ? "код" : "code"
        guard word.lowercased() != second else { return isCyrillic ? "код проекта" : "\(word) review" }
        return "\(word) \(second)"
    }
}
