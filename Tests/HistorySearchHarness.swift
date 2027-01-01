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
        try aMatchOutsideTheTranscriptIsShownWhereItIs()
        try aMatchInTheTranscriptNeedsNoPassage()
        try aPassageIsOneReadableLine()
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

    private static let written = Date(timeIntervalSince1970: 1_790_000_000)

    private static func summary(_ text: String) -> TranscriptSummary {
        TranscriptSummary(text: text, generatedAt: written, modelId: nil, sourceDigest: "")
    }

    private static func items(_ items: ActionItem...) -> TranscriptActionItems {
        TranscriptActionItems(items: items, generatedAt: written, modelId: nil, sourceDigest: "")
    }

    private static func result(_ title: String, _ text: String) -> CustomInsight {
        CustomInsight(title: title, instruction: "", text: text, generatedAt: written, modelId: nil, sourceDigest: "")
    }

    private static func line(_ entry: RecordingHistoryEntry, _ query: String) -> String? {
        HistorySearch.passage(of: entry, query: query).map { "\($0.label): \($0.text)" }
    }

    private static func aMatchOutsideTheTranscriptIsShownWhereItIs() throws {
        let call = entry(transcript: "Are we still on the fourteenth?")
        let summed = call.updatingSummary(summary("The launch stays on the 14th. The date holds if the billing page is finished by Friday. Kara tells the press."))
        try expect(line(summed, "billing") == "Summary: …The date holds if the billing page is finished by Friday.", "the summary's own sentence")
        try expect(HistorySearch.passage(of: summed, query: "billing")?.place == .insight(.summary), "and the tab it is on")
        try expect(line(summed, "launch") == "Summary: The launch stays on the 14th.", "the first sentence leaves nothing out")

        let listed = call.updatingActionItems(items(
            ActionItem(text: "Send the printer the files", owner: "Tomas"),
            ActionItem(text: "Send the supplier our new billing address")
        ))
        try expect(line(listed, "billing") == "Action Items: Send the supplier our new billing address", "one item, whole")
        try expect(line(listed, "tomas") == "Action Items: Send the printer the files — Tomas", "with its owner when that matched")

        let titled = call.updatingCustomInsights([result("Meeting Minutes", "Decisions:\n- Budget agreed\n- Billing moves to May")])
        try expect(line(titled, "billing") == "Meeting Minutes: …Billing moves to May", "a result goes by its title")
        try expect(line(titled, "minutes") == "Meeting Minutes: Budget agreed", "and may match in it")
        guard case .insight(.custom(titled.customInsightList[0].id)) = HistorySearch.passage(of: titled, query: "minutes")?.place else {
            throw HistorySearchHarnessFailure(description: "a result opens on its own tab")
        }

        let versions = call.updatingTranscripts(
            transcript: "Are we still on?", modelId: "m", modelName: "M",
            alternates: [TranscriptVariant(id: UUID(), text: "Speaker 1: Hello.\nSpeaker 2: The billing page is late.", modelId: "n", modelName: "N")]
        ).updatingSpeakerNames(["Speaker 2": "Kara"])
        try expect(line(versions, "billing") == "Earlier Version: …Kara: The billing page is late.", "an older version, with its names")
        try expect(HistorySearch.passage(of: versions, query: "billing")?.place == .earlierVersion, "opens on the transcript")

        let both = summed.updatingActionItems(listed.actionItems)
        try expect(HistorySearch.passage(of: both, query: "billing")?.place == .insight(.summary), "the summary comes first")
    }

    private static func aMatchInTheTranscriptNeedsNoPassage() throws {
        let summed = summary("Billing is late.")
        try expect(line(entry(transcript: "The billing page.").updatingSummary(summed), "billing") == nil, "the row already shows it")
        try expect(line(entry(transcript: "Kara is here.").updatingSummary(summed), "kara billing") == nil, "or one of the words")
        try expect(line(entry(transcript: "Hello.").updatingSummary(summed), "  ") == nil, "no search, no passage")
        try expect(line(entry(transcript: "Hello."), "gpt") == nil, "the model has none")
        try expect(line(entry(transcript: placeholder, status: .savedForLater).updatingSummary(summed), "billing") == nil,
                   "a row without a transcript says why instead")
        let named = entry(transcript: "Speaker 1: Hello.").updatingSpeakerNames(["Speaker 1": "Billy"]).updatingSummary(summary("Speaker 1 is Billy."))
        try expect(line(named, "billy") == nil, "a name counts as in the transcript, where the row shows it")
        try expect(line(named, "speaker") == "Summary: Speaker 1 is Billy.", "and the label it covers doesn't")
    }

    private static func aPassageIsOneReadableLine() throws {
        let hello = entry(transcript: "Hello.")
        func passage(_ text: String, _ query: String) -> String? {
            HistorySearch.passage(of: hello.updatingSummary(summary(text)), query: query)?.text
        }
        try expect(passage("The date holds if the billing\npage is finished.", "page") == "The date holds if the billing page is finished.",
                   "a wrapped sentence is read whole")
        try expect(passage("Open questions:\n- Who pays the supplier\n- When", "questions") == "Open questions: Who pays the supplier",
                   "a heading brings its first point")
        try expect(passage("Before launch:\n- The date holds if the billing page is finished.", "billing") == "…The date holds if the billing page is finished.",
                   "a point leaves its heading out")
        let long = "The supplier, who had promised the new samples for the week before last, now says the billing address was wrong."
        let cut = passage(long, "billing") ?? ""
        try expect(cut.hasPrefix("…") && cut.hasSuffix("billing address was wrong.") && cut.count < 60, "a late match is brought forward: \(cut)")
        try expect(passage("Met in München. Then left.", "munchen") == "Met in München.", "accents don't matter")
    }
}
