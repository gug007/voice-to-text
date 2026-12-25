import Foundation

/// What History's Show menu narrows the list to, and in what order: the
/// recording type, Favorites Only, a date range, a length, the model, the app
/// it was pasted into, whether it has a transcript yet, and the sort. The
/// parts are independent — any type with or without favorites, any date with
/// any length — and the whole combines with the text search
/// (`HistorySearch`), which runs on what this leaves.
///
/// View state, like the single Show choice it replaced: not persisted, so a
/// relaunch opens on every recording, newest first. Foundation-only so
/// `Tests/HistoryFilterHarness.swift` can drive it; the model's display name
/// comes in as a closure because the catalog that knows it isn't.
nonisolated struct HistoryFilter: Equatable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case all
        case dictations
        case conversations

        var id: Self { self }

        /// The menu item.
        var title: String {
            switch self {
            case .all: return "All Types"
            case .dictations: return "Dictations"
            case .conversations: return "Conversations"
            }
        }

        /// The Show button's label, which names the type and nothing else —
        /// every other part shows as a token.
        var label: String {
            self == .all ? "All Recordings" : title
        }

        func includes(_ entry: RecordingHistoryEntry) -> Bool {
            switch self {
            case .all: return true
            case .dictations: return (entry.source ?? .dictation) == .dictation
            case .conversations: return entry.source == .meeting
            }
        }
    }

    enum DateRange: String, CaseIterable, Identifiable, Sendable {
        case any
        case today
        case last7Days
        case last30Days
        case thisYear

        var id: Self { self }

        var title: String {
            switch self {
            case .any: return "Any Date"
            case .today: return "Today"
            case .last7Days: return "Last 7 Days"
            case .last30Days: return "Last 30 Days"
            case .thisYear: return "This Year"
            }
        }

        /// "Last 7 days" is today and the six days before it, by the calendar
        /// rather than 168 hours back, so it doesn't change through the day.
        func includes(_ date: Date, now: Date, calendar: Calendar) -> Bool {
            switch self {
            case .any: return true
            case .today: return calendar.isDate(date, inSameDayAs: now)
            case .last7Days: return date >= Self.start(daysBack: 6, from: now, calendar: calendar)
            case .last30Days: return date >= Self.start(daysBack: 29, from: now, calendar: calendar)
            case .thisYear: return calendar.isDate(date, equalTo: now, toGranularity: .year)
            }
        }

        private static func start(daysBack: Int, from now: Date, calendar: Calendar) -> Date {
            let today = calendar.startOfDay(for: now)
            return calendar.date(byAdding: .day, value: -daysBack, to: today) ?? today
        }
    }

    enum Length: String, CaseIterable, Identifiable, Sendable {
        case any
        case underOneMinute
        case oneToTenMinutes
        case overTenMinutes

        var id: Self { self }

        var title: String {
            switch self {
            case .any: return "Any Length"
            case .underOneMinute: return "Under 1 min"
            case .oneToTenMinutes: return "1–10 min"
            case .overTenMinutes: return "Over 10 min"
            }
        }

        /// The bands meet without a gap: exactly 1 min and exactly 10 min are
        /// both "1–10 min".
        func includes(_ seconds: Double) -> Bool {
            switch self {
            case .any: return true
            case .underOneMinute: return seconds < 60
            case .oneToTenMinutes: return seconds >= 60 && seconds <= 600
            case .overTenMinutes: return seconds > 600
            }
        }
    }

    enum Status: String, CaseIterable, Identifiable, Sendable {
        case any
        case transcribed
        case notTranscribed
        case hasSummary

        var id: Self { self }

        var title: String {
            switch self {
            case .any: return "Any Status"
            case .transcribed: return "Transcribed"
            case .notTranscribed: return "Not Transcribed Yet"
            case .hasSummary: return "Has Summary"
            }
        }

        /// "Not transcribed yet" is every row still waiting for a transcript —
        /// failed, saved for later, or an older build's placeholder row.
        func includes(_ entry: RecordingHistoryEntry) -> Bool {
            switch self {
            case .any: return true
            case .transcribed: return !entry.transcriptIsPlaceholder
            case .notTranscribed: return entry.transcriptIsPlaceholder
            case .hasSummary: return entry.summary != nil
            }
        }
    }

    enum Sort: String, CaseIterable, Identifiable, Sendable {
        case newestFirst
        case oldestFirst
        case longestFirst

        var id: Self { self }

        var title: String {
            switch self {
            case .newestFirst: return "Newest First"
            case .oldestFirst: return "Oldest First"
            case .longestFirst: return "Longest First"
            }
        }

        /// Whether the list can keep its date headers. Longest First crosses
        /// days, so it is one run.
        var groupsByDate: Bool { self != .longestFirst }
    }

    /// One part of the filter, for a token that resets it.
    enum Part: Hashable, Sendable {
        case favorites, date, length, model, app, status, sort
    }

    /// A part away from its default, as the removable token shows it.
    struct Token: Identifiable, Equatable, Sendable {
        let part: Part
        let label: String
        var id: Part { part }
    }

    var kind: Kind = .all
    var favoritesOnly = false
    var date: DateRange = .any
    var length: Length = .any
    /// A model's display name, as `modelNames(in:modelName:)` lists them; nil
    /// is Any Model.
    var model: String?
    /// The app the takes were pasted into, as `apps(in:)` lists them; nil is
    /// Any App. Matched by bundle ID, so a renamed app stays one app.
    var app: RecordingHistoryEntry.PasteDestination?
    var status: Status = .any
    var sort: Sort = .newestFirst

    init(kind: Kind = .all) {
        self.kind = kind
    }

    /// Every part at its default: all recordings, newest first.
    var isDefault: Bool { self == HistoryFilter() }

    /// Whether anything hides a recording. The sort hides nothing.
    var narrows: Bool {
        var unsorted = self
        unsorted.sort = .newestFirst
        return !unsorted.isDefault
    }

    /// Every part but the type away from its default, in menu order, each
    /// under its menu title in sentence case: "Last 7 Days" is "Last 7 days".
    /// The type is the Show button's own label.
    var tokens: [Token] {
        var tokens: [Token] = []
        func add(_ part: Part, title: String) {
            tokens.append(Token(part: part, label: String(title.prefix(1)) + title.dropFirst().lowercased()))
        }
        if favoritesOnly { tokens.append(Token(part: .favorites, label: "Favorites")) }
        if date != .any { add(.date, title: date.title) }
        if length != .any { add(.length, title: length.title) }
        if let model { tokens.append(Token(part: .model, label: model)) }
        if let app { tokens.append(Token(part: .app, label: app.name)) }
        if status != .any { add(.status, title: status.title) }
        if sort != .newestFirst { add(.sort, title: sort.title) }
        return tokens
    }

    /// The filter with `part` back at its default — a token's ✕.
    func resetting(_ part: Part) -> HistoryFilter {
        var copy = self
        switch part {
        case .favorites: copy.favoritesOnly = false
        case .date: copy.date = .any
        case .length: copy.length = .any
        case .model: copy.model = nil
        case .app: copy.app = nil
        case .status: copy.status = .any
        case .sort: copy.sort = .newestFirst
        }
        return copy
    }

    // MARK: - Applying

    /// Whether `entry` passes every part. A recording without a transcript
    /// has no model that made one, so a model filter leaves it out.
    func includes(
        _ entry: RecordingHistoryEntry,
        modelName: (RecordingHistoryEntry) -> String?,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        guard kind.includes(entry),
              !favoritesOnly || entry.isFavorited,
              date.includes(entry.createdAt, now: now, calendar: calendar),
              length.includes(entry.durationSeconds),
              status.includes(entry),
              app == nil || entry.pastedInto?.bundleID == app?.bundleID
        else { return false }
        guard let model else { return true }
        return !entry.transcriptIsPlaceholder && modelName(entry) == model
    }

    /// The entries that pass, in this filter's order.
    func apply(
        to entries: [RecordingHistoryEntry],
        modelName: (RecordingHistoryEntry) -> String?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [RecordingHistoryEntry] {
        let kept = narrows
            ? entries.filter { includes($0, modelName: modelName, now: now, calendar: calendar) }
            : entries
        return Self.sorted(kept, by: sort)
    }

    /// `entries` in `sort`'s order. Ties fall back to newest first, then to the
    /// id, so the order is total and a re-sort never shuffles equal rows.
    static func sorted(_ entries: [RecordingHistoryEntry], by sort: Sort) -> [RecordingHistoryEntry] {
        switch sort {
        case .newestFirst:
            return entries.sorted(by: isNewer)
        case .oldestFirst:
            return entries.sorted { isNewer($1, than: $0) }
        case .longestFirst:
            return entries.sorted { lhs, rhs in
                if lhs.durationSeconds != rhs.durationSeconds { return lhs.durationSeconds > rhs.durationSeconds }
                return isNewer(lhs, than: rhs)
            }
        }
    }

    /// The models the Model submenu offers: each display name that made a
    /// transcript still in History, once, alphabetically.
    static func modelNames(
        in entries: [RecordingHistoryEntry],
        modelName: (RecordingHistoryEntry) -> String?
    ) -> [String] {
        var seen = Set<String>()
        for entry in entries where !entry.transcriptIsPlaceholder {
            if let name = modelName(entry) { seen.insert(name) }
        }
        return seen.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The apps the Pasted Into submenu offers: each one a take still in
    /// History went into, once per bundle ID, under the name it had for the
    /// newest of them, alphabetically.
    static func apps(in entries: [RecordingHistoryEntry]) -> [RecordingHistoryEntry.PasteDestination] {
        var newest: [String: (name: String, at: Date)] = [:]
        for entry in entries {
            guard let app = entry.pastedInto else { continue }
            if let known = newest[app.bundleID], known.at >= entry.createdAt { continue }
            newest[app.bundleID] = (app.name, entry.createdAt)
        }
        return newest
            .map { RecordingHistoryEntry.PasteDestination(bundleID: $0.key, name: $0.value.name) }
            .sorted { lhs, rhs in
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.bundleID < rhs.bundleID : order == .orderedAscending
            }
    }

    /// The model name an entry stored at record time, for a model the catalog
    /// no longer has; nil when it stored none.
    static func storedModelName(of entry: RecordingHistoryEntry) -> String? {
        let stored = entry.modelName ?? entry.modelId
        return stored?.isEmpty == false ? stored : nil
    }

    private static func isNewer(_ lhs: RecordingHistoryEntry, than rhs: RecordingHistoryEntry) -> Bool {
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id.uuidString > rhs.id.uuidString
    }
}
