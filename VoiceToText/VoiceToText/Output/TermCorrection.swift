import Foundation

/// A fix made to every transcript: wherever the engine writes `heard`,
/// `replacement` goes in its place. Most are learned from what the user types
/// over on the review card (`TermCorrectionLearner`); the rest are typed into
/// Settings → Corrections.
nonisolated struct TermCorrection: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    /// What the engine writes: one or more words, matched whole and whatever
    /// their case.
    var heard: String
    /// What it should have written, used exactly as spelled here.
    var replacement: String
    /// Picked up from an edit on the review card rather than typed into Settings.
    var isLearned: Bool

    init(id: UUID = UUID(), heard: String, replacement: String, isLearned: Bool = false) {
        self.id = id
        self.heard = TermCorrections.normalized(heard)
        self.replacement = TermCorrections.normalized(replacement)
        self.isLearned = isLearned
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            heard: try container.decode(String.self, forKey: .heard),
            replacement: try container.decode(String.self, forKey: .replacement),
            isLearned: try container.decodeIfPresent(Bool.self, forKey: .isLearned) ?? false
        )
    }

    /// Neither side is empty and the two differ, so applying it does something.
    var isUsable: Bool {
        !heard.isEmpty && !replacement.isEmpty && heard != replacement
    }
}

/// How often a correction has changed a transcript, which Settings shows
/// under it so one that no longer earns its place can be spotted and
/// removed. Kept beside the list, keyed by the correction's id, rather than
/// in `TermCorrection`: a count changes with every dictation, and the list
/// is what the review card's proposals and Undo compare and put back.
nonisolated struct TermCorrectionUsage: Codable, Hashable, Sendable {
    /// Transcripts it changed, counted per replacement made
    /// (`TermCorrections.Prepared.fixes`).
    var fixes: Int = 0
    var lastFixed: Date?
    /// When counting began: when the correction was added, or, for one
    /// older than the count, the first launch that kept one.
    var since: Date

    /// Days without a fix after which a correction reads as not needed.
    static let staleDays = 60

    /// "Fixed 14 times · last today", "Fixed once · last 3 days ago", "Not
    /// needed in 60 days". Days are calendar days, so a fix last night is
    /// "yesterday" this morning.
    func caption(now: Date, calendar: Calendar = .current) -> String {
        let stale = "not needed in \(Self.staleDays) days"
        guard fixes > 0, let lastFixed else {
            return Self.days(from: since, to: now, calendar: calendar) >= Self.staleDays
                ? "Not needed in \(Self.staleDays) days"
                : "Not needed yet"
        }
        let count = fixes == 1 ? "Fixed once" : "Fixed \(fixes.formatted()) times"
        let ago = Self.days(from: lastFixed, to: now, calendar: calendar)
        switch ago {
        case ..<1: return "\(count) · last today"
        case 1: return "\(count) · last yesterday"
        case ..<Self.staleDays: return "\(count) · last \(ago) days ago"
        default: return "\(count) · \(stale)"
        }
    }

    private static func days(from start: Date, to end: Date, calendar: Calendar) -> Int {
        calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: start),
            to: calendar.startOfDay(for: end)
        ).day ?? 0
    }
}

