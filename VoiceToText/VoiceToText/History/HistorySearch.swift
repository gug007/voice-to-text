import Foundation
import SwiftUI

// MARK: - Date formatting
//
// One source of truth for how a recording's date is written, shared by the row
// label and the search haystack — so typing what you can see on the row always
// matches it.

nonisolated enum RecordingDateFormat {
    /// What the row shows: "Today at 3:42 PM", "Aug 2, 2026 at 9:10 AM".
    static func rowLabel(_ date: Date) -> String {
        rowFormatter.string(from: date)
    }

    /// The absolute spelling, so "august" finds a recording whose row reads
    /// "Today at 3:42 PM". Never displayed — search only.
    static func searchable(_ date: Date) -> String {
        fullFormatter.string(from: date)
    }

    /// The same absolute spelling, shown where nothing above it says the day —
    /// an exported document's title.
    static func fullLabel(_ date: Date) -> String {
        fullFormatter.string(from: date)
    }

    /// "AUGUST 2026" — the month section header (uppercased at render time).
    static func monthLabel(_ date: Date) -> String {
        monthFormatter.string(from: date)
    }

    private static let rowFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .short
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter
    }()
}

// MARK: - Search

/// History search: a linear in-memory scan, and the match highlighting that
/// makes a hit legible in the row.
///
/// No index, no FTS, no SQLite, no migration — and that is a measured decision,
/// not a shortcut. `RecordingHistoryStore` holds plain dictations to a hard
/// **1,200** (200 with audio, 1,000 as text only), the list lives in memory as
/// a flat array (the on-disk `index.json` is only a cache of it), and the caps
/// are compile-time constants with no settings UI and no `UserDefaults` key
/// behind them. Favorites, conversations and recordings with insights or
/// speaker names are kept on top of it, but each of those is made by hand, so a
/// library runs to a thousand or two entries, not tens of thousands. Scanning
/// that is cheap (see `contains`), so there is nothing here for a background
/// actor to do. If a cap ever goes up, or search starts to lag on a big library
/// of long conversations, this is the file to revisit.
enum HistorySearch {
    /// Case- and diacritic-insensitive, per the brief. `.caseInsensitive`
    /// alone would miss "Munchen" → "München".
    nonisolated static let options = SearchSnippet.options

    /// What a recording without a transcript is labelled in its row, and so
    /// what a search for one should match.
    nonisolated static let notTranscribedLabel = "Not transcribed"

    /// The same for a recording saved without one on purpose (Stop & Save).
    /// It still contains "Not transcribed", so one search finds both.
    nonisolated static let notTranscribedYetLabel = "Not transcribed yet"

    nonisolated static func label(for status: RecordingHistoryEntry.Status) -> String {
        status.kind == .deferred ? notTranscribedYetLabel : notTranscribedLabel
    }

    /// The reason shown for a row an older build saved with only a
    /// placeholder and no `status`: nothing recorded why, so the row can't
    /// say more than this.
    nonisolated static let savedWithoutTranscriptReason = "This recording was saved without a transcript."

    /// What a recording without a transcript says about itself — in its row
    /// and to search. Its own `status`, or, for an older build's placeholder
    /// row (see `RecordingHistoryEntry.transcriptIsPlaceholder`), a generic
    /// one, so that row is offered "Transcribe with…" like any other instead
    /// of passing its placeholder off as a transcript. Nil for a row with a
    /// real transcript.
    nonisolated static func untranscribedStatus(of entry: RecordingHistoryEntry) -> RecordingHistoryEntry.Status? {
        if let status = entry.status { return status }
        guard entry.transcriptIsPlaceholder else { return nil }
        return .init(kind: .failed, message: savedWithoutTranscriptReason)
    }

