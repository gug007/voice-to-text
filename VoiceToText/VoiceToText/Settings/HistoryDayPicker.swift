import SwiftUI

/// History's Jump to a Day popover: one month at a time, a dot under each day
/// with recordings, and what the day under the pointer or the arrow keys
/// holds. Picking a day goes to its recordings in the list.
struct HistoryDayPicker: View {
    let calendar: HistoryDayCalendar
    /// Takes the picked day's row; the caller closes the popover.
    let onPick: (UUID) -> Void
    let onClose: () -> Void

    @State private var month: Date
    /// The day the arrow keys are on.
    @State private var cursor: Date
    @State private var hovered: Date?
    @FocusState private var isGridFocused: Bool
    @Environment(\.motion) private var motion

    private static let cell: CGFloat = 30

    init(calendar: HistoryDayCalendar, onPick: @escaping (UUID) -> Void, onClose: @escaping () -> Void) {
        self.calendar = calendar
        self.onPick = onPick
        self.onClose = onClose
        _month = State(initialValue: calendar.month(of: calendar.newestDay))
        _cursor = State(initialValue: calendar.newestDay)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            header
            VStack(spacing: Space.s1) {
                weekdayRow
                grid
            }
            Text(calendar.summary(of: hovered ?? cursor))
                .typo(.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.inkMuted)
                .lineLimit(1)
                // Each day already reads its own counts.
                .accessibilityHidden(true)
        }
        .frame(width: Self.cell * CGFloat(HistoryDayCalendar.daysInWeek), alignment: .leading)
        .padding(Space.s6)
        .glassSurface(in: Rectangle())
        .onAppear { isGridFocused = true }
    }

    // MARK: - Month

    private var header: some View {
        HStack(spacing: Space.s1) {
            Text(calendar.title(ofMonth: month))
                .typo(.headline)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s4)
            monthButton("chevron.left", label: "Previous month", offset: -1)
            monthButton("chevron.right", label: "Next month", offset: 1)
        }
    }

    private func monthButton(_ systemImage: String, label: String, offset: Int) -> some View {
        let target = calendar.month(month, offsetBy: offset)
        return IconButton(systemImage, label: label) {
            guard let target else { return }
            month = target
            cursor = calendar.landingDay(inMonth: target)
            hovered = nil
            isGridFocused = true
            AccessibilityNotification.Announcement(calendar.title(ofMonth: target)).post()
        }
        .disabled(target == nil)
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(calendar.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .typo(.caption)
                    .foregroundStyle(Palette.inkFaint)
                    .frame(width: Self.cell)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - Days

    /// One focusable grid, as the list behind it is one focusable column: the
    /// arrow keys move the cursor, Return picks, Esc closes.
    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(Array(calendar.weeks(ofMonth: month).enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                        if let date {
                            dayButton(date)
                        } else {
                            Color.clear.frame(width: Self.cell, height: Self.cell)
                        }
                    }
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isGridFocused)
        .onKeyPress(.leftArrow) { moveCursor(by: -1) }
        .onKeyPress(.rightArrow) { moveCursor(by: 1) }
        .onKeyPress(.upArrow) { moveCursor(by: -HistoryDayCalendar.daysInWeek) }
        .onKeyPress(.downArrow) { moveCursor(by: HistoryDayCalendar.daysInWeek) }
        .onKeyPress(.return, phases: .down) { _ in
            pick(cursor)
            return .handled
        }
        .onKeyPress(.escape, phases: .down) { _ in
            onClose()
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(calendar.title(ofMonth: month))
    }

    private func dayButton(_ date: Date) -> some View {
        let hasRecordings = calendar.day(date) != nil
        return Button { pick(date) } label: {
            dayLabel(date, hasRecordings: hasRecordings)
        }
        .buttonStyle(.plain)
        .disabled(!hasRecordings)
        // The arrow keys move between days; Tab moves past all of them.
        .focusable(false)
        .onHover { inside in
            if inside {
                hovered = date
            } else if hovered == date {
                hovered = nil
            }
        }
        .accessibilityLabel(calendar.spokenSummary(of: date) + (date == calendar.today ? ", today" : ""))
        .accessibilityAddTraits(date == cursor ? .isSelected : [])
    }

    /// The number, a dot under a day with recordings, a ring around today, and
    /// ink behind the day the arrow keys are on.
    private func dayLabel(_ date: Date, hasRecordings: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.minimum, style: .continuous)
        let isCursor = date == cursor
        let isFilled = isCursor && hasRecordings
        let isLifted = isCursor || (hasRecordings && date == hovered)
        return Text("\(calendar.number(of: date))")
            .typo(.body)
            .monospacedDigit()
            .foregroundStyle(isFilled ? Palette.onAction : hasRecordings ? Palette.ink : Palette.inkFaint.opacity(0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if hasRecordings {
                    Circle()
                        .fill(isFilled ? Palette.onAction : Palette.inkMuted)
                        .frame(width: 3, height: 3)
                        .padding(.bottom, Space.s1)
                }
            }
            .background(shape.fill(isFilled ? Palette.action : isLifted ? Palette.wellFill : .clear))
            .overlay {
                if date == calendar.today, !isFilled {
                    shape.strokeBorder(Palette.hairlineContrast)
                }
            }
            .padding(1)
            .frame(width: Self.cell, height: Self.cell)
            .contentShape(Rectangle())
            .animation(motion.hover, value: isLifted)
    }

    private func moveCursor(by days: Int) -> KeyPress.Result {
        cursor = calendar.moving(cursor, by: days)
        month = calendar.month(of: cursor)
        hovered = nil
        AccessibilityNotification.Announcement(calendar.spokenSummary(of: cursor)).post()
        return .handled
    }

    private func pick(_ date: Date) {
        guard let day = calendar.day(date) else { return }
        onPick(day.firstID)
    }
}
