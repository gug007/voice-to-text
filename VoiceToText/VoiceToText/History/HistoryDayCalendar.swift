import Foundation

/// The month grid behind History's Jump to a Day: which days have recordings
/// in the list as it stands, how many of each kind, and the row a day leads
/// to. Built once as the popover opens. Foundation-only so
/// `Tests/HistoryDayCalendarHarness.swift` can drive it with any calendar.
nonisolated struct HistoryDayCalendar: Identifiable {
    let id = UUID()

    /// One day's recordings.
    struct Day: Equatable {
        /// The day's first row in the list's own order: the newest recording,
        /// unless the list is sorted another way.
        let firstID: UUID
        var dictations = 0
        var conversations = 0

        /// "9 dictations, 2 conversations", leaving out a kind there is none of.
        var counts: String {
            [
                dictations == 0 ? nil : dictations == 1 ? "1 dictation" : "\(dictations) dictations",
                conversations == 0 ? nil : conversations == 1 ? "1 conversation" : "\(conversations) conversations",
            ]
            .compactMap { $0 }
            .joined(separator: ", ")
        }
    }

    /// Six weeks fit any month, so the grid keeps one height.
    static let weeksShown = 6
    static let daysInWeek = 7

    let today: Date
    /// The first day of the oldest and of the newest month on offer.
    let firstMonth: Date
    let lastMonth: Date
    /// The day of the newest recording, where the popover opens.
    let newestDay: Date

    private let calendar: Calendar
    private let days: [Date: Day]
    private let monthFormatter: DateFormatter
    private let dayFormatter: DateFormatter

    /// Nil when `entries`, in the list's order, is empty: there is no day to go to.
    init?(entries: [RecordingHistoryEntry], now: Date = Date(), calendar: Calendar = .current) {
        var days: [Date: Day] = [:]
        for entry in entries {
            let date = calendar.startOfDay(for: entry.createdAt)
            var day = days[date] ?? Day(firstID: entry.id)
            if entry.source == .meeting { day.conversations += 1 } else { day.dictations += 1 }
            days[date] = day
        }
        guard let oldest = days.keys.min(), let newest = days.keys.max() else { return nil }
        self.calendar = calendar
        self.days = days
        newestDay = newest
        today = calendar.startOfDay(for: now)
        firstMonth = Self.month(of: min(oldest, today), in: calendar)
        // A recording dated ahead of the clock still has to be reachable.
        lastMonth = Self.month(of: max(newest, today), in: calendar)
        monthFormatter = Self.formatter("MMMMyyyy", calendar: calendar)
        dayFormatter = Self.formatter("dMMMM", calendar: calendar)
    }

    // MARK: - Months

    func month(of date: Date) -> Date { Self.month(of: date, in: calendar) }

    /// The month `offset` months away, or nil past either end.
    func month(_ month: Date, offsetBy offset: Int) -> Date? {
        guard let moved = calendar.date(byAdding: .month, value: offset, to: month) else { return nil }
        let start = self.month(of: moved)
        return start >= firstMonth && start <= lastMonth ? start : nil
    }

    /// "December 2026".
    func title(ofMonth month: Date) -> String { monthFormatter.string(from: month) }

    /// The month as `weeksShown` rows of seven, starting on the calendar's own
    /// first weekday; nil where a cell belongs to another month.
    func weeks(ofMonth month: Date) -> [[Date?]] {
        let start = self.month(of: month)
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 0
        let leading = (calendar.component(.weekday, from: start) - calendar.firstWeekday + Self.daysInWeek) % Self.daysInWeek
        let cells = (0..<Self.weeksShown * Self.daysInWeek).map { index -> Date? in
            let day = index - leading
            return (0..<count).contains(day) ? self.day(start, offsetBy: day) : nil
        }
        return stride(from: 0, to: cells.count, by: Self.daysInWeek).map { Array(cells[$0..<$0 + Self.daysInWeek]) }
    }

    /// "M T W T F S S", from the calendar's own first weekday.
    var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    // MARK: - Days

    /// The day's recordings; nil when it has none.
    func day(_ date: Date) -> Day? { days[date] }

    func number(of date: Date) -> Int { calendar.component(.day, from: date) }

    /// "16 December: 9 dictations, 2 conversations".
    func summary(of date: Date) -> String {
        "\(dayFormatter.string(from: date)): \(day(date)?.counts ?? "no recordings")"
    }

    /// The same as VoiceOver reads it, a comma for the colon.
    func spokenSummary(of date: Date) -> String {
        "\(dayFormatter.string(from: date)), \(day(date)?.counts ?? "no recordings")"
    }

    /// Where an arrow key takes the cursor: `offset` days away, stopping at
    /// the first month's first day and at today (or a later recording).
    func moving(_ date: Date, by offset: Int) -> Date {
        let moved = day(date, offsetBy: offset)
        guard moved >= firstMonth, moved <= max(today, newestDay) else { return date }
        return moved
    }

    /// The day the cursor takes in a month just turned to: its newest with
    /// recordings, else its first.
    func landingDay(inMonth month: Date) -> Date {
        let start = self.month(of: month)
        return days.keys.filter { self.month(of: $0) == start }.max() ?? start
    }

    /// Whole calendar days, so a day the clocks change on is still one step.
    /// Re-normalized because midnight itself can be the hour that is skipped.
    private func day(_ date: Date, offsetBy offset: Int) -> Date {
        // From noon, which no clock change moves into another day.
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        return calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: noon) ?? noon)
    }

    // MARK: - Private

    private static func month(of date: Date, in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date).map { calendar.startOfDay(for: $0.start) }
            ?? calendar.startOfDay(for: date)
    }

    private static func formatter(_ template: String, calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = calendar.locale ?? .current
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }
}
