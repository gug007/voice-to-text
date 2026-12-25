import Foundation
import SwiftUI

// `HistorySearch.highlighted` paints hits with the app's palette; the harness
// only needs the two tokens it names.
enum Palette {
    static let accent = Color.accentColor
    static let ink = Color.primary
}

struct HistorySearchHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw HistorySearchHarnessFailure(description: message)
    }
}

private func entry(
    transcript: String,
    status: RecordingHistoryEntry.Status? = nil,
    sourceFileName: String? = nil,
    createdAt: Date = Date(timeIntervalSince1970: 1_790_000_000)
) -> RecordingHistoryEntry {
    let id = UUID()
    return RecordingHistoryEntry(
        id: id,
        createdAt: createdAt,
        transcript: transcript,
        audioFileName: "\(id.uuidString).wav",
        durationSeconds: 12,
        sampleRate: 16_000,
        modelId: "gpt-4o-transcribe",
        modelName: "GPT-4o Transcribe",
        source: .dictation,
        status: status,
        sourceFileName: sourceFileName
    )
}

private let placeholder = "⚠︎ Audio saved without a transcript."

/// History search over the rows a failed take leaves behind: they hold a
/// placeholder, not words, so what they can be found by is what their row
/// says went wrong.
@main
struct HistorySearchHarness {
    static func main() throws {
        try failedRowsAreFoundByTheirReason()
        try anEmptyBalanceAnswersToItsUsualNames()
        try transcribedRowsDontMatchFailureWords()
        try matchesComeInReadingOrder()
        try legacyPlaceholderRowsReadAsNotTranscribed()
        try savedForLaterRowsAreFoundByWhatTheySay()
        try takesAreFoundByTheAppTheyWentInto()
        try importedFilesAreFoundByName()
        try caseAndAccentsDontMatter()
        try takesAreFoundByTheirDate()
        print("History search harness passed")
    }

    private static func caseAndAccentsDontMatter() throws {
        for (text, query) in [
            ("Wir fahren nach München.", "munchen"), ("Munchen liegt im Süden.", "MÜNCHEN"),
            ("Отчёт готов.", "отчет"), ("ПЯТНИЦА", "пятница"), ("Cafe\u{301} at noon", "café"),
        ] {
            try expect(!HistorySearch.filter([entry(transcript: text)], query: query).isEmpty, "\(query) finds \(text)")
        }
        try expect(HistorySearch.filter([entry(transcript: "Отчёт готов.")], query: "отпуск").isEmpty, "another word doesn't")
    }

    private static func takesAreFoundByTheirDate() throws {
        let take = entry(transcript: "On my way.")
        let other = entry(transcript: "Later.", createdAt: take.createdAt.addingTimeInterval(-90 * 86_400))
        let month = RecordingDateFormat.monthLabel(take.createdAt).split(separator: " ")[0]
        try expect(HistorySearch.filter([take, other], query: String(month)).map(\.id) == [take.id], "found by its month")
    }

    private static func takesAreFoundByTheAppTheyWentInto() throws {
        let take = entry(transcript: "On my way.")
            .updatingPastedInto(.init(bundleID: "com.tinyspeck.slackmacgap", name: "Slack"))
        try expect(!HistorySearch.filter([take], query: "slack way").isEmpty, "the app's name matches beside the words")
        try expect(HistorySearch.filter([take], query: "tinyspeck").isEmpty, "its bundle ID, which no row shows, doesn't")
    }

    /// Above all a file that failed or is waiting, which has no words yet.
    private static func importedFilesAreFoundByName() throws {
        for (transcript, status) in [("Tell me about it.", nil), (placeholder, RecordingHistoryEntry.Status.savedForLater)] {
            let row = entry(transcript: transcript, status: status, sourceFileName: "Interview-Anna.m4a")
            for query in ["anna", "interview-anna.m4a", "m4a interview"] {
                try expect(!HistorySearch.filter([row], query: query).isEmpty, "\"\(query)\" finds the file")
            }
            try expect(HistorySearch.filter([row], query: "ben").isEmpty, "another file's name doesn't")
        }
    }

    private static func failedRowsAreFoundByTheirReason() throws {
        let key = entry(
            transcript: placeholder,
            status: .init(kind: .failed, message: "OpenAI didn't accept your API key.")
        )
        for query in ["not transcribed", "Not Transcribed", "failed", "API key", "openai accept"] {
            try expect(!HistorySearch.filter([key], query: query).isEmpty, "\"\(query)\" finds a row the key failed")
        }
        try expect(HistorySearch.filter([key], query: "quota").isEmpty, "a refused key isn't an empty balance")
    }

