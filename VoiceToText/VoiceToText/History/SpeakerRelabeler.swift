import Foundation

/// Pure display-relabeling for a diarized transcript. Foundation-only and
/// `nonisolated` so it can be unit-tested standalone (see
/// `Tests/SpeakerRelabelerHarness`) and used from any actor.
///
/// A diarized transcript is a sequence of newline-separated turns, each a
/// `Speaker N: text…` line (single-speaker transcripts carry no labels at all —
/// see `DiarizedTranscript.format`). Names are never baked into that stored
/// string; instead a `["Speaker 1": "Kara"]` mapping is applied on the way to
/// the screen. Because two labels can map to the same name, applying the map
/// also merges adjacent turns that end up sharing a display name — that merge is
/// the entire "give two speakers one name" UX.
nonisolated enum SpeakerRelabeler {
    /// The distinct canonical labels ("Speaker 1", "Speaker 2", …) that appear as
    /// line prefixes, in first-appearance order. A "Speaker 2" mentioned inside a
    /// sentence is not a prefix and is ignored; an unlabeled transcript yields [].
    static func speakerLabels(in transcript: String) -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for line in transcript.components(separatedBy: "\n") {
            if let parsed = parsePrefixedLine(line), !seen.contains(parsed.label) {
                seen.insert(parsed.label)
                ordered.append(parsed.label)
            }
        }
        return ordered
    }

    /// Renders `transcript` for display with the given canonical-label → name
    /// map applied. Each line that starts with a canonical `Speaker N: ` prefix
    /// whose label has a non-empty mapped name gets that prefix swapped for
    /// `<Name>: `; unmapped labels and non-prefixed lines are left as-is.
    /// Adjacent lines that end up carrying the same display label are then merged
    /// into one line joined by a single space (mirroring `DiarizedTranscript`).
    /// Returns the input unchanged when the map is empty or nothing it names is
    /// present. Names are trimmed; whitespace-only names are treated as absent.
    static func apply(names: [String: String], to transcript: String) -> String {
        let effective = effectiveNames(names)
        guard !effective.isEmpty, let blocks = renamed(effective, in: transcript) else { return transcript }
        return blocks.map(\.line).joined(separator: "\n")
    }

    private enum Block {
        case labeled(display: String, text: String)
        case raw(String)

        var line: String {
            switch self {
            case .labeled(let display, let text): return "\(display): \(text)"
            case .raw(let line): return line
            }
        }
    }

    /// The lines of `transcript` under the names in `effective`. Nil when they
    /// name no present label: reconstruction would equal the input, which is
    /// kept verbatim rather than risk perturbing whitespace.
    private static func renamed(_ effective: [String: String], in transcript: String) -> [Block]? {
        var blocks: [Block] = []
        var didRename = false
        for line in transcript.components(separatedBy: "\n") {
            guard let parsed = parsePrefixedLine(line) else {
                blocks.append(.raw(line))
                continue
            }
            let display = effective[parsed.label] ?? parsed.label
            if display != parsed.label { didRename = true }
            if case .labeled(let prevDisplay, let prevText)? = blocks.last, prevDisplay == display {
                blocks[blocks.count - 1] = .labeled(display: display, text: prevText + " " + parsed.text)
            } else {
                blocks.append(.labeled(display: display, text: parsed.text))
            }
        }
        return didRename ? blocks : nil
    }

    // MARK: - On screen

    /// A transcript laid out for reading.
    struct Layout: Equatable, Sendable {
        let text: String
        /// Where in `text` each turn's "Kara:" is.
        let names: [Range<String.Index>]
    }

    /// `apply(names:to:)`, with an empty line between turns. Only for the
    /// screen: what is copied and exported stays as `apply` writes it. A
    /// transcript without labels is left as it is.
    static func layout(of transcript: String, names: [String: String]) -> Layout {
        let effective = effectiveNames(names)
        let blocks = renamed(effective, in: transcript) ?? transcript.components(separatedBy: "\n").map { line in
            parsePrefixedLine(line).map { .labeled(display: $0.label, text: $0.text) } ?? .raw(line)
        }
        var lines: [String] = []
        var offsets: [Range<Int>] = []
        var start = 0
        func add(_ line: String) {
            lines.append(line)
            start += line.utf16.count + 1
        }
        for block in blocks {
            if case .labeled(let display, _) = block {
                if let last = lines.last, !last.allSatisfy(\.isWhitespace) { add("") }
                offsets.append(start..<(start + display.utf16.count + 1))
            }
            add(block.line)
        }
        let text = lines.joined(separator: "\n")
        return Layout(text: text, names: offsets.map {
            String.Index(utf16Offset: $0.lowerBound, in: text)..<String.Index(utf16Offset: $0.upperBound, in: text)
        })
    }

    // MARK: - Telling speakers apart

    /// Fewer words than this seldom give a speaker away: "Yes, sure."
    static let quoteWords = 6

    /// What each label is known by when it has no name yet: the first sentence
    /// of `quoteWords` or more it said, or its longest when it never says that
    /// many. A label that says nothing has none.
    static func quotes(in transcript: String) -> [String: String] {
        var quotes: [String: (text: String, words: Int)] = [:]
        for line in transcript.components(separatedBy: "\n") {
            guard let parsed = parsePrefixedLine(line), (quotes[parsed.label]?.words ?? 0) < quoteWords else { continue }
            parsed.text.enumerateSubstrings(in: parsed.text.startIndex..., options: .bySentences) { sentence, _, _, stop in
                guard let sentence = sentence?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                let words = wordCount(of: sentence)
                guard words > quotes[parsed.label]?.words ?? 0 else { return }
                quotes[parsed.label] = (sentence, words)
                stop = words >= quoteWords
            }
        }
        return quotes.mapValues(\.text)
    }

    /// Counted as the language counts them, so Chinese has words too.
    private static func wordCount(of text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in count += 1 }
        return count
    }

    /// The names that actually rename: each trimmed, whitespace-only ones dropped.
    static func effectiveNames(_ names: [String: String]) -> [String: String] {
        var effective: [String: String] = [:]
        for (label, name) in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { effective[label] = trimmed }
        }
        return effective
    }

    /// Splits a line into its canonical label and the text after the `Speaker N: `
    /// prefix, or nil when the line doesn't start with that exact shape. The label
    /// must be at the very start (`Speaker`, a space, one or more ASCII digits,
    /// then `": "`) so a mid-sentence mention never counts.
    static func parsePrefixedLine(_ line: String) -> (label: String, text: String)? {
        let speakerPrefix = "Speaker "
        guard line.hasPrefix(speakerPrefix) else { return nil }
        var index = line.index(line.startIndex, offsetBy: speakerPrefix.count)
        let digitsStart = index
        while index < line.endIndex, ("0"..."9").contains(line[index]) {
            index = line.index(after: index)
        }
        guard index > digitsStart else { return nil }
        let rest = line[index...]
        guard rest.hasPrefix(": ") else { return nil }
        let label = speakerPrefix + line[digitsStart..<index]
        return (label, String(rest.dropFirst(2)))
    }
}
