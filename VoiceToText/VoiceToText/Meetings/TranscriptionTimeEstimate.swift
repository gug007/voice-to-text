import Foundation

/// How much longer a recording transcribed in parts will take, from how long
/// its finished parts took. Fed a clock that stands still while the Mac
/// sleeps (`ProcessInfo.systemUptime`), so a closed lid isn't work.
///
/// Foundation-only and pure; `Tests/TranscriptionTimeEstimateHarness.swift`
/// covers it.
nonisolated struct TranscriptionTimeEstimate: Equatable, Sendable {
    /// Seconds each finished part took, oldest first.
    private var durations: [Double] = []
    private var completed = 0
    private var total = 0
    private var lastAt: TimeInterval?
    /// A part that took absurdly longer than the rest: held back until a
    /// second one says the work really has slowed down.
    private var suspect: Double?
    /// When it should all be done, as last shown.
    private var deadline: TimeInterval?
    /// The least that is left until another part is done: every part after
    /// the one under way.
    private var floor: Double = 0

    /// How many of the newest parts count.
    private static let window = 6
    private static let absurdFactor = 8.0
    /// How much later than shown a new estimate must be to be believed: under
    /// this it is the wobble between one part and the next.
    private static let wobbleSeconds = 45.0
    private static let wobbleFraction = 0.1

    /// `completed` of `total` parts are done at `time`. Zero starts over; a
    /// count that goes back is a report that arrived late, and changes nothing.
    mutating func note(completed newCompleted: Int, total newTotal: Int, at time: TimeInterval) {
        guard newCompleted > 0, let last = lastAt else {
            self = Self()
            completed = newCompleted
            total = newTotal
            lastAt = time
            return
        }
        guard newCompleted >= completed else { return }
        total = newTotal
        let parts = newCompleted - completed
        guard parts > 0 else { return }
        completed = newCompleted
        lastAt = time
        let each = (time - last) / Double(parts)
        guard each > 0, each.isFinite else { return }
        record(each)
        settle(at: time)
    }

    private mutating func record(_ duration: Double) {
        let isAbsurd = completed > 2 && duration > (perPart ?? .infinity) * Self.absurdFactor
        if isAbsurd, suspect == nil {
            suspect = duration
            return
        }
        if isAbsurd, let suspect { durations.append(suspect) }
        suspect = nil
        durations.append(duration)
        // The first part also paid for the engine's warm-up.
        if completed == 2, let first = durations.first, first > duration {
            durations.removeFirst()
        }
        durations = Array(durations.suffix(Self.window))
    }

    /// The time left at `time`, or nil: before the second part is done, for a
    /// recording that is one part, and once everything is.
    func secondsLeft(at time: TimeInterval) -> TimeInterval? {
        guard total > 1, completed > 1, completed < total, let deadline else { return nil }
        return max(deadline - time, floor)
    }

    func phrase(at time: TimeInterval) -> String? {
        secondsLeft(at: time).map(Self.phrase)
    }

    /// "About 4 minutes left". Coarser the further off it is, so a long wait
    /// doesn't pretend to the minute.
    static func phrase(secondsLeft: TimeInterval) -> String {
        if secondsLeft < 45 { return "Less than a minute left" }
        var minutes = Int((secondsLeft / 60).rounded())
        if minutes <= 1 { return "About a minute left" }
        if minutes > 60 {
            minutes = Int((Double(minutes) / 10).rounded()) * 10
        } else if minutes > 20 {
            minutes = Int((Double(minutes) / 5).rounded()) * 5
        }
        if minutes < 60 { return "About \(minutes) minutes left" }
        let hours = minutes / 60 == 1 ? "1 hour" : "\(minutes / 60) hours"
        return minutes % 60 == 0 ? "About \(hours) left" : "About \(minutes / 60) h \(minutes % 60) min left"
    }

    /// Seconds a part takes: the newest few, their quickest and slowest left
    /// out once there are enough to spare them.
    private var perPart: Double? {
        guard !durations.isEmpty else { return nil }
        let sorted = durations.sorted()
        let kept = sorted.count > 2 ? Array(sorted.dropFirst().dropLast()) : sorted
        return kept.reduce(0, +) / Double(kept.count)
    }

    private mutating func settle(at time: TimeInterval) {
        guard let perPart, completed > 1 else { return }
        let left = perPart * Double(max(0, total - completed))
        let fresh = time + left
        if let shown = deadline, fresh > shown, shown > time,
           fresh - shown < max(Self.wobbleSeconds, Self.wobbleFraction * left) {
            floor = min(perPart * Double(max(0, total - completed - 1)), shown - time)
        } else {
            deadline = fresh
            floor = perPart * Double(max(0, total - completed - 1))
        }
    }
}