    /// A query splits on whitespace into terms, and **all** terms must match —
    /// so "kara budget" finds the recording where Kara talked about the budget,
    /// not every recording mentioning either.
    nonisolated static func terms(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func isActive(_ query: String) -> Bool {
        !terms(in: query).isEmpty
    }

    /// Narrows `entries` to those matching every term in `query`. An empty or
    /// whitespace-only query returns the input untouched.
    nonisolated static func filter(_ entries: [RecordingHistoryEntry], query: String) -> [RecordingHistoryEntry] {
        let terms = terms(in: query)
        guard !terms.isEmpty else { return entries }
        return entries.filter { matches($0, terms: terms) }
    }

    nonisolated static func matches(_ entry: RecordingHistoryEntry, terms: [String]) -> Bool {
        guard !terms.isEmpty else { return true }
        let stored = storedFields(of: entry)
        // The date fields have to be formatted (two `DateFormatter` runs), so
        // that is done at most once per entry and only for a term the stored
        // text didn't already answer.
        var dates: [String]?
        for term in terms {
            if stored.contains(where: { contains($0, term) }) { continue }
            let formatted = dates ?? dateFields(of: entry)
            dates = formatted
            guard formatted.contains(where: { contains($0, term) }) else {
                return false
            }
        }
        return true
    }

    /// Asked of `NSString`: it finds what `String.range(of:options:)` does, many
    /// times faster, and a query nothing matches reads every transcript there is
    /// at each key typed.
    private nonisolated static func contains(_ text: String, _ term: String) -> Bool {
        (text as NSString).range(of: term, options: options).location != NSNotFound
    }

    /// Everything already in the entry that a query may match: transcript text
    /// (including the alternates a regenerated recording still shows), the
    /// generated summary and action items, every custom result's title and
    /// body, the speaker names the user assigned, the model, the app the take
    /// was pasted into, the name of an imported file, and the recording type.
    ///
    /// The insights are searched because they are often the only place a
    /// conversation's subject is named in plain words — a transcript says
    /// "yeah, so, the thing with the invoices", the summary says "billing".
    /// A custom result is the strongest case of all: its title is three words
    /// the model chose to describe the whole recording ("Meeting Minutes"), and
    /// its text is often a translation, which is the one place a search in the
    /// reader's own language can match a conversation held in another.
    ///
    /// A recording still waiting for a transcript is found by what its row
    /// says instead — why it failed, and the words "Not transcribed" — so
    /// "failed" or "not transcribed" rounds up every take that needs another
    /// go. See `statusFields(of:)`.
    ///
    /// Returned as separate fields rather than one joined string so a match
    /// can't straddle two of them, and so nothing is copied — Swift strings are
    /// COW, so this array is a handful of references.
    nonisolated static func storedFields(of entry: RecordingHistoryEntry) -> [String] {
        var fields: [String] = [entry.transcript]
        if let status = untranscribedStatus(of: entry) {
            fields.append(contentsOf: statusFields(of: status))
        }
        for alternate in entry.alternates ?? [] {
            fields.append(alternate.text)
        }
        if let summary = entry.summary { fields.append(summary.text) }
        for item in entry.actionItems?.items ?? [] {
            fields.append(item.text)
            if let owner = item.owner { fields.append(owner) }
        }
        for custom in entry.customInsightList {
            fields.append(custom.title)
            fields.append(custom.text)
        }
        if let names = entry.speakerNames {
            fields.append(contentsOf: names.values)
        }
        if let modelName = entry.modelName { fields.append(modelName) }
        if let modelId = entry.modelId { fields.append(modelId) }
        if let app = entry.pastedInto { fields.append(app.name) }
        if let fileName = entry.sourceFileName { fields.append(fileName) }
        fields.append((entry.source ?? .dictation).displayName)
        return fields
    }

    /// What a recording without a transcript can be searched by: its reason,
    /// the row's "Not transcribed", and the status kind ("failed"). An empty
    /// balance is worded "out of credit", so the other words people search
    /// for one by — "quota", "billing" — are added for a reason that names any
    /// of them.
    nonisolated static func statusFields(of status: RecordingHistoryEntry.Status) -> [String] {
        var fields = [status.message, label(for: status), status.kind.rawValue]
        if balanceTerms.contains(where: { status.message.range(of: $0, options: options) != nil }) {
            fields.append(balanceTerms.joined(separator: " "))
        }
        return fields
    }

    nonisolated static let balanceTerms = ["quota", "credit", "balance", "billing"]

    /// The date, both as the row writes it ("Yesterday at 22:05") and in its
    /// absolute form ("Monday, 3 August 2026") — so "yesterday" and "august"
    /// both find the same recording.
    nonisolated static func dateFields(of entry: RecordingHistoryEntry) -> [String] {
        [
            RecordingDateFormat.rowLabel(entry.createdAt),
            RecordingDateFormat.searchable(entry.createdAt)
        ]
    }

    // MARK: Where a search matched

    /// The words a search found outside the transcript a row shows, and where
    /// they are.
    nonisolated struct Passage: Equatable, Sendable {
        enum Place: Equatable, Sendable {
            case insight(InsightKind)
            case earlierVersion
        }

        let place: Place
        /// "Summary", "Action Items", a result's own title, "Earlier Version".
        let label: String
        /// The sentence with the match, on one line, "…" where it leaves out
        /// what comes before.
        let text: String
    }

    /// What `entry`'s row shows for a search its transcript has none of the
    /// words of. Nil when the transcript has one, when there is none yet, and
    /// when the match is in something the row shows anyway or that has no
    /// passage: the date, the model, the app, the file.
    nonisolated static func passage(of entry: RecordingHistoryEntry, query: String) -> Passage? {
        let terms = terms(in: query)
        guard !terms.isEmpty, !entry.transcriptIsPlaceholder else { return nil }
        func onScreen(_ transcript: String) -> String {
            SpeakerRelabeler.apply(names: entry.speakerNames ?? [:], to: transcript)
        }
        let transcript = onScreen(entry.transcript)
        guard !terms.contains(where: { contains(transcript, $0) }) else { return nil }

        if let text = entry.summary.flatMap({ excerpt(of: points(in: $0.text, terms: terms), terms: terms) }) {
            return Passage(place: .insight(.summary), label: InsightKind.summary.displayName, text: text)
        }
        for item in entry.actionItems?.items ?? [] {
            let owned = item.owner.map { "\(item.text) — \($0)" }
            if let text = excerpt(of: [item.text], terms: terms) ?? excerpt(of: [owned].compactMap { $0 }, terms: terms) {
                return Passage(place: .insight(.actionItems), label: InsightKind.actionItems.displayName, text: text)
            }
        }
        for custom in entry.customInsightList {
            let isTitled = terms.contains { contains(custom.title, $0) }
            let opening = SummaryLayout.blocks(of: custom.text).first { $0.shape != .heading }?.text
            if let text = excerpt(of: points(in: custom.text, terms: terms), terms: terms) ?? (isTitled ? opening : nil) {
                return Passage(place: .insight(.custom(custom.id)), label: custom.title, text: text)
            }
        }
        for alternate in entry.alternates ?? [] {
            if let text = excerpt(of: onScreen(alternate.text).components(separatedBy: "\n"), terms: terms) {
                return Passage(place: .earlierVersion, label: "Earlier Version", text: text)
            }
        }
        return nil
    }

    /// A summary's or a result's paragraphs and points as its tab shows them.
    /// A heading that matches says little alone, so the first point under it
    /// follows it.
    private nonisolated static func points(in text: String, terms: [String]) -> [String] {
        var points: [String] = []
        var matchedHeading: String?
        for block in SummaryLayout.blocks(of: text) {
            if let heading = matchedHeading {
                points[points.count - 1] = "\(heading): \(block.text)"
                matchedHeading = nil
            } else {
                points.append(block.text)
            }
            if block.shape == .heading, terms.contains(where: { contains(block.text, $0) }) {
                matchedHeading = points.last
            }
        }
        return points
    }

    /// The sentence of `parts` the first match is in. Nil when nothing matches.
    private nonisolated static func excerpt(of parts: [String], terms: [String]) -> String? {
        for (index, part) in parts.enumerated() {
            guard let hit = SearchSnippet.firstMatch(of: terms, in: part)?.lowerBound else { continue }
            var sentence = part.startIndex..<part.endIndex
            part.enumerateSubstrings(in: sentence, options: [.bySentences, .substringNotRequired]) { _, range, _, stop in
                guard range.upperBound > hit else { return }
                sentence = range
                stop = true
            }
            let start = previewStart(showing: hit, in: part, from: sentence.lowerBound, within: 40)
            let isCut = start > part.startIndex || parts[..<index].contains { !$0.allSatisfy(\.isWhitespace) }
            let words = SearchSnippet.collapsed(part[start..<sentence.upperBound])
            return (isCut ? SearchSnippet.ellipsis : "") + words.trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// Where a one-line preview of `text` that would begin at `start` begins so
    /// that the match at `hit` is on it: a few words before a match more than
    /// `reach` characters in.
    nonisolated static func previewStart(
        showing hit: String.Index,
        in text: String,
        from start: String.Index,
        within reach: Int = 60
    ) -> String.Index {
        guard text.distance(from: start, to: hit) > reach else { return start }
        let lead = text.index(hit, offsetBy: -24)
        return text[lead..<hit].firstIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? lead
    }

    // MARK: Highlighting

    /// Every match of any of `query`'s terms in `text`, in reading order,
    /// overlapping ones as one. What `highlighted` marks and what stepping
    /// through a transcript counts, so the two can't disagree.
    nonisolated static func matchRanges(in text: String, query: String) -> [Range<String.Index>] {
        let terms = terms(in: query)
        let found = terms.flatMap { SearchSnippet.ranges(of: $0, in: text) }
        guard terms.count > 1 else { return found }
        var merged: [Range<String.Index>] = []
        for range in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound < last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// Whether `highlighted` would mark anything in `text`.
    nonisolated static func hasMatch(in text: String, query: String) -> Bool {
        terms(in: query).contains { text.range(of: $0, options: options) != nil }
    }

    /// The matched substrings of `text`, marked with the `accent` token as a
    /// background wash and `ink` on top so the hit stays the most readable
    /// thing in the row.
    ///
    /// A real `AttributedString`, not a re-rendered row: the transcript keeps
    /// its selection, its truncation and its line limit, and the highlight is
    /// just two attributes on the runs that matched.
    static func highlighted(_ text: String, query: String) -> AttributedString {
        var attributed = AttributedString(text)
        for found in matchRanges(in: text, query: query) {
            guard let range = Range(found, in: attributed) else { continue }
            attributed[range].backgroundColor = Palette.accent.opacity(0.22)
            attributed[range].foregroundColor = Palette.ink
        }
        return attributed
    }
}

// MARK: - Date sections

/// One labelled run of rows in the History list.
struct HistorySection: Identifiable {
    let id: String
    /// Written in sentence case; the header renders it uppercased.
    let title: String
    let entries: [RecordingHistoryEntry]
}

/// Buckets recordings into Today / Yesterday / This Week / by month — the thing
/// that makes a 200-row list readable at all, and the thing search collapses
/// into a single "Results · N" run.
enum HistoryDateGrouping {
    /// `entries` must already be in display order — newest-first, the store's
    /// invariant, or oldest-first when History's sort asks for it; order is
    /// preserved within and across sections.
    static func sections(
        of entries: [RecordingHistoryEntry],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [HistorySection] {
        var order: [String] = []
        var titles: [String: String] = [:]
        var buckets: [String: [RecordingHistoryEntry]] = [:]

        for entry in entries {
            let bucket = bucket(for: entry.createdAt, now: now, calendar: calendar)
            if buckets[bucket.id] == nil {
                order.append(bucket.id)
                titles[bucket.id] = bucket.title
            }
            buckets[bucket.id, default: []].append(entry)
        }

        return order.map { id in
            HistorySection(id: id, title: titles[id] ?? id, entries: buckets[id] ?? [])
        }
    }

    static func bucket(
        for date: Date,
        now: Date,
        calendar: Calendar
    ) -> (id: String, title: String) {
        if calendar.isDateInToday(date) { return ("today", "Today") }
        if calendar.isDateInYesterday(date) { return ("yesterday", "Yesterday") }
        // Same calendar week and genuinely in the past. A future timestamp (a
        // clock that was wrong when the recording landed) falls through to its
        // month rather than claiming to be part of this week.
        if date < now, calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) {
            return ("thisWeek", "This Week")
        }
        let title = RecordingDateFormat.monthLabel(date)
        return ("month.\(title)", title)
    }
}
