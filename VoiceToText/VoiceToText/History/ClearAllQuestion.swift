import Foundation

/// What Clear All asks before it deletes: how many recordings, of which kind,
/// how much they hold, and whether any of them can't be seen right now.
///
/// Foundation-only, so `Tests/ClearAllQuestionHarness.swift` can hold every
/// sentence. A recording still being transcribed stays, so it is in none of the
/// counts.
nonisolated struct ClearAllQuestion: Equatable, Sendable {
    var dictations = 0
    var conversations = 0
    /// Of those, the ones with a star.
    var favorites = 0
    /// How many stay because they are still being transcribed.
    var transcribing = 0
    /// What the library takes up; empty until it is known.
    var size = ""
    /// Whether a filter or a search is hiding recordings.
    var isNarrowed = false

    private var count: Int { dictations + conversations }

    /// "Delete all 214 recordings?"
    var title: String {
        switch count {
        case 0: return "Delete all recordings?"
        case 1: return "Delete 1 recording?"
        default: return "Delete all \(count) recordings?"
        }
    }

    /// "202 dictations and 12 conversations, 1.10 GB. Recordings hidden by your
    /// filters are deleted too. …"
    var message: String {
        let kinds = [
            Self.counted(dictations, "dictation"),
            Self.counted(conversations, "conversation"),
        ].compactMap { $0 }.joined(separator: " and ")
        var sentences: [String] = []
        if !kinds.isEmpty { sentences.append(size.isEmpty ? "\(kinds)." : "\(kinds), \(size).") }
        if isNarrowed { sentences.append("Recordings hidden by your filters are deleted too.") }
        sentences.append(count == 1
            ? "This permanently removes the recording and its transcript from this Mac."
            : "This permanently removes the recordings and their transcripts from this Mac.")
        if transcribing > 0 {
            sentences.append(transcribing == 1
                ? "One still being transcribed stays."
                : "\(transcribing) still being transcribed stay.")
        }
        return sentences.joined(separator: " ")
    }

    /// "Delete All Except 8 Favorites". Nil when there are none to keep, or
    /// nothing else to delete.
    var keepingFavoritesTitle: String? {
        guard favorites > 0, favorites < count else { return nil }
        return "Delete All Except \(favorites) Favorite\(favorites == 1 ? "" : "s")"
    }

    private static func counted(_ count: Int, _ noun: String) -> String? {
        count > 0 ? "\(count) \(noun)\(count == 1 ? "" : "s")" : nil
    }
}
