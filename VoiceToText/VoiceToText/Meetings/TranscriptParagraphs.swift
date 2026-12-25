import Foundation

/// Lays a conversation's transcript out in short paragraphs, a blank line
/// between them.
///
/// A paragraph ends only where a sentence does, once it holds about three of
/// them. Where the engine timed its words the break goes to the longest pause
/// among the next few sentence ends: people pause between thoughts, but how
/// long depends on the talk, and "Remove silence" has already cut every long
/// pause to about a second, so no fixed length would do. Without timings the
/// first sentence end is taken. A text without punctuation stays whole.
///
/// Foundation-only so `Tests/TranscriptParagraphsHarness.swift` can pin the
/// rules.
nonisolated enum TranscriptParagraphs {
    static let separator = "\n\n"

    /// Sentences in a paragraph before it may end, unless it is `ample` first.
    static let sentences = 3
    /// Lengths in letters, a Chinese, Japanese or Korean one counting as two.
    /// Nothing under `shortest` stands alone, and past `longest` the next
    /// sentence end is taken whatever the pause.
    static let shortest = 120
    static let ample = 300
    static let longest = 800
    /// Sentence ends compared for the longest pause.
    static let choices = 4
    /// Seconds, as `pauses(in:)` measures them: about half a second under the
    /// silence itself. A shorter one is only the gap between two sentences.
    static let clearPause = 0.3

    // MARK: - An engine's text

    /// `transcript` cleaned up and in paragraphs. One with speaker labels is
    /// already laid out, a line for each turn, and stays that way.
    static func process(
        _ transcript: TimedTranscript,
        capitalizeFirst: Bool = true,
        corrections: inout TermCorrections.Prepared
    ) -> String {
        guard SpeakerRelabeler.speakerLabels(in: transcript.text).isEmpty else {
            return TranscriptPostProcessor.processPreservingLines(
                transcript.text,
                capitalizeFirst: capitalizeFirst,
                corrections: &corrections
            )
        }
        var paragraphs: [String] = []
        for paragraph in split(transcript.text, pauses: transcript.pauses) {
            let processed = TranscriptPostProcessor.process(
                paragraph,
                capitalizeFirst: capitalizeFirst || !paragraphs.isEmpty,
                corrections: &corrections
            )
            if !processed.isEmpty { paragraphs.append(processed) }
        }
        return paragraphs.joined(separator: separator)
    }

    /// The parts of a long recording as one text. A part is cut by the clock,
    /// so the next one starts a paragraph only when a sentence had just ended.
    static func join(_ parts: [String]) -> String {
        parts.reduce(into: "") { text, part in
            let part = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { return }
            if !text.isEmpty {
                let lastWord = text[(text.lastIndex(where: \.isWhitespace) ?? text.startIndex)...].drop(while: \.isWhitespace)
                text += endsSentence(lastWord, before: part[...]) ? separator : " "
            }
            text += part
        }
    }

    // MARK: - Splitting

    /// `text` as paragraphs. `pauses` holds the silence after each word but
    /// the last, in seconds. A line break already in the text stays a break.
    static func split(_ text: String, pauses: [Double]? = nil) -> [String] {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count == 1, let line = lines.first else {
            return lines.flatMap { length(of: $0[...]) > longest ? split($0) : [$0] }
        }

        let words = line.split(whereSeparator: \.isWhitespace)
        // Timings that count other words than the text does are of no use.
        let pauses = pauses?.count == words.count - 1 ? pauses : nil
        let (ends, total) = sentenceEnds(in: line, words: words, pauses: pauses)
        var paragraphs: [String] = []
        var start = line.startIndex
        var startLength = 0
        var next = 0
        while let index = breakIndex(in: ends, from: next, startLength: startLength, total: total, timed: pauses != nil) {
            paragraphs.append(line[start..<ends[index].index].trimmingCharacters(in: .whitespaces))
            start = ends[index].index
            startLength = ends[index].length
            next = index + 1
        }
        paragraphs.append(line[start...].trimmingCharacters(in: .whitespaces))
        return paragraphs
    }

    /// Where a sentence ends: right after its closing mark and quotes.
    private struct SentenceEnd {
        let index: String.Index
        /// Of the text up to here.
        let length: Int
        let pause: Double
    }

    /// Which of `ends` closes the paragraph that begins before `ends[first]`,
    /// or nil when what is left is the last paragraph.
    private static func breakIndex(
        in ends: [SentenceEnd],
        from first: Int,
        startLength: Int,
        total: Int,
        timed: Bool
    ) -> Int? {
        var best: Int?
        var compared = 0
        for index in ends.indices[first...] {
            let end = ends[index]
            guard total - end.length >= shortest else { break }
            let length = end.length - startLength
            guard length >= shortest, index - first + 1 >= sentences || length >= ample else { continue }
            if length > longest, best != nil { return best }
            if best.map({ end.pause > ends[$0].pause }) ?? true { best = index }
            compared += 1
            guard let best, timed, length < longest else { return best }
            if compared >= choices, ends[best].pause >= clearPause { return best }
        }
        guard let best else { return nil }
        return ends[best].pause >= clearPause || total - startLength > longest ? best : nil
    }

    private static func sentenceEnds(
        in line: String,
        words: [Substring],
        pauses: [Double]?
    ) -> (ends: [SentenceEnd], total: Int) {
        var ends: [SentenceEnd] = []
        var total = 0
        var previousEnd = line.startIndex
        for (number, word) in words.enumerated() {
            total += length(of: line[previousEnd..<word.startIndex])
            previousEnd = word.endIndex
            // Chinese and Japanese sentences follow one another without a space.
            var start = word.startIndex
            for index in word.indices where wideTerminators.contains(word[index]) {
                let next = word.index(after: index)
                let end = word[next...].firstIndex { !wideClosers.contains($0) } ?? word.endIndex
                guard end < word.endIndex, !wideTerminators.contains(word[end]), word[end] != "\"" else { continue }
                total += length(of: word[start..<end])
                start = end
                ends.append(SentenceEnd(index: end, length: total, pause: 0))
            }
            total += length(of: word[start...])
            if number < words.count - 1, endsSentence(word, before: line[word.endIndex...]) {
                ends.append(SentenceEnd(index: word.endIndex, length: total, pause: pauses?[number] ?? 0))
            }
        }
        return (ends, total)
    }

    private static func length(of text: Substring) -> Int {
        text.unicodeScalars.reduce(0) { count, scalar in
            switch scalar.value {
            case 0x2E80...0xD7FF, 0xF900...0xFAFF, 0xFF00...0xFF60, 0x20000...0x3FFFF: return count + 2
            default: return count + 1
            }
        }
    }

    // MARK: - Sentence ends

    /// 。and its kind need no space after them.
    private static let wideTerminators: Set<Character> = ["。", "！", "？", "｡"]
    /// The Latin marks, then the full stops and question marks of Arabic,
    /// Urdu, Hindi, Armenian, Amharic, Khmer and Burmese.
    private static let terminators = wideTerminators.union([
        ".", "!", "?", "؟", "۔", "।", "॥", "։", "።", "។", "။",
    ])
    /// Without a space after it a mark that opens a quote as often as it
    /// closes one can't be told apart, so those are left out here.
    private static let wideClosers: Set<Character> = ["”", "’", "」", "』", "）", "】", "》"]
    /// “ closes a German quote.
    private static let closers = wideClosers.union(["\"", "'", ")", "]", "}", "»", "“", "›"])
    /// Beyond the ones that never end a sentence for `TranscriptPostProcessor`.
    /// A word listed by mistake costs little: the next sentence end is near.
    private static let abbreviations = TranscriptPostProcessor.abbreviations.union([
        "prof", "gen", "sen", "gov", "capt", "lt", "sgt", "rev", "hon", "dept",
        "sra", "srta", "dra", "ud", "uds", "mme", "mlle", "dott", "avv",
        "bzw", "usw", "ca", "inkl", "evtl", "ул", "им", "тыс", "млн", "руб", "стр",
    ])
    /// Abbreviations only in front of a number: "No. 5", but "No. I won't."
    private static let numberAbbreviations: Set<String> = ["no", "nr", "núm", "art", "fig", "vol", "sec", "p", "pp"]

    /// Whether `word` ends a sentence, going by `rest`, the text after it.
    /// When in doubt it doesn't: a break too few is never noticed, one inside
    /// a sentence is.
    static func endsSentence(_ word: Substring, before rest: Substring) -> Bool {
        var word = word
        while let last = word.last, closers.contains(last) { word.removeLast() }
        guard let mark = word.last, terminators.contains(mark) else { return false }
        let next = rest.first { $0.isLetter || $0.isNumber }
        // "Really?" he said.
        if let next, next.isLowercase { return false }
        guard mark == "." else { return true }

        let core = word.dropLast().drop { !$0.isLetter && !$0.isNumber }
        // An ellipsis trails off rather than ends.
        guard let last = core.last, last != "." else { return false }
        // The initial of "J. Smith", and "3." as in a list or a German date.
        if core.count == 1, last.isUppercase { return false }
        if core.count <= 2, core.allSatisfy(\.isNumber) { return false }
        // "e.g.", "p.m.", "z.B."
        let parts = core.split(separator: ".")
        if parts.count > 1, parts.allSatisfy({ $0.count <= 2 && $0.allSatisfy(\.isLetter) }) { return false }
        let name = core.lowercased()
        if next?.isNumber == true, numberAbbreviations.contains(name) { return false }
        return !abbreviations.contains(name)
    }

    // MARK: - Timings

    /// A piece of a word as an engine timed it, the space before a new word
    /// included.
    struct TimedPiece {
        let text: String
        let start: Double
        let end: Double
    }

    /// The silence after each word but the last. Measured between sounds: a
    /// punctuation mark is given a time too, often in the middle of the pause
    /// or at its end.
    static func pauses(in pieces: [TimedPiece]) -> [Double] {
        var pauses: [Double] = []
        var lastSound: Double?
        var startsWord = false
        var hasWord = false
        var isUnmeasured = false
        for piece in pieces {
            for character in piece.text where hasWord || !character.isWhitespace {
                if character.isWhitespace {
                    startsWord = true
                    continue
                }
                if startsWord {
                    pauses.append(0)
                    isUnmeasured = true
                }
                startsWord = false
                hasWord = true
            }
            guard piece.text.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            if isUnmeasured, let lastSound { pauses[pauses.count - 1] = max(0, piece.start - lastSound) }
            isUnmeasured = false
            lastSound = piece.end
        }
        return pauses
    }
}
