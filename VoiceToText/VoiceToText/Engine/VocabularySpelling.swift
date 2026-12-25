import Foundation

/// The user's vocabulary (Settings → Corrections → Vocabulary) for a model
/// that can't be told it: Parakeet has no prompt and no keywords, and
/// FluidAudio's own biasing, tried on saved recordings, rewrote ordinary words
/// into listed ones ("cloud" to "close", "UI for" to "you for"). So the
/// words are only ever put right where the model wrote one of them already,
/// letter for letter, and got nothing but its capitals, spaces or hyphens
/// wrong: "chat GPT" to "ChatGPT", "Explaincast" to "ExplainCast".
///
/// Even then the words may have been meant as they stand: "the chat view" is
/// not "the ChatView", nor "linked in" LinkedIn. A match made of ordinary
/// words only is left alone, unless the model capitalized each of them as the
/// parts of a name: "Git Hub" is GitHub, "git hub" stays.
nonisolated enum VocabularySpelling {
    /// A place where the text has a listed word's letters but not its spelling.
    struct Match: Equatable, Sendable {
        let range: Range<String.Index>
        let term: String
        /// Lowercased, as written in the text and, for a word written in
        /// pieces, as one: what an ordinary-word check has to be asked about.
        let pieces: [String]
        let joined: String
        /// Written as several words, each with a capital.
        let isNameInPieces: Bool

        fileprivate func isOrdinary(knownWords: Set<String>) -> Bool {
            if knownWords.contains(joined) { return true }
            return !isNameInPieces && pieces.allSatisfy(knownWords.contains)
        }
    }

    /// Fewer letters than this say too little: "ui" and "pr" are too easily
    /// part of something else.
    static let minimumLetters = 3

    static func matches(of vocabulary: [String], in text: String) -> [Match] {
        // Most words are in no way in most texts; this spares them the regex.
        let run = letters(of: text)
        return vocabulary
            .sorted { $0.count > $1.count }
            .filter { run.contains(letters(of: $0)) }
            .flatMap { matches(of: $0, in: text) }
    }

    /// `text` with every match put right that isn't made of `knownWords`.
    /// Where two overlap, the longer listed word wins.
    static func apply(_ matches: [Match], to text: String, knownWords: Set<String>) -> String {
        var result = ""
        var rest = text.startIndex
        for match in kept(matches, knownWords: knownWords) {
            result += text[rest..<match.range.lowerBound] + match.term
            rest = match.range.upperBound
        }
        return result + text[rest...]
    }

    /// `pauses`, the silence after each word of `text` but the last, for the
    /// words as `apply` leaves them: "chat GPT" had one that "ChatGPT" has no
    /// place for, and the paragraphs of a conversation go by the count
    /// (`TranscriptParagraphs.split`).
    static func pauses(
        _ pauses: [Double],
        applying matches: [Match],
        to text: String,
        knownWords: Set<String>
    ) -> [Double] {
        var result = pauses
        // From the end, so the places still to come stay where they are.
        for match in kept(matches, knownWords: knownWords).reversed() {
            let first = gaps(in: text[..<match.range.lowerBound])
            let old = first..<(first + gaps(in: text[match.range]))
            let new = gaps(in: match.term[...])
            guard old.count != new else { continue }
            guard old.upperBound <= result.count else { return pauses }
            result.replaceSubrange(old, with: Array(repeating: 0, count: new))
        }
        return result
    }

    /// The matches that aren't made of `knownWords`, in the order of the text.
    private static func kept(_ matches: [Match], knownWords: Set<String>) -> [Match] {
        var kept: [Match] = []
        for match in matches where !match.isOrdinary(knownWords: knownWords) {
            guard !kept.contains(where: { $0.range.overlaps(match.range) }) else { continue }
            kept.append(match)
        }
        return kept.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// The stretches of white space in `text`, which starts with a word.
    private static func gaps(in text: Substring) -> Int {
        text.indices.count { index in
            text[index].isWhitespace && (index == text.startIndex || !text[text.index(before: index)].isWhitespace)
        }
    }

    /// Part of a longer word, an address, a path or a file name on either
    /// side is not the word: "github.com", "@claude", "my-github-token".
    private static let edgeBefore = "(?<![\\p{L}\\p{M}\\p{N}_@/\\\\.'’-])"
    private static let edgeAfter = "(?![\\p{L}\\p{M}\\p{N}_@/\\\\-])(?!\\.[\\p{L}\\p{N}])(?!['’](?!s\\b)\\p{L})"

    private static func matches(of term: String, in text: String) -> [Match] {
        let letters = letters(of: term)
        guard letters.count >= minimumLetters else { return [] }
        let pattern = letters
            .map { NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: "[ \\-]?")
        guard let regex = try? NSRegularExpression(
            pattern: edgeBefore + pattern + edgeAfter,
            options: [.caseInsensitive]
        ) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { found in
            guard let range = Range(found.range, in: text), text[range] != term else { return nil }
            let pieces = text[range].split(whereSeparator: isSeparator)
            return Match(
                range: range,
                term: term,
                pieces: pieces.map { $0.lowercased() },
                joined: letters,
                isNameInPieces: pieces.count > 1 && pieces.allSatisfy { $0.first?.isUppercase == true }
            )
        }
    }

    /// Everything but the spaces and hyphens, lowercased.
    private static func letters(of text: String) -> String {
        text.filter { !isSeparator($0) }.lowercased()
    }

    private static func isSeparator(_ character: Character) -> Bool {
        character == "-" || character.isWhitespace
    }
}