    private static func anEmptyBalanceAnswersToItsUsualNames() throws {
        let broke = entry(
            transcript: placeholder,
            status: .init(
                kind: .failed,
                message: "OpenAI says your account is out of credit. Top up, or transcribe with a model on this Mac."
            )
        )
        for query in ["quota", "billing", "credit", "balance", "top up", "not transcribed"] {
            try expect(!HistorySearch.filter([broke], query: query).isEmpty, "\"\(query)\" finds the empty-balance row")
        }
        let raw = entry(
            transcript: placeholder,
            status: .init(
                kind: .failed,
                message: "Transcription failed: OpenAI refused the session (quota exceeded: You exceeded your current quota.)."
            )
        )
        try expect(!HistorySearch.filter([raw], query: "quota failed").isEmpty, "the provider's own words match too")
    }

    /// Conversations archived before `status` existed, and recovered orphans,
    /// carry only a placeholder. They are just as untranscribed, so they get
    /// the row's generic reason and answer to the same words.
    private static func legacyPlaceholderRowsReadAsNotTranscribed() throws {
        let legacy = [
            entry(transcript: placeholder),
            entry(transcript: RecordingHistoryEntry.legacyRecoveredTranscript),
        ]
        for row in legacy {
            try expect(HistorySearch.untranscribedStatus(of: row)?.message == HistorySearch.savedWithoutTranscriptReason,
                       "a placeholder row with no status gets the generic reason")
            for query in ["not transcribed", "saved without a transcript"] {
                try expect(!HistorySearch.filter([row], query: query).isEmpty, "\"\(query)\" finds a legacy placeholder row")
            }
        }
        let failed = entry(
            transcript: placeholder,
            status: .init(kind: .failed, message: "OpenAI didn't accept your API key.")
        )
        try expect(HistorySearch.untranscribedStatus(of: failed)?.message == "OpenAI didn't accept your API key.",
                   "a row with its own status keeps its reason")
        try expect(HistorySearch.untranscribedStatus(of: entry(transcript: "Send the invoice.")) == nil,
                   "a transcribed row has no status to show")
    }

    /// A recording stopped with Stop & Save: found by the words a failed one
    /// answers to, and by its own, but not by "failed" — nothing did.
    private static func savedForLaterRowsAreFoundByWhatTheySay() throws {
        let saved = entry(transcript: placeholder, status: .savedForLater)
        try expect(HistorySearch.label(for: .savedForLater) == HistorySearch.notTranscribedYetLabel,
                   "a saved-for-later row is labelled as not transcribed yet")
        try expect(HistorySearch.label(for: .init(kind: .failed, message: "You're offline.")) == HistorySearch.notTranscribedLabel,
                   "a failed row keeps the plain label")
        try expect(HistorySearch.untranscribedStatus(of: saved) == .savedForLater, "its status is its own")
        for query in ["not transcribed", "not transcribed yet", "saved", "later"] {
            try expect(!HistorySearch.filter([saved], query: query).isEmpty, "\"\(query)\" finds a saved-for-later row")
        }
        try expect(HistorySearch.filter([saved], query: "failed").isEmpty, "nothing failed, so \"failed\" doesn't find it")
    }

    private static func transcribedRowsDontMatchFailureWords() throws {
        let fine = entry(transcript: "Send the invoice to Kara by Friday.")
        try expect(HistorySearch.filter([fine], query: "not transcribed").isEmpty, "a transcribed row isn't a failed one")
        try expect(HistorySearch.filter([fine], query: "failed").isEmpty, "nor does it say failed")
        try expect(!HistorySearch.filter([fine], query: "kara invoice").isEmpty, "and is still found by its words")
        try expect(HistorySearch.statusFields(of: .init(kind: .failed, message: "OpenAI didn't accept your API key.")).count == 3,
                   "no balance words for a reason that names no balance")
    }

    private static func matchesComeInReadingOrder() throws {
        func matches(_ query: String, in text: String) -> [String] {
            HistorySearch.matchRanges(in: text, query: query).map { String(text[$0]) }
        }
        try expect(matches("budget kara", in: "Kara set the budget; KARA cut the Budget.") == ["Kara", "budget", "KARA", "Budget"],
                   "every term, in the order it is read, whatever its case")
        try expect(matches("munchen", in: "In München 👍🏽 today.") == ["München"], "accents don't matter")
        try expect(matches("onboard boarding", in: "The onboarding.") == ["onboarding"], "terms that overlap are one match")
        try expect(matches("on onboarding", in: "onboarding on") == ["onboarding", "on"], "one inside another too")
        try expect(matches("aa", in: "aaaa") == ["aa", "aa"], "but neighbours are two")
        try expect(matches("  ", in: "Kara") == [] && matches("zzz", in: "Kara") == [], "nothing to find finds nothing")
        for (query, text) in [("kara", "Kara"), ("zzz kara", "Kara"), ("zzz", "Kara"), ("", "Kara")] {
            try expect(HistorySearch.hasMatch(in: text, query: query) == !matches(query, in: text).isEmpty,
                       "hasMatch agrees about \(query)")
        }
    }
}
