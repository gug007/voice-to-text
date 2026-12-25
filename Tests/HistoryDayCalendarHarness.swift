import Foundation

struct HistoryDayCalendarHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw HistoryDayCalendarHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

@main
struct HistoryDayCalendarHarness {
    static func makeCalendar(_ zone: String = "UTC", locale: String = "en_GB", firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.locale = Locale(identifier: locale)
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func entry(at createdAt: Date, _ source: RecordingHistoryEntry.Source? = nil) -> RecordingHistoryEntry {
        RecordingHistoryEntry(
            id: UUID(), createdAt: createdAt, transcript: "t", audioFileName: "a.wav",
            durationSeconds: 5, sampleRate: 16_000, modelId: nil, modelName: nil, source: source
        )
    }

    static func main() throws {
        try anEmptyListHasNoCalendar()
        try daysCountEachKindAndLeadToTheirFirstRow()
        try monthsStartOnTheUsersFirstWeekday()
        try monthsStopAtTheOldestAndTheCurrentOne()
        try clockChangesDontMoveADay()
        try arrowKeysStayInRange()
        try turningAMonthLandsOnItsNewestDay()
        try summariesReadInTheUsersLocale()
        print("HistoryDayCalendarHarness: all checks passed")
    }

    private static func anEmptyListHasNoCalendar() throws {
        try expect(HistoryDayCalendar(entries: [], now: Date(), calendar: makeCalendar()) == nil, true, "nothing listed, nowhere to go")
    }

    private static func daysCountEachKindAndLeadToTheirFirstRow() throws {
        let calendar = makeCalendar()
        let evening = entry(at: date(2026, 12, 16, 23, 59, in: calendar), .meeting)
        let morning = entry(at: date(2026, 12, 16, 0, 0, in: calendar))
        let noon = entry(at: date(2026, 12, 16, 12, in: calendar), .dictation)
        let day = date(2026, 12, 16, in: calendar)
        let now = date(2026, 12, 24, 15, in: calendar)
        let newestFirst = HistoryDayCalendar(entries: [evening, noon, morning], now: now, calendar: calendar)!
        try expect(newestFirst.day(day), .init(firstID: evening.id, dictations: 2, conversations: 1), "midnight to midnight, by kind")
        try expect(newestFirst.day(date(2026, 12, 17, in: calendar)), nil, "the next day has none")
        try expect(newestFirst.newestDay, day, "opens on the newest recording's day")
        try expect(newestFirst.today, date(2026, 12, 24, in: calendar), "today is a day, not a moment")
        let longestFirst = HistoryDayCalendar(entries: [noon, evening, morning], now: now, calendar: calendar)!
        try expect(longestFirst.day(day)?.firstID, noon.id, "in another order, the day's first row in that order")
    }

    private static func monthsStartOnTheUsersFirstWeekday() throws {
        // December 2026 starts on a Tuesday and has 31 days.
        func grid(firstWeekday: Int) -> (HistoryDayCalendar, [[Int?]]) {
            let calendar = makeCalendar(firstWeekday: firstWeekday)
            let december = date(2026, 12, 9, in: calendar)
            let days = HistoryDayCalendar(entries: [entry(at: december)], now: december, calendar: calendar)!
            return (days, days.weeks(ofMonth: december).map { $0.map { $0.map(days.number(of:)) } })
        }
        let (monday, mondayGrid) = grid(firstWeekday: 2)
        try expect(monday.weekdaySymbols, ["M", "T", "W", "T", "F", "S", "S"], "Monday first")
        try expect(mondayGrid[0], [nil, 1, 2, 3, 4, 5, 6], "the 1st is a Tuesday")
        try expect(mondayGrid[4], [28, 29, 30, 31, nil, nil, nil], "the month ends where it ends")
        let (sunday, sundayGrid) = grid(firstWeekday: 1)
        try expect(sunday.weekdaySymbols, ["S", "M", "T", "W", "T", "F", "S"], "Sunday first")
        try expect(sundayGrid[0], [nil, nil, 1, 2, 3, 4, 5], "one column later")
        for week in mondayGrid + sundayGrid { try expect(week.count, 7, "seven columns") }
        try expect(mondayGrid.count, 6, "always six rows, so the popover keeps its height")
        try expect(mondayGrid.flatMap { $0 }.compactMap { $0 }, Array(1...31), "every day once")

        // A 31-day month whose 1st falls in the last column needs all six rows.
        let calendar = makeCalendar()
        let august = date(2026, 8, 31, in: calendar)
        let days = HistoryDayCalendar(entries: [entry(at: august)], now: august, calendar: calendar)!
        let weeks = days.weeks(ofMonth: august).map { $0.map { $0.map(days.number(of:)) } }
        try expect(weeks[5][0], 31, "the 31st on the sixth row")
        let february = date(2027, 2, 1, in: calendar)
        try expect(days.weeks(ofMonth: february).flatMap { $0 }.compactMap { $0 }.count, 28, "February")
    }

    private static func monthsStopAtTheOldestAndTheCurrentOne() throws {
        let calendar = makeCalendar()
        let october = date(2026, 10, 31, 9, in: calendar)
        let days = HistoryDayCalendar(entries: [entry(at: october)], now: date(2026, 12, 24, in: calendar), calendar: calendar)!
        let start = days.month(of: october)
        try expect(start, date(2026, 10, 1, in: calendar), "a month is its first day")
        try expect(days.month(start, offsetBy: -1), nil, "nothing before the first recording's month")
        let december = days.month(start, offsetBy: 2)
        try expect(december, date(2026, 12, 1, in: calendar), "up to the current month, recordings or not")
        try expect(days.month(december!, offsetBy: 1), nil, "and not past it")
        let ahead = HistoryDayCalendar(entries: [entry(at: date(2027, 1, 2, in: calendar))], now: date(2026, 12, 24, in: calendar), calendar: calendar)!
        try expect(ahead.lastMonth, date(2027, 1, 1, in: calendar), "a recording dated ahead of the clock can be reached")
        try expect(ahead.firstMonth, date(2026, 12, 1, in: calendar), "from the current month")
    }

    private static func clockChangesDontMoveADay() throws {
        // New York loses an hour on 8 March 2026 and gains one on 1 November;
        // Santiago's clocks skip midnight itself on 6 September 2026.
        for (zone, year, month, count) in [("America/New_York", 2026, 3, 31), ("America/New_York", 2026, 11, 30), ("America/Santiago", 2026, 9, 30)] {
            let calendar = makeCalendar(zone)
            let entries = (1...count).map { entry(at: date(year, month, $0, 12, in: calendar)) }
            let days = HistoryDayCalendar(entries: entries, now: date(year, month, count, 18, in: calendar), calendar: calendar)!
            let shown = days.weeks(ofMonth: entries[0].createdAt).flatMap { $0 }.compactMap { $0 }
            try expect(shown.map(days.number(of:)), Array(1...count), "\(zone) \(month): each day once")
            try expect(shown.compactMap { days.day($0)?.firstID }, entries.map(\.id), "\(zone) \(month): each day finds its recording")
            var walked = shown[0]
            for expected in shown.dropFirst() {
                walked = days.moving(walked, by: 1)
                try expect(walked, expected, "\(zone) \(month): one step is one day")
            }
        }
    }

    private static func arrowKeysStayInRange() throws {
        let calendar = makeCalendar()
        let days = HistoryDayCalendar(
            entries: [entry(at: date(2026, 11, 20, in: calendar))],
            now: date(2026, 12, 24, 10, in: calendar),
            calendar: calendar
        )!
        let today = days.today
        try expect(days.moving(today, by: 1), today, "not past today")
        try expect(days.moving(today, by: -7), date(2026, 12, 17, in: calendar), "a week up")
        let first = date(2026, 11, 1, in: calendar)
        try expect(days.moving(first, by: -1), first, "not before the first month")
        try expect(days.moving(date(2026, 11, 30, in: calendar), by: 1), date(2026, 12, 1, in: calendar), "across a month's end")
    }

    private static func turningAMonthLandsOnItsNewestDay() throws {
        let calendar = makeCalendar()
        let days = HistoryDayCalendar(
            entries: [2, 17, 9].map { entry(at: date(2026, 10, $0, 8, in: calendar)) },
            now: date(2026, 12, 24, in: calendar),
            calendar: calendar
        )!
        try expect(days.landingDay(inMonth: date(2026, 10, 1, in: calendar)), date(2026, 10, 17, in: calendar), "the newest with recordings")
        try expect(days.landingDay(inMonth: date(2026, 11, 1, in: calendar)), date(2026, 11, 1, in: calendar), "else the first")
    }

    private static func summariesReadInTheUsersLocale() throws {
        func days(_ locale: String) -> (HistoryDayCalendar, Date) {
            let calendar = makeCalendar(locale: locale)
            let day = date(2026, 12, 16, 9, in: calendar)
            let entries = Array(repeating: 0, count: 9).map { _ in entry(at: day) } + [entry(at: day, .meeting), entry(at: day, .meeting)]
            return (HistoryDayCalendar(entries: entries, now: day, calendar: calendar)!, calendar.startOfDay(for: day))
        }
        let (british, day) = days("en_GB")
        try expect(british.summary(of: day), "16 December: 9 dictations, 2 conversations", "under the grid")
        try expect(british.spokenSummary(of: day), "16 December, 9 dictations, 2 conversations", "to VoiceOver")
        try expect(british.title(ofMonth: day), "December 2026", "the month")
        try expect(british.summary(of: day.addingTimeInterval(86_400)), "17 December: no recordings", "an empty day")
        try expect(days("en_US").0.summary(of: day), "December 16: 9 dictations, 2 conversations", "in the American order")
        try expect(HistoryDayCalendar.Day(firstID: UUID(), dictations: 1).counts, "1 dictation", "one of one kind")
        try expect(HistoryDayCalendar.Day(firstID: UUID(), conversations: 1).counts, "1 conversation", "or of the other")
    }
}
