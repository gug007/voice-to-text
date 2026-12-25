import Foundation

struct HistoryFilterHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw HistoryFilterHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

@main
struct HistoryFilterHarness {
    static var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Wednesday 9 December 2026, 15:00 UTC.
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15))!

    static func daysAgo(_ days: Int, hour: Int = 10) -> Date {
        let day = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))!
        return calendar.date(byAdding: .hour, value: hour, to: day)!
    }

    static func entry(
        _ name: String,
        at createdAt: Date,
        seconds: Double = 30,
        source: RecordingHistoryEntry.Source? = nil,
        favorite: Bool = false,
        model: String? = "parakeet",
        status: RecordingHistoryEntry.Status? = nil,
        summary: Bool = false,
        pastedInto: RecordingHistoryEntry.PasteDestination? = nil
    ) -> RecordingHistoryEntry {
        RecordingHistoryEntry(
            id: UUID(),
            createdAt: createdAt,
            transcript: status == nil ? "Transcript of \(name)" : RecordingHistoryEntry.placeholderTranscript,
            audioFileName: "\(name).wav",
            durationSeconds: seconds,
            sampleRate: 16_000,
            modelId: model,
            modelName: model.map { "Stored \($0)" },
            source: source,
            isFavorite: favorite ? true : nil,
            summary: summary ? TranscriptSummary(text: "Summary of \(name)", generatedAt: createdAt, modelId: "gpt", sourceDigest: "x") : nil,
            status: status,
            pastedInto: pastedInto
        )
    }

    /// What the view's catalog lookup does, for two ids it knows.
    static func modelName(_ entry: RecordingHistoryEntry) -> String? {
        switch entry.modelId {
        case "parakeet": return "Parakeet TDT v3"
        case "gpt-4o-transcribe": return "GPT Transcribe"
        default: return HistoryFilter.storedModelName(of: entry)
        }
    }

    // Newest first, as the store keeps them.
    static let today = entry("today", at: daysAgo(0, hour: 9), seconds: 20, favorite: true)
    static let meeting = entry("meeting", at: daysAgo(1), seconds: 2700, source: .meeting, favorite: true, model: "gpt-4o-transcribe", summary: true)
    static let lastWeek = entry("lastWeek", at: daysAgo(6, hour: 1), seconds: 60)
    static let eightDays = entry("eightDays", at: daysAgo(8), seconds: 600, model: "legacy-model")
    static let failed = entry("failed", at: daysAgo(20), seconds: 601, status: .init(kind: .failed, message: "Offline."))
    static let lastYear = entry("lastYear", at: daysAgo(400), seconds: 59, source: .meeting)
    static let all = [today, meeting, lastWeek, eightDays, failed, lastYear]

    static func names(_ filter: HistoryFilter) -> [String] {
        filter.apply(to: all, modelName: modelName, now: now, calendar: calendar).map(\.audioFileName)
            .map { String($0.dropLast(4)) }
    }

    static func main() throws {
        try theDefaultShowsEverythingNewestFirst()
        try typeAndFavoritesCombine()
        try datesCountCalendarDays()
        try lengthBandsMeetWithoutAGap()
        try modelsAreListedFromHistoryAndMatchedByName()
        try appsAreListedAndMatchedByBundleID()
        try statusSplitsTranscribedFromWaiting()
        try partsCombine()
        try sortsAreTotal()
        try tokensNameWhatIsntDefault()
        try resettingAPartLeavesTheOthers()
        try narrowingIgnoresTheSort()
        print("HistoryFilterHarness: all checks passed")
    }

    private static func theDefaultShowsEverythingNewestFirst() throws {
        let filter = HistoryFilter()
        try expect(filter.isDefault, true, "a new filter is the default")
        try expect(names(filter), ["today", "meeting", "lastWeek", "eightDays", "failed", "lastYear"], "everything, newest first")
        let shuffled = [lastYear, today, failed, meeting, eightDays, lastWeek]
        try expect(
            filter.apply(to: shuffled, modelName: modelName, now: now, calendar: calendar).map(\.id),
            all.map(\.id),
            "the default order doesn't depend on the input's"
        )
    }

    private static func typeAndFavoritesCombine() throws {
        try expect(names(HistoryFilter(kind: .dictations)), ["today", "lastWeek", "eightDays", "failed"], "dictations, including rows with no source")
        try expect(names(HistoryFilter(kind: .conversations)), ["meeting", "lastYear"], "conversations")
        var favorites = HistoryFilter()
        favorites.favoritesOnly = true
        try expect(names(favorites), ["today", "meeting"], "favorites of any type")
        favorites.kind = .dictations
        try expect(names(favorites), ["today"], "favorite dictations — the choice the old menu lacked")
        favorites.kind = .conversations
        try expect(names(favorites), ["meeting"], "favorite conversations")
    }

    private static func datesCountCalendarDays() throws {
        var filter = HistoryFilter()
        filter.date = .today
        try expect(names(filter), ["today"], "today")
        filter.date = .last7Days
        try expect(names(filter), ["today", "meeting", "lastWeek"], "the six days before today count, at any hour")
        filter.date = .last30Days
        try expect(names(filter), ["today", "meeting", "lastWeek", "eightDays", "failed"], "last 30 days")
        filter.date = .thisYear
        try expect(names(filter), ["today", "meeting", "lastWeek", "eightDays", "failed"], "this calendar year")
    }

    private static func lengthBandsMeetWithoutAGap() throws {
        var filter = HistoryFilter()
        filter.length = .underOneMinute
        try expect(names(filter), ["today", "lastYear"], "under a minute")
        filter.length = .oneToTenMinutes
        try expect(names(filter), ["lastWeek", "eightDays"], "exactly 1 and exactly 10 minutes are 1–10")
        filter.length = .overTenMinutes
        try expect(names(filter), ["meeting", "failed"], "over ten minutes")
    }

    private static func modelsAreListedFromHistoryAndMatchedByName() throws {
        try expect(
            HistoryFilter.modelNames(in: all, modelName: modelName),
            ["GPT Transcribe", "Parakeet TDT v3", "Stored legacy-model"],
            "each model with a transcript here, once, alphabetically; a retired one by its stored name"
        )
        var filter = HistoryFilter()
        filter.model = "Parakeet TDT v3"
        try expect(names(filter), ["today", "lastWeek", "lastYear"], "a failed take made no transcript, so no model claims it")
        filter.model = "Stored legacy-model"
        try expect(names(filter), ["eightDays"], "a model the catalog no longer has")
        try expect(HistoryFilter.modelNames(in: [failed], modelName: modelName), [], "a failed take adds no model")
    }

    private static func appsAreListedAndMatchedByBundleID() throws {
        typealias App = RecordingHistoryEntry.PasteDestination
        let slack = App(bundleID: "com.slack", name: "Slack")
        let rows = [
            entry("new", at: daysAgo(0), pastedInto: App(bundleID: "com.code", name: "Code")),
            entry("chat", at: daysAgo(1), favorite: true, pastedInto: slack),
            entry("old", at: daysAgo(9), pastedInto: App(bundleID: "com.code", name: "VS Code")),
            entry("kept", at: daysAgo(10)),
            entry("chat2", at: daysAgo(12), pastedInto: slack),
        ]
        func shown(_ filter: HistoryFilter) -> [String] {
            filter.apply(to: rows, modelName: modelName, now: now, calendar: calendar).map { String($0.audioFileName.dropLast(4)) }
        }
        let apps = HistoryFilter.apps(in: rows)
        try expect(apps.map(\.name), ["Code", "Slack"], "each app once, by its newest name, alphabetically")
        try expect(HistoryFilter.apps(in: rows.reversed()), apps, "whatever the order of the rows")
        try expect(HistoryFilter.apps(in: all), [], "takes that weren't pasted add no app")

        var filter = HistoryFilter()
        filter.app = apps[0]
        try expect(shown(filter), ["new", "old"], "an app renamed since is still one app")
        try expect(filter.narrows, true, "an app hides the rest")
        try expect(filter.tokens, [.init(part: .app, label: "Code")], "its token is its name")
        try expect(filter.resetting(.app), HistoryFilter(), "and the token removes it")
        filter.app = slack
        filter.favoritesOnly = true
        try expect(shown(filter), ["chat"], "combines with the rest")
    }

    private static func statusSplitsTranscribedFromWaiting() throws {
        var filter = HistoryFilter()
        filter.status = .notTranscribed
        try expect(names(filter), ["failed"], "waiting for a transcript")
        filter.status = .transcribed
        try expect(names(filter), ["today", "meeting", "lastWeek", "eightDays", "lastYear"], "transcribed")
        filter.status = .hasSummary
        try expect(names(filter), ["meeting"], "has a summary")
    }

    private static func partsCombine() throws {
        var filter = HistoryFilter(kind: .dictations)
        filter.date = .last30Days
        filter.length = .oneToTenMinutes
        filter.sort = .oldestFirst
        try expect(names(filter), ["eightDays", "lastWeek"], "type, date and length narrow together, then sort")
    }

    private static func sortsAreTotal() throws {
        var filter = HistoryFilter()
        filter.sort = .oldestFirst
        try expect(names(filter), ["lastYear", "failed", "eightDays", "lastWeek", "meeting", "today"], "oldest first")
        filter.sort = .longestFirst
        try expect(names(filter), ["meeting", "failed", "eightDays", "lastWeek", "lastYear", "today"], "longest first")

        let twinA = entry("twinA", at: daysAgo(2), seconds: 90)
        let twinB = entry("twinB", at: daysAgo(3), seconds: 90)
        try expect(
            HistoryFilter.sorted([twinB, twinA], by: .longestFirst).map(\.id),
            [twinA.id, twinB.id],
            "equal lengths fall back to newest first"
        )
        let sameTime = daysAgo(4)
        let first = entry("x", at: sameTime)
        let second = entry("y", at: sameTime)
        let forward = HistoryFilter.sorted([first, second], by: .newestFirst).map(\.id)
        let backward = HistoryFilter.sorted([second, first], by: .newestFirst).map(\.id)
        try expect(forward, backward, "equal timestamps still have one order")
        try expect(Set(HistoryFilter.sorted([first, second], by: .oldestFirst).map(\.id)), Set(forward), "oldest first keeps every row")
        try expect(HistoryFilter.sorted([first, second], by: .oldestFirst).map(\.id), forward.reversed(), "oldest first is exactly the reverse")
    }

    private static func tokensNameWhatIsntDefault() throws {
        try expect(HistoryFilter(kind: .conversations).tokens, [], "the type is the button's label, not a token")
        var filter = HistoryFilter()
        filter.favoritesOnly = true
        filter.date = .last7Days
        filter.length = .overTenMinutes
        filter.model = "GPT Transcribe"
        filter.status = .notTranscribed
        filter.sort = .longestFirst
        try expect(
            filter.tokens.map(\.label),
            ["Favorites", "Last 7 days", "Over 10 min", "GPT Transcribe", "Not transcribed yet", "Longest first"],
            "one token per changed part, in menu order"
        )
        try expect(HistoryFilter.Kind.all.label, "All Recordings", "the button reads All Recordings for every type")
        try expect(HistoryFilter.Kind.dictations.label, "Dictations", "and names a chosen type")
    }

    private static func resettingAPartLeavesTheOthers() throws {
        var filter = HistoryFilter(kind: .dictations)
        filter.date = .today
        filter.model = "GPT Transcribe"
        let reset = filter.resetting(.date)
        try expect(reset.date, .any, "the token's part goes back to its default")
        try expect(reset.model, "GPT Transcribe", "the others stay")
        try expect(reset.kind, .dictations, "the type stays")
        try expect(reset.resetting(.model).tokens, [], "nothing left but the type")
    }

    private static func narrowingIgnoresTheSort() throws {
        var filter = HistoryFilter()
        filter.sort = .oldestFirst
        try expect(filter.narrows, false, "a sort hides nothing")
        try expect(filter.isDefault, false, "but it isn't the default")
        filter.length = .underOneMinute
        try expect(filter.narrows, true, "a length does")
    }
}
