import Foundation

struct UntranscribedBadgeHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw UntranscribedBadgeHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private func entry(
    _ transcript: String = "Some words",
    source: RecordingHistoryEntry.Source = .dictation,
    status: RecordingHistoryEntry.Status? = nil
) -> RecordingHistoryEntry {
    RecordingHistoryEntry(
        id: UUID(),
        createdAt: Date(timeIntervalSinceReferenceDate: 0),
        transcript: transcript,
        audioFileName: "a.wav",
        durationSeconds: 30,
        sampleRate: 16_000,
        modelId: nil,
        modelName: nil,
        source: source,
        status: status
    )
}

/// The count on History's sidebar row, against the filter it has to agree with.
@main
struct UntranscribedBadgeHarness {
    static func main() throws {
        let failed = RecordingHistoryEntry.Status(kind: .failed, message: "Offline.")
        let placeholder = RecordingHistoryEntry.placeholderTranscript
        let savedForLater = entry(placeholder, source: .meeting, status: .savedForLater)
        let failedTake = entry(placeholder, status: failed)
        let olderBuild = entry(placeholder, source: .meeting)
        let entries = [entry(), savedForLater, failedTake, entry(source: .meeting), olderBuild]

        try expect(UntranscribedBadge.count(in: [], inFlight: []), 0, "an empty History has nothing waiting")
        try expect(UntranscribedBadge.count(in: entries, inFlight: []), 3, "saved for later, failed and an older build's row")

        var filter = HistoryFilter()
        filter.status = .notTranscribed
        let listed = entries.filter { filter.status.includes($0) }
        try expect(UntranscribedBadge.count(in: entries, inFlight: []), listed.count, "the count is what the filter lists")

        try expect(
            UntranscribedBadge.count(in: entries, inFlight: [failedTake.id]), 2,
            "a take being transcribed isn't waiting"
        )
        try expect(
            UntranscribedBadge.count(in: entries, inFlight: [entries[0].id, UUID()]), 3,
            "an in-flight id that isn't waiting takes nothing off"
        )

        try expect(UntranscribedBadge.label(3), "3", "a small count")
        try expect(UntranscribedBadge.label(99), "99", "the last exact one")
        try expect(UntranscribedBadge.label(100), "99+", "past it")
        try expect(UntranscribedBadge.spoken(142), "142 not transcribed yet", "VoiceOver hears the real number")
        print("Untranscribed badge harness passed")
    }
}
