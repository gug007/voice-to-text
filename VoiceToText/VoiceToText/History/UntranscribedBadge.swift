import Foundation

/// The count History's sidebar row carries: recordings still waiting for a
/// transcript, the ones its "Not Transcribed Yet" filter lists.
nonisolated enum UntranscribedBadge {
    /// How many of `entries` the filter shows, without `inFlight`: a dictation
    /// is written as untranscribed the moment it stops and filled in seconds
    /// later, and counting it would blink the badge at every take.
    static func count(in entries: [RecordingHistoryEntry], inFlight: Set<UUID>) -> Int {
        entries.count { HistoryFilter.Status.notTranscribed.includes($0) && !inFlight.contains($0.id) }
    }

    /// "3", or "99+" past 99.
    static func label(_ count: Int) -> String {
        count > 99 ? "99+" : "\(count)"
    }

    /// "3 not transcribed yet".
    static func spoken(_ count: Int) -> String {
        "\(count) not transcribed yet"
    }
}
