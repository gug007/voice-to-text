import Foundation

nonisolated extension RecordingHistoryEntry.Status {
    /// Compared as a whole by `resumesAtLaunch`, so rewording the message
    /// brings every silent recording already on a phone back at each launch.
    static let noSpeech = RecordingHistoryEntry.Status(kind: .failed, message: "No speech was found in this recording.")
}

nonisolated extension RecordingHistoryEntry {
    /// Whether launch transcribes this without being asked: it was waiting,
    /// or failed in a way that can pass. A recording with nothing to hear
    /// would only fail again, after loading the whole speech model for it.
    var resumesAtLaunch: Bool {
        needsTranscript && !isSavedForLater && status != .noSpeech
    }
}