/// Applies corrections to a transcript. Pure and Foundation-only so
/// `Tests/TermCorrectionHarness.swift` can compile it standalone.
nonisolated enum TermCorrections {

    /// `text` with every correction made. A phrase matches only as whole
    /// words — "cloud code" is left alone inside "icloud codes", "don" inside
    /// "don't" — in any case, and across whatever whitespace separates its
    /// words. Every phrase is looked for in `text` as it came in, so what one
    /// correction writes is never corrected again; where two matches
    /// overlap, the longer phrase wins, so "клод код" wins over "клод".
    static func apply(_ corrections: [TermCorrection], to text: String) -> String {
        var prepared = Prepared(corrections)
        return prepared.apply(to: text)
    }

    /// `list` with `correction` in it. A phrase has one correction: a second
    /// for the same words replaces the first.
    static func placing(_ correction: TermCorrection, in list: [TermCorrection]) -> [TermCorrection] {
        var updated = list
        let heardKey = key(correction.heard)
        updated.removeAll { $0.id != correction.id && key($0.heard) == heardKey }
        if let index = updated.firstIndex(where: { $0.id == correction.id }) {
            updated[index] = correction
        } else {
            updated.append(correction)
        }
        return updated
    }

    /// `list` with a removed `correction` back at `index`, where it was: the
    /// Undo for a removal. Whatever was added or changed since stays, except
    /// a correction for the same words, which the one asked back replaces.
    static func restoring(_ correction: TermCorrection, at index: Int, in list: [TermCorrection]) -> [TermCorrection] {
        guard !list.contains(where: { $0.id == correction.id }) else { return list }
        let heardKey = key(correction.heard)
        var updated = list.filter { key($0.heard) != heardKey }
        updated.insert(correction, at: min(max(index, 0), updated.count))
        return updated
    }

    /// The words added by hand with a removed `word` back at `index`, and
    /// the `key`s taken out without its own: the Undo for a word's removal,
    /// which leaves alone the words added or taken out since. `index` is nil
    /// for a word a correction brings, which was never among the added.
    static func restoringWord(
        _ word: String,
        at index: Int?,
        added: [String],
        removed: Set<String>
    ) -> (added: [String], removed: Set<String>) {
        let wordKey = key(word)
        var added = added
        if let index, !added.contains(where: { key($0) == wordKey }) {
            added.insert(word, at: min(max(index, 0), added.count))
        }
        return (added, removed.subtracting([wordKey]))
    }

    /// Corrections ready to make in one text after another: put in order
    /// once, each matcher built the first time its phrase turns up.
    struct Prepared {
        private struct Rule {
            /// The correction's, so a fix it makes counts for it.
            let id: UUID
            let words: [Substring]
            /// The phrase's length, which decides between overlapping matches.
            let length: Int
            /// The phrase's first word, lowercased, as bytes.
            let needle: [UInt8]
            let replacement: String
            var matcher: NSRegularExpression?
            var isBuilt = false
        }

        private var rules: [Rule]

        /// How many times each correction, by id, has changed the texts made
        /// so far — what Settings shows as "Fixed 14 times". A match the
        /// engine already spelled as the replacement changes nothing and
        /// isn't counted, so a correction stops adding up once the model
        /// hears its term right.
        private(set) var fixes: [UUID: Int] = [:]

        init(_ corrections: [TermCorrection]) {
            rules = corrections
                .map { (correction: $0, length: $0.heard.count) }
                .sorted { $0.length > $1.length }
                .compactMap { entry in
                    guard entry.correction.isUsable else { return nil }
                    let words = entry.correction.heard.split(whereSeparator: \.isWhitespace)
                    guard let first = words.first else { return nil }
                    return Rule(
                        id: entry.correction.id,
                        words: words,
                        length: entry.length,
                        needle: Array(first.lowercased().utf8),
                        replacement: entry.correction.replacement
                    )
                }
        }

        mutating func apply(to text: String) -> String {
            guard !rules.isEmpty, !text.isEmpty else { return text }
            let folded = text.lowercased()
            let whole = NSRange(text.startIndex..., in: text)
            var found: [(range: NSRange, rule: Int)] = []
            for index in rules.indices {
                // Most corrections match nothing in most transcripts; this
                // spares them the regex.
                guard Self.mentions(folded, rules[index].needle) else { continue }
                if !rules[index].isBuilt {
                    rules[index].matcher = TermCorrections.matcher(for: rules[index].words)
                    rules[index].isBuilt = true
                }
                guard let regex = rules[index].matcher else { continue }
                found += regex.matches(in: text, range: whole).map { ($0.range, index) }
            }
            guard !found.isEmpty else { return text }
            // Where matches overlap, the longer phrase wins, then the earlier.
            found.sort {
                rules[$0.rule].length != rules[$1.rule].length
                    ? rules[$0.rule].length > rules[$1.rule].length
                    : $0.range.location < $1.range.location
            }
            var kept: [(range: NSRange, rule: Int)] = []
            for match in found {
                let at = Self.insertionPoint(of: match.range, in: kept)
                let clearsBefore = at == 0 || NSMaxRange(kept[at - 1].range) <= match.range.location
                let clearsAfter = at == kept.count || NSMaxRange(match.range) <= kept[at].range.location
                guard clearsBefore, clearsAfter else { continue }
                kept.insert(match, at: at)
            }
            var result = ""
            var rest = text.startIndex
            for (range, rule) in kept {
                guard let match = Range(range, in: text) else { continue }
                result += text[rest..<match.lowerBound]
                result += rules[rule].replacement
                if text[match] != rules[rule].replacement {
                    fixes[rules[rule].id, default: 0] += 1
                }
                rest = match.upperBound
            }
            result += text[rest...]
            return result
        }

        /// Where a match starting at `range` goes in `kept`, which is in
        /// text order and has no overlaps.
        private static func insertionPoint(of range: NSRange, in kept: [(range: NSRange, rule: Int)]) -> Int {
            var low = 0
            var high = kept.count
            while low < high {
                let middle = (low + high) / 2
                if kept[middle].range.location < range.location {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }

        /// Whether `needle`'s bytes are somewhere in `folded`. Says yes when
        /// it cannot look, which leaves the answer to the regex.
        private static func mentions(_ folded: String, _ needle: [UInt8]) -> Bool {
            folded.utf8.withContiguousStorageIfAvailable { text in
                needle.withUnsafeBufferPointer {
                    memmem(text.baseAddress, text.count, $0.baseAddress, $0.count) != nil
                }
            } ?? true
        }
    }

    /// The words to hint to the model (Settings → Corrections → Vocabulary):
    /// what each usable correction writes, in list order, then the words the
    /// user added, less the ones they took out — `removed` holds `key`s. Each
    /// phrase once, as first spelled. Filled from the corrections because a
    /// term worth fixing is worth asking for: heard right the first time it
    /// needs no fix, and a new mishearing no correction knows yet doesn't
    /// slip through.
    static func vocabulary(from corrections: [TermCorrection], added: [String], removed: Set<String>) -> [String] {
        var seen = removed
        var words: [String] = []
        for phrase in corrections.filter(\.isUsable).map(\.replacement) + added.map(normalized) {
            guard !phrase.isEmpty, seen.insert(key(phrase)).inserted else { continue }
            words.append(phrase)
        }
        return words
    }

    /// The words typed into Add Word, where several can go at once,
    /// separated by commas, semicolons or lines. A comma never stays inside
    /// a word: the engines are sent the vocabulary as a comma-separated list,
    /// where it would split the word in two.
    static func vocabularyEntries(in text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline })
            .map { normalized(String($0)) }
            .filter { !$0.isEmpty }
    }

    /// A phrase as it is stored: NFC, trimmed, single-spaced.
    static func normalized(_ phrase: String) -> String {
        phrase.precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// What two phrases are compared by: the same words in any case are the
    /// same phrase.
    static func key(_ phrase: String) -> String {
        normalized(phrase).lowercased()
    }

    /// Letters, combining marks, digits and underscores on either side mean
    /// the match is part of a longer word. So does an apostrophe and a letter
    /// after it — "don" in "don't" — except a possessive "'s" ending the
    /// word. Before it an apostrophe is an elision, "l'" or "d'", and the
    /// word that follows is whole.
    private static let wordEdgeBefore = "(?<![\\p{L}\\p{M}\\p{N}_])"
    private static let wordEdgeAfter = "(?![\\p{L}\\p{M}\\p{N}_])(?!['’](?!s(?![\\p{L}\\p{M}\\p{N}_]))\\p{L})"

    fileprivate static func matcher(for words: [Substring]) -> NSRegularExpression? {
        let phrase = words
            .map { NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: "\\s+")
        return try? NSRegularExpression(
            pattern: wordEdgeBefore + phrase + wordEdgeAfter,
            options: [.caseInsensitive]
        )
    }
}
