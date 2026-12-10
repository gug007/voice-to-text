import Foundation

/// The last few failures the app showed, newest first, in the card's own
/// words, for "Report a Problem…": the dictation failure card
/// (`DictationController.enterFailureHUD`) and every conversation error
/// (`MeetingController.state`). Memory only: nothing is
/// written to disk, and a relaunch starts empty, so the report says "since
/// VoiceToText started".
@MainActor
final class RecentFailures {
    static let shared = RecentFailures()

    private(set) var entries: [ProblemReport.Failure] = []

    private init() {}

    /// Notes a failure as the card shows it. Call it where the card is put
    /// up, with the message the card leads with.
    func record(_ message: String, at date: Date = Date()) {
        entries = Self.recording(message, at: date, in: entries)
    }

    /// `entries` with the failure added at the front and the oldest dropped
    /// past `ProblemReport.failureLimit`. A blank message isn't kept.
    nonisolated static func recording(
        _ message: String,
        at date: Date,
        in entries: [ProblemReport.Failure]
    ) -> [ProblemReport.Failure] {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        return Array(([ProblemReport.Failure(date: date, message: trimmed)] + entries).prefix(ProblemReport.failureLimit))
    }
}
