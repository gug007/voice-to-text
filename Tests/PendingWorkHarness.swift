import Foundation

struct PendingWorkHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw PendingWorkHarnessFailure(description: message)
    }
}

private func entry(_ status: RecordingHistoryEntry.Status?) -> RecordingHistoryEntry {
    RecordingHistoryEntry(
        id: UUID(),
        createdAt: Date(timeIntervalSince1970: 1_790_000_000),
        transcript: status == nil ? "Hello" : RecordingHistoryEntry.placeholderTranscript,
        audioFileName: "a.wav",
        durationSeconds: 60,
        sampleRate: 16_000,
        modelId: nil,
        modelName: nil,
        source: .meeting,
        status: status
    )
}

private func failed(_ message: String) -> RecordingHistoryEntry.Status {
    .init(kind: .failed, message: message)
}

@main
struct PendingWorkHarness {
    static func main() throws {
        try skipsOnlyWhatWouldFailAgain()
        try matchesRowsAlreadyStored()
        print("Pending work harness passed")
    }

    private static func skipsOnlyWhatWouldFailAgain() throws {
        try expect(entry(failed("Waiting to be transcribed.")).resumesAtLaunch, "waiting")
        try expect(entry(failed("The model ran out of memory.")).resumesAtLaunch, "a failure that can pass")
        try expect(!entry(.noSpeech).resumesAtLaunch, "nothing to hear")
        try expect(!entry(.savedForLater).resumesAtLaunch, "saved for later")
        try expect(!entry(nil).resumesAtLaunch, "transcribed")

        let retried = entry(.noSpeech).updatingStatus(failed("Waiting to be transcribed."))
        try expect(retried?.resumesAtLaunch == true, "a silent recording put back to waiting by Transcribe resumes")
    }

    /// The text versions before the constant wrote, read back from an index.
    private static func matchesRowsAlreadyStored() throws {
        let stored = entry(failed("No speech was found in this recording."))
        let decoded = try JSONDecoder().decode(RecordingHistoryEntry.self, from: JSONEncoder().encode(stored))
        try expect(!decoded.resumesAtLaunch, "a silent recording from an earlier version")
    }
}
