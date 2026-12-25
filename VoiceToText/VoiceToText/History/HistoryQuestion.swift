import Foundation

/// Asking one question of the whole History: which passages to send, the
/// request that carries them, and reading the numbered citations back out of
/// the answer. Pure and `nonisolated` so `Tests/HistoryQuestionHarness.swift`
/// can drive it with no network; `HistoryAsk` does the sending.
///
/// Privacy is the shape of it. The search runs on this Mac, over transcripts
/// and the insights already generated, and only the best few passages — at
/// most `maxExcerpts` of at most `maxExcerptCharacters` each, never a whole
/// transcript — go to OpenAI with the question.
nonisolated enum HistoryQuestion {
    /// How many passages one question may send.
    static let maxExcerpts = 8
    /// The longest one passage may be: about a paragraph.
    static let maxExcerptCharacters = 400
    /// How many of the passages may come from one recording, so a decision
    /// spread over three meetings isn't crowded out by the longest one.
    static let maxExcerptsPerRecording = 3

    // MARK: - Terms

    /// Words that say nothing about which recording is meant.
    static let stopWords: Set<String> = [
        "a", "about", "above", "after", "again", "all", "also", "am", "an", "and", "any", "are", "as", "at",
        "be", "been", "before", "being", "between", "both", "but", "by", "can", "could", "did", "do", "does",
        "doing", "done", "down", "during", "each", "else", "ever", "for", "from", "get", "got", "had", "has",
        "have", "having", "he", "her", "here", "hers", "him", "his", "how", "i", "if", "in", "into", "is",
        "it", "its", "just", "me", "might", "more", "most", "my", "no", "not", "now", "of", "off", "on",
        "once", "only", "or", "other", "our", "ours", "out", "over", "said", "say", "says", "she", "should",
        "so", "some", "such", "tell", "than", "that", "the", "their", "them", "then", "there", "these",
        "they", "this", "those", "through", "to", "too", "under", "until", "up", "us", "very", "was", "we",
        "were", "what", "when", "where", "which", "while", "who", "whom", "why", "will", "with", "would",
        "you", "your", "yours",
    ]

    /// The question's search terms: lowercased and accent-folded words of two
    /// or more letters (or any number), stop words dropped, each once.
    static func terms(in question: String) -> [String] {
        var seen = Set<String>()
        return words(in: question).filter { word in
            guard !stopWords.contains(word) else { return false }
            guard word.count >= 2 || word.allSatisfy(\.isNumber) else { return false }
            return seen.insert(word).inserted
        }
    }

    /// Lowercased, accent-folded runs of letters and digits.
    static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .split { !($0.isLetter || $0.isNumber) }
            .map(String.init)
    }

    /// Whether `word` counts as `term`. Short terms must match exactly; longer
    /// ones match any word sharing their stem, so "decide" finds "decided" and
    /// "decision", and "invite" finds "invitation".
    static func word(_ word: String, matches term: String) -> Bool {
        TermMatcher(term).matches(word)
    }

    /// A term with its stem worked out once, for matching many words.
    private struct TermMatcher {
        private let stem: String
        private let exact: Bool

        init(_ term: String) {
            exact = term.count < 3
            stem = exact || term.count <= 4 ? term : String(term.prefix(max(4, term.count - 2)))
        }

        func matches(_ word: String) -> Bool {
            exact ? word == stem : word.hasPrefix(stem)
        }
    }

    // MARK: - Offer

    /// The button that hands a search without results to Ask: words that read
    /// as a question are called one, "refunds" isn't.
    static func offerTitle(for words: String) -> String {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        let isQuestion = trimmed.hasSuffix("?") || trimmed.hasSuffix("？") || self.words(in: trimmed).count >= 3
        return isQuestion ? "Ask This Question" : "Ask About This"
    }

    // MARK: - Passages

    /// A recording as the question sees it: the text it may quote from.
    struct Recording: Equatable {
        let id: UUID
        let createdAt: Date
        /// "Conversation" or "Dictation".
        let kind: String
        let passages: [Passage]
    }

    /// One paragraph-sized piece of a recording, with where it came from.
    struct Passage: Equatable {
        /// "Transcript", "Summary", "Action items", or a custom result's title.
        let origin: String
        let text: String
    }

    /// What can be quoted from `entry`: its transcript (with the speaker
    /// names the user gave), summary, action items and custom results, cut
    /// into paragraph-sized passages. Nothing for a recording without a
    /// transcript — its placeholder is not something anyone said.
    static func recording(from entry: RecordingHistoryEntry) -> Recording? {
        guard !entry.transcriptIsPlaceholder else { return nil }
        var passages: [Passage] = []
        func add(_ origin: String, _ text: String) {
            passages += paragraphs(of: text).map { Passage(origin: origin, text: $0) }
        }
        add("Transcript", SpeakerRelabeler.apply(names: entry.speakerNames ?? [:], to: entry.transcript))
        if let summary = entry.summary { add("Summary", summary.text) }
        if let items = entry.actionItems?.items, !items.isEmpty {
            let list = items.map { item in
                "- " + item.text + (item.owner.map { " (\($0))" } ?? "")
            }
            add("Action items", list.joined(separator: "\n"))
        }
        for custom in entry.customInsightList {
            add(custom.title, custom.text)
        }
        guard !passages.isEmpty else { return nil }
        return Recording(
            id: entry.id,
            createdAt: entry.createdAt,
            kind: (entry.source ?? .dictation).displayName,
            passages: passages
        )
    }

    /// `text` as passages of at most `maxCharacters`: each line (a speaker's
    /// turn, a list item, a paragraph) on its own, a longer one cut between
    /// sentences, and a sentence longer than that cut between words.
    static func paragraphs(of text: String, maxCharacters: Int = maxExcerptCharacters) -> [String] {
        var result: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard line.count > maxCharacters else {
                result.append(line)
                continue
            }
            var current = ""
            for sentence in sentences(of: line) {
                if current.isEmpty {
                    current = sentence
                } else if current.count + 1 + sentence.count <= maxCharacters {
                    current += " " + sentence
                } else {
                    result += cut(current, maxCharacters: maxCharacters)
                    current = sentence
                }
            }
            if !current.isEmpty { result += cut(current, maxCharacters: maxCharacters) }
        }
        return result
    }

    /// Sentences, each keeping its closing punctuation.
    private static func sentences(of text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        var previous: Character?
        for character in text {
            if character == " ", let previous, ".!?".contains(previous) {
                sentences.append(current)
                current = ""
            } else {
                current.append(character)
            }
            previous = character
        }
        if !current.isEmpty { sentences.append(current) }
        return sentences.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// A run of text in pieces no longer than `maxCharacters`, split at a space
    /// where there is one.
    private static func cut(_ text: String, maxCharacters: Int) -> [String] {
        var pieces: [String] = []
        var rest = Substring(text)
        while rest.count > maxCharacters {
            let limit = rest.index(rest.startIndex, offsetBy: maxCharacters)
            let split = rest[..<limit].lastIndex(of: " ") ?? limit
            pieces.append(String(rest[..<split]).trimmingCharacters(in: .whitespaces))
            rest = rest[split...].drop { $0 == " " }
        }
        if !rest.isEmpty { pieces.append(String(rest)) }
        return pieces.filter { !$0.isEmpty }
    }

    // MARK: - Choosing excerpts

    /// A passage picked to send, numbered as the answer cites it.
    struct Excerpt: Equatable, Identifiable {
        let number: Int
        let recordingID: UUID
        let createdAt: Date
        let kind: String
        let origin: String
        let text: String
        var id: Int { number }
    }

    /// How often each matcher's term turns up in `text`, in `matchers`' order.
    private static func hits(in text: String, _ matchers: [TermMatcher]) -> [Int] {
        let textWords = words(in: text)
        return matchers.map { matcher in textWords.reduce(0) { $0 + (matcher.matches($1) ? 1 : 0) } }
    }

    /// How well a text matches, from its `hits` per term: each distinct term
    /// it contains counts one, and repeats add a tenth each, up to five — so a
    /// passage that touches every part of the question beats one that says
    /// one word often.
    private static func score(hits: [Int]) -> Double {
        var distinct = 0
        var repeats = 0
        for count in hits where count > 0 {
            distinct += 1
            repeats += min(count - 1, 5)
        }
        return Double(distinct) + Double(repeats) / 10
    }

    /// The passages to send for `question`: the best-matching ones across all
    /// `recordings`, at most `maxExcerptsPerRecording` from one, `maxExcerpts`
    /// in all, numbered from 1. A recording that matches more of the question
    /// as a whole breaks a tie between passages, then the newer one. Empty
    /// when nothing matches — then nothing is sent.
    static func excerpts(for question: String, in recordings: [Recording]) -> [Excerpt] {
        let matchers = terms(in: question).map(TermMatcher.init)
        guard !matchers.isEmpty else { return [] }

        struct Candidate {
            let recording: Recording
            let passage: Passage
            let score: Double
            let recordingScore: Double
            let order: Int
        }
        var candidates: [Candidate] = []
        for recording in recordings {
            // Each passage is read once; the recording's hits are their sum.
            let passageHits = recording.passages.map { hits(in: $0.text, matchers) }
            let recordingHits = passageHits.reduce(into: Array(repeating: 0, count: matchers.count)) { total, hits in
                for index in total.indices { total[index] += hits[index] }
            }
            let recordingScore = score(hits: recordingHits)
            guard recordingScore > 0 else { continue }
            for (passage, hits) in zip(recording.passages, passageHits) {
                let passageScore = score(hits: hits)
                guard passageScore > 0 else { continue }
                candidates.append(Candidate(
                    recording: recording,
                    passage: passage,
                    score: passageScore,
                    recordingScore: recordingScore,
                    order: candidates.count
                ))
            }
        }
        candidates.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.recordingScore != rhs.recordingScore { return lhs.recordingScore > rhs.recordingScore }
            if lhs.recording.createdAt != rhs.recording.createdAt {
                return lhs.recording.createdAt > rhs.recording.createdAt
            }
            return lhs.order < rhs.order
        }

        var taken: [UUID: Int] = [:]
        var excerpts: [Excerpt] = []
        for candidate in candidates where excerpts.count < maxExcerpts {
            let id = candidate.recording.id
            guard taken[id, default: 0] < maxExcerptsPerRecording else { continue }
            taken[id, default: 0] += 1
            excerpts.append(Excerpt(
                number: excerpts.count + 1,
                recordingID: id,
                createdAt: candidate.recording.createdAt,
                kind: candidate.recording.kind,
                origin: candidate.passage.origin,
                text: candidate.passage.text
            ))
        }
        return excerpts
    }

    // MARK: - Request

    static let systemPrompt = """
        You answer questions about the user's own recordings — dictations and \
        conversations — using only the numbered excerpts given. Cite every \
        statement with the number of the excerpt it comes from in square \
        brackets, like [2] or [1][3]. Mention when something was said, from the \
        excerpt's date, when that helps answer the question. If the excerpts \
        don't answer it, say so plainly and don't guess. Answer in the language \
        of the question, in a few sentences or a short list, as plain text \
        without headings.
        """

    /// "[3] Conversation · 3 Dec 2026, 14:05 · Transcript", then the passage.
    static func heading(of excerpt: Excerpt, timeZone: TimeZone) -> String {
        "[\(excerpt.number)] \(excerpt.kind) · \(date(excerpt.createdAt, timeZone: timeZone)) · \(excerpt.origin)"
    }

    /// The question and its excerpts, as the user message.
    static func userMessage(question: String, excerpts: [Excerpt], timeZone: TimeZone) -> String {
        let blocks = excerpts.map { "\(heading(of: $0, timeZone: timeZone))\n\($0.text)" }
        return "Question: \(question)\n\nExcerpts:\n\n" + blocks.joined(separator: "\n\n")
    }

    /// One chat-completions payload, plain text out.
    static func makeBody(
        question: String,
        excerpts: [Excerpt],
        modelId: String,
        timeZone: TimeZone = .current
    ) throws -> Data {
        let payload: [String: Any] = [
            "model": modelId,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userMessage(question: question, excerpts: excerpts, timeZone: timeZone)],
            ],
        ]
        return try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }

    private static func date(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "d MMM yyyy, HH:mm"
        return formatter.string(from: date)
    }

    // MARK: - Answer

    /// The answer as runs of text and citations, in order.
    struct Answer: Equatable {
        enum Part: Equatable {
            case text(String)
            /// An excerpt number the answer cites — always one that was sent.
            case citation(Int)
        }

        let parts: [Part]

        /// Each cited excerpt once, in the order the answer first cites it.
        var citedNumbers: [Int] {
            var seen = Set<Int>()
            return parts.compactMap {
                guard case .citation(let number) = $0, seen.insert(number).inserted else { return nil }
                return number
            }
        }

        /// The answer with its citations written back as "[n]".
        var plainText: String {
            parts.map {
                switch $0 {
                case .text(let text): return text
                case .citation(let number): return "[\(number)]"
                }
            }.joined()
        }
    }

    /// Reads "[2]", "[1][3]", "[1, 3]" and "[1–3]" as citations of excerpts
    /// that were sent (1…`excerptCount`). A bracket naming any other number is
    /// left as text, so a model's stray "[9]" never links to nothing.
    static func parseAnswer(_ content: String, excerptCount: Int) -> Answer {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [Answer.Part] = []
        var pending = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "[",
               let close = text[index...].firstIndex(of: "]"),
               let numbers = citationNumbers(String(text[text.index(after: index)..<close]), count: excerptCount) {
                if !pending.isEmpty {
                    parts.append(.text(pending))
                    pending = ""
                }
                parts += numbers.map(Answer.Part.citation)
                index = text.index(after: close)
            } else {
                pending.append(text[index])
                index = text.index(after: index)
            }
        }
        if !pending.isEmpty { parts.append(.text(pending)) }
        return Answer(parts: parts)
    }

    /// The numbers inside one bracket, or nil when it isn't a citation of
    /// excerpts that were sent.
    private static func citationNumbers(_ inside: String, count: Int) -> [Int]? {
        let items = inside.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !items.isEmpty else { return nil }
        var numbers: [Int] = []
        for item in items {
            let bounds = item.split(whereSeparator: { $0 == "-" || $0 == "–" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard (1...2).contains(bounds.count),
                  let low = Int(bounds[0]),
                  let high = Int(bounds[bounds.count - 1]),
                  low >= 1, high <= count, low <= high
            else { return nil }
            numbers += Array(low...high)
        }
        return numbers
    }
}
