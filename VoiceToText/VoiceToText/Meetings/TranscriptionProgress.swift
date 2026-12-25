import Foundation
import Observation

/// How far a transcription is, for everything that says so: the parts done,
/// and the time left once `TranscriptionTimeEstimate` can tell. `timeLeft`
/// counts down by itself between parts and changes only when its words do, so
/// a card that reads it isn't redrawn on a clock.
@Observable
@MainActor
final class TranscriptionProgress {
    private(set) var completedParts = 0
    private(set) var totalParts = 0
    /// "About 4 minutes left"; nil until the second part is done, and for a
    /// recording that goes through in one.
    private(set) var timeLeft: String?

    @ObservationIgnored private var estimate = TranscriptionTimeEstimate()
    @ObservationIgnored private var ticker: Task<Void, Never>?

    /// "Part 3 of 12": the one under way; nil for a recording that is one part.
    var part: String? {
        totalParts > 1 ? "Part \(min(completedParts + 1, totalParts)) of \(totalParts)" : nil
    }

    /// The time left where it is known, the part until then.
    var detail: String? { timeLeft ?? part }

    func note(completed: Int, total: Int) {
        completedParts = completed
        totalParts = total
        estimate.note(completed: completed, total: total, at: Self.now)
        refresh()
        guard ticker == nil, timeLeft != nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self else { return }
                self.refresh()
                if self.timeLeft == nil {
                    self.ticker = nil
                    return
                }
            }
        }
    }

    func reset() {
        ticker?.cancel()
        ticker = nil
        estimate = TranscriptionTimeEstimate()
        completedParts = 0
        totalParts = 0
        timeLeft = nil
    }

    private func refresh() {
        let phrase = estimate.phrase(at: Self.now)
        if phrase != timeLeft { timeLeft = phrase }
    }

    /// Stands still while the Mac sleeps.
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}
