import Foundation

struct RecordingHistoryHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw RecordingHistoryHarnessFailure(description: message)
    }
}

private func makeEntry(
    id: UUID = UUID(),
    offset: TimeInterval,
    transcript: String = "hello",
    source: RecordingHistoryEntry.Source? = nil,
    isFavorite: Bool? = nil,
    speakerNames: [String: String]? = nil,
    summary: TranscriptSummary? = nil,
    actionItems: TranscriptActionItems? = nil,
    customInsights: [CustomInsight]? = nil,
    status: RecordingHistoryEntry.Status? = nil,
    originalAudio: RecordingHistoryEntry.OriginalAudio? = nil,
    markers: [Double]? = nil,
    videoFileName: String? = nil,
    pastedInto: RecordingHistoryEntry.PasteDestination? = nil,
    sourceFileName: String? = nil,
    audioRemoved: Bool? = nil,
    isEdited: Bool? = nil
) -> RecordingHistoryEntry {
    RecordingHistoryEntry(
        id: id,
        createdAt: Date(timeIntervalSinceReferenceDate: offset),
        transcript: transcript,
        audioFileName: "\(id.uuidString).wav",
        durationSeconds: 1.0,
        sampleRate: 16_000,
        modelId: "parakeet",
        modelName: "Parakeet",
        source: source,
        isFavorite: isFavorite,
        speakerNames: speakerNames,
        summary: summary,
        actionItems: actionItems,
        customInsights: customInsights,
        status: status,
        originalAudio: originalAudio,
        markers: markers,
        videoFileName: videoFileName,
        pastedInto: pastedInto,
        sourceFileName: sourceFileName,
        audioRemoved: audioRemoved,
        isEdited: isEdited
    )
}

/// Mirror `RecordingHistoryStore.maxEntriesWithAudio` and `maxTextOnlyEntries`;
/// the store itself is main-actor, filesystem-bound code this harness doesn't
/// compile.
private let cap = 200
private let textCap = 1_000

private let sampleSummary = TranscriptSummary(
    text: "They agreed to ship on Friday.",
    generatedAt: Date(timeIntervalSinceReferenceDate: 0),
    modelId: "gpt-5.5",
    sourceDigest: "0123456789abcdef"
)

private let sampleActionItems = TranscriptActionItems(
    items: [ActionItem(text: "Ship it")],
    generatedAt: Date(timeIntervalSinceReferenceDate: 0),
    modelId: "gpt-5.5",
    sourceDigest: "0123456789abcdef"
)

private let sampleCustomInsight = CustomInsight(
    title: "Decisions",
    instruction: "list only the decisions",
    text: "- Ship on Friday.",
    generatedAt: Date(timeIntervalSinceReferenceDate: 0),
    modelId: "gpt-5.5",
    sourceDigest: "0123456789abcdef"
)

private let failedStatus = RecordingHistoryEntry.Status(
    kind: .failed,
    message: "OpenAI says your account is out of credit."
)

/// What `RecordingHistoryStore.insert` does to the visible list: prepend the
/// new entry, then prune, sparing the entries a job is working on. With no room
/// for text-only rows, so what the first cap lets go of comes back as removed;
/// the cases for the second say so.
private func inserting(
    _ entry: RecordingHistoryEntry,
    into library: [RecordingHistoryEntry],
    pinned: Set<UUID> = []
) -> RecordingHistoryPruner.Outcome {
    RecordingHistoryPruner.prune([entry] + library, maxWithAudio: cap, maxTextOnly: 0, pinned: pinned)
}

/// Inserts `count` plain dictations, one at a time, each newer than the last,
/// starting after `offset`. Returns the library and everything pruned on the way.
private func insertingDictations(
    _ count: Int,
    after offset: TimeInterval,
    into library: [RecordingHistoryEntry],
    pinned: Set<UUID> = []
) -> (library: [RecordingHistoryEntry], removed: [RecordingHistoryEntry]) {
    var library = library
    var removed: [RecordingHistoryEntry] = []
    for i in 1...count {
        let outcome = inserting(makeEntry(offset: offset + TimeInterval(i)), into: library, pinned: pinned)
        library = outcome.kept
        removed += outcome.removed
    }
    return (library, removed)
}

private func isNewestFirst(_ entries: [RecordingHistoryEntry]) -> Bool {
    zip(entries, entries.dropFirst()).allSatisfy { $0.createdAt >= $1.createdAt }
}

private func unprotectedCount(_ entries: [RecordingHistoryEntry]) -> Int {
    entries.filter { !RecordingHistoryPruner.isProtected($0) }.count
}

@main
struct RecordingHistoryHarness {
    static func main() throws {
        try pruneKeepsNewestAndRemovesOverflow()
        try pruneSortsRegardlessOfInputOrder()
        try pruneWithNonPositiveMaxRemovesEveryUnprotected()
        try pruneUnderCapKeepsAll()
        try protectionCoversFavoritesConversationsInsightsAndSpeakers()
        try favoriteSurvives250Inserts()
        try conversationSurvives250Dictations()
        try insightAndSpeakerEntriesSurvive250Inserts()
        try failedTakeSurvives250DictationsUntilTranscribed()
        try protectedEntriesBeyondCapAreAllKept()
        try lostProtectionIsStampedOnlyWhenLost()
        try unprotectedAtRoundTripsAndSurvivesEdits()
        try unstarredOldFavoriteSurvivesTheNextInsert()
        try entryWithARunningJobSurvivesInserts()
        try undoAfterClearAllKeepsTheNewRecording()
        try undoBringsBackEvenTheOldestEntry()
        try clearAllSparesATakeStillTranscribing()
        try aTakeReclaimsItsRowFromTheUndoWindow()
        try codableRoundTrips()
        try favoriteFieldRoundTrips()
        try alternatesRoundTripAndDefaultEmpty()
        try regenerationKeepsPreviousTranscript()
        try removingActivePromotesNewestAlternate()
        try removingAlternateDropsItOnly()
        try removingOnlyTranscriptIsNoOp()
        try decodesIndexMissingOptionalModelFields()
        try keptFilesSurviveEveryEdit()
        try theAppPastedIntoSurvivesEveryEditAndRoundTrips()
        try markersSurviveEveryEditAndRoundTrip()
        try fileNameRemovedAudioAndEditedSurviveEveryEdit()
        try anEditedTakeKeepsBothTexts()
        try onlyARealEditIsKept()
        try editingAgainReplacesTheEdit()
        try editsStayMarkedAsVersionsComeAndGo()
        try versionsAreNamedForWhoWroteThem()
        try anOlderVersionCanBeCurrentAgain()
        try insightsSayWhichVersionTheyCameFrom()
        try removingTheOriginalKeepsEverythingElse()
        try removingTheVideoKeepsEverythingElse()
        try prunedEntryTakesItsOriginalWithIt()
        try pastTheAudioCapOnlyTheAudioGoes()
        try textOnlyRowsHaveACapOfTheirOwn()
        try starringATextOnlyRowKeepsIt()
        try whatIsProtectedOrInUseKeepsItsAudio()
        try aRowWithoutItsAudioKeepsItsWords()
        try launchKeepsTextOnlyRowsAndPrunesLikeAnInsert()
        try undoPutsBackOnlyWhatWasRemoved()
        try undoNeverReplacesSomethingNewer()
        try undoPutsAResultBackInItsPlace()
        try undoPutsAVersionBackInItsPlace()
        try undoSurvivesAVersionMadeCurrentMeanwhile()
        try joinsMeetingPiecesDroppingEmpties()
        try joinTrimsEachPiece()
        print("Recording history harness passed")
    }

    /// Marks are written once, when the take is filed; any edit that drops
    /// them loses the user's place in the recording for good.
    private static func markersSurviveEveryEditAndRoundTrip() throws {
        let marks = [3.5, 700, 1_145.25]
        let entry = makeEntry(offset: 1, source: .meeting, markers: marks)
        let failed = makeEntry(
            id: entry.id,
            offset: 2,
            transcript: RecordingHistoryEntry.placeholderTranscript,
            source: .meeting,
            status: .savedForLater,
            markers: marks
        )
        let edits: [(String, RecordingHistoryEntry?)] = [
            ("updatingTranscripts", entry.updatingTranscripts(transcript: "t2", modelId: nil, modelName: nil, alternates: nil)),
            ("updatingSpeakerNames", entry.updatingSpeakerNames(["Speaker 1": "Kara"])),
            ("updatingFavorite", entry.updatingFavorite(true)),
            ("updatingSummary", entry.updatingSummary(sampleSummary)),
            ("updatingActionItems", entry.updatingActionItems(sampleActionItems)),
            ("updatingCustomInsights", entry.updatingCustomInsights([sampleCustomInsight])),
            ("updatingUnprotectedAt", entry.updatingUnprotectedAt(Date())),
            ("removingOriginalAudio", entry.removingOriginalAudio()),
            ("resolvingPlaceholder", failed.resolvingPlaceholder(transcript: "real", modelId: nil, modelName: nil)),
            ("updatingStatus", failed.updatingStatus(.init(kind: .failed, message: "other"))),
        ]
        for (name, edited) in edits {
            try expect(edited?.markers == marks, "\(name) keeps the marks")
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let round = try decoder.decode([RecordingHistoryEntry].self, from: encoder.encode([entry])).first
        try expect(round?.markers == marks, "marks round-trip through Codable")

        let plain = String(decoding: try encoder.encode(makeEntry(offset: 3)), as: UTF8.self)
        try expect(!plain.contains("markers"), "an entry without marks writes no markers key")
        let legacy = #"{"id":"0D9C8B7A-6F5E-4D3C-8B2A-190817161514","createdAt":"2026-01-01T00:00:00Z","transcript":"t","audioFileName":"a.wav","durationSeconds":1,"sampleRate":16000}"#
        try expect(try decoder.decode(RecordingHistoryEntry.self, from: Data(legacy.utf8)).markers == nil, "an older row decodes with no marks")
    }

    private static let original = RecordingHistoryEntry.OriginalAudio(fileName: "x-original.wav", durationSeconds: 3_730)

    /// A dropped field here strands a 100 MB+ file the launch sweep then
    /// deletes: the kept original's, or the screen video's.
    private static func keptFilesSurviveEveryEdit() throws {
        let entry = makeEntry(offset: 1, source: .meeting, originalAudio: original, videoFileName: "x.mp4")
        let failed = makeEntry(
            id: entry.id,
            offset: 2,
            transcript: RecordingHistoryEntry.placeholderTranscript,
            source: .meeting,
            status: .init(kind: .failed, message: "no key"),
            originalAudio: original,
            videoFileName: "x.mp4"
        )
        let regenerated = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "again", modelId: "m", modelName: "M", newAlternateID: UUID()
        )
        let edits: [(String, RecordingHistoryEntry?)] = [
            ("updatingTranscripts", entry.updatingTranscripts(transcript: "t2", modelId: nil, modelName: nil, alternates: nil)),
            ("updatingSpeakerNames", entry.updatingSpeakerNames(["Speaker 1": "Kara"])),
            ("updatingFavorite", entry.updatingFavorite(true)),
            ("updatingSummary", entry.updatingSummary(sampleSummary)),
            ("updatingActionItems", entry.updatingActionItems(sampleActionItems)),
            ("updatingCustomInsights", entry.updatingCustomInsights([sampleCustomInsight])),
            ("updatingUnprotectedAt", entry.updatingUnprotectedAt(Date())),
            ("resolvingPlaceholder", failed.resolvingPlaceholder(transcript: "real", modelId: nil, modelName: nil)),
            ("updatingStatus", failed.updatingStatus(.init(kind: .failed, message: "other"))),
            ("addingRegeneration", regenerated),
            ("removing active variant", TranscriptEditor.removing(variantID: regenerated.id, from: regenerated)),
            ("stampingLostProtection", RecordingHistoryPruner.stampingLostProtection(
                from: entry.updatingFavorite(true), to: entry.updatingFavorite(false), at: Date()
            )),
        ]
        for (name, edited) in edits {
            try expect(edited != nil, "\(name) applies")
            try expect(edited?.originalAudio == original, "\(name) keeps the original")
            try expect(edited?.videoFileName == "x.mp4", "\(name) keeps the screen video")
            try expect(edited?.audioFileName == entry.audioFileName, "\(name) keeps the audio")
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let round = try decoder.decode([RecordingHistoryEntry].self, from: encoder.encode([entry])).first
        try expect(round == entry, "an entry with an original and a video round-trips through Codable")
    }

    /// It is written once, as the take is pasted, so an edit that drops it
    /// loses it for good.
    private static func theAppPastedIntoSurvivesEveryEditAndRoundTrips() throws {
        let slack = RecordingHistoryEntry.PasteDestination(bundleID: "com.tinyspeck.slackmacgap", name: "Slack")
        let entry = makeEntry(offset: 1, pastedInto: slack)
        let failed = makeEntry(
            offset: 2,
            transcript: RecordingHistoryEntry.placeholderTranscript,
            status: .init(kind: .failed, message: "no key"),
            originalAudio: original,
            pastedInto: slack
        )
        let regenerated = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "again", modelId: "m", modelName: "M", newAlternateID: UUID()
        )
        let edits: [(String, RecordingHistoryEntry?)] = [
            ("updatingTranscripts", entry.updatingTranscripts(transcript: "t2", modelId: nil, modelName: nil, alternates: nil)),
            ("updatingSpeakerNames", entry.updatingSpeakerNames(["Speaker 1": "Kara"])),
            ("updatingFavorite", entry.updatingFavorite(true)),
            ("updatingSummary", entry.updatingSummary(sampleSummary)),
            ("updatingActionItems", entry.updatingActionItems(sampleActionItems)),
            ("updatingCustomInsights", entry.updatingCustomInsights([sampleCustomInsight])),
            ("updatingUnprotectedAt", entry.updatingUnprotectedAt(Date())),
            ("updatingVideo", entry.updatingVideo(fileName: "x.mp4")),
            ("removingOriginalAudio", failed.removingOriginalAudio()),
            ("resolvingPlaceholder", failed.resolvingPlaceholder(transcript: "real", modelId: nil, modelName: nil)),
            ("updatingStatus", failed.updatingStatus(.init(kind: .failed, message: "other"))),
            ("addingRegeneration", regenerated),
            ("removing active variant", TranscriptEditor.removing(variantID: regenerated.id, from: regenerated)),
        ]
        for (name, edited) in edits {
            try expect(edited?.pastedInto == slack, "\(name) keeps the app")
        }
        try expect(makeEntry(id: entry.id, offset: 1).updatingPastedInto(slack) == entry, "noting the app changes nothing else")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let round = try decoder.decode(RecordingHistoryEntry.self, from: encoder.encode(entry))
        try expect(round == entry, "the app round-trips through Codable")
        let plain = String(decoding: try encoder.encode(makeEntry(offset: 3)), as: UTF8.self)
        try expect(!plain.contains("pastedInto"), "a take that wasn't pasted writes no key")
    }

    /// The file's name is written once and removed audio never comes back, so
    /// every edit keeps both. The edited mark belongs to the text: only a new
    /// text clears it.
    private static func fileNameRemovedAudioAndEditedSurviveEveryEdit() throws {
        let entry = makeEntry(
            offset: 1, transcript: "mine", originalAudio: original,
            sourceFileName: "Interview 3.m4a", audioRemoved: true, isEdited: true
        )
        let failed = makeEntry(
            offset: 2,
            transcript: RecordingHistoryEntry.placeholderTranscript,
            status: .init(kind: .failed, message: "no key"),
            sourceFileName: "Interview 3.m4a",
            audioRemoved: true
        )
        let regenerated = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "again", modelId: "m", modelName: "M", newAlternateID: UUID()
        )
        let sameText: [(String, RecordingHistoryEntry?)] = [
            ("updatingSpeakerNames", entry.updatingSpeakerNames(["Speaker 1": "Kara"])),
            ("updatingFavorite", entry.updatingFavorite(true)),
            ("updatingSummary", entry.updatingSummary(sampleSummary)),
            ("updatingActionItems", entry.updatingActionItems(sampleActionItems)),
            ("updatingCustomInsights", entry.updatingCustomInsights([sampleCustomInsight])),
            ("updatingUnprotectedAt", entry.updatingUnprotectedAt(Date())),
            ("updatingVideo", entry.updatingVideo(fileName: "x.mp4")),
            ("updatingPastedInto", entry.updatingPastedInto(.init(bundleID: "com.apple.Notes", name: "Notes"))),
            ("removingOriginalAudio", entry.removingOriginalAudio()),
            ("removingAudio", entry.removingAudio()),
            ("stampingLostProtection", RecordingHistoryPruner.stampingLostProtection(
                from: entry.updatingFavorite(true), to: entry.updatingFavorite(false), at: Date()
            )),
            ("removing active variant", TranscriptEditor.removing(variantID: regenerated.id, from: regenerated)),
        ]
        let newText: [(String, RecordingHistoryEntry?)] = [
            ("updatingTranscripts", entry.updatingTranscripts(transcript: "t2", modelId: nil, modelName: nil, alternates: nil)),
            ("addingRegeneration", regenerated),
            ("resolvingPlaceholder", failed.resolvingPlaceholder(transcript: "real", modelId: nil, modelName: nil)),
            ("updatingStatus", failed.updatingStatus(.init(kind: .failed, message: "other"))),
        ]
        for (name, edited) in sameText + newText {
            try expect(edited?.sourceFileName == "Interview 3.m4a", "\(name) keeps the file's name")
            try expect(edited?.isTextOnly == true, "\(name) keeps the audio marked as removed")
        }
        for (name, edited) in sameText {
            try expect(edited?.transcriptIsEdited == true, "\(name) keeps the edited mark")
        }
        for (name, edited) in newText {
            try expect(edited?.transcriptIsEdited == false, "\(name) writes text nobody edited")
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try expect(try decoder.decode(RecordingHistoryEntry.self, from: encoder.encode(regenerated)) == regenerated,
                   "all three round-trip through Codable, the edited mark on an older version too")
        let plain = String(decoding: try encoder.encode(makeEntry(offset: 3)), as: UTF8.self)
        for key in ["sourceFileName", "audioRemoved", "isEdited"] {
            try expect(!plain.contains(key), "an ordinary take writes no \(key) key")
        }
        let legacy = #"{"id":"0D9C8B7A-6F5E-4D3C-8B2A-190817161514","createdAt":"2026-01-01T00:00:00Z","transcript":"t","audioFileName":"a.wav","durationSeconds":1,"sampleRate":16000,"alternates":[{"id":"0D9C8B7A-6F5E-4D3C-8B2A-190817161515","text":"older"}]}"#
        let old = try decoder.decode(RecordingHistoryEntry.self, from: Data(legacy.utf8))
        try expect(old.sourceFileName == nil && !old.isTextOnly && !old.transcriptIsEdited, "an older row decodes without them")
        try expect(old.alternates?.count == 1 && old.alternates?.first?.isEdited == nil, "and so do its other versions")
    }

    // MARK: - Edited text

    private static func anEditedTakeKeepsBothTexts() throws {
        let entry = makeEntry(offset: 1, transcript: "so um thursday", isFavorite: true)
        let originalID = UUID()
        guard let kept = TranscriptEditor.keepingEdit("  Can we do Thursday?\n", of: entry, newAlternateID: originalID) else {
            throw RecordingHistoryHarnessFailure(description: "an edited take is kept")
        }
        try expect(kept.transcript == "Can we do Thursday?", "the user's text is current, trimmed as History stores text")
        try expect(kept.transcriptIsEdited, "and marked as edited")
        try expect(kept.alternates == [TranscriptVariant(id: originalID, text: "so um thursday", modelId: "parakeet", modelName: "Parakeet")],
                   "the model's text stays under it, credited to the model")
        try expect(kept.modelId == "parakeet", "the row still knows what heard the audio")
        try expect(kept.isFavorited && kept.audioFileName == entry.audioFileName, "nothing else changes")
        let restored = TranscriptEditor.removing(variantID: entry.id, from: kept)
        try expect(restored == entry, "removing the edit gives the take back as it was")
    }

    private static func onlyARealEditIsKept() throws {
        let entry = makeEntry(offset: 1, transcript: "hello there")
        func keeps(_ text: String, _ entry: RecordingHistoryEntry) -> Bool {
            TranscriptEditor.keepingEdit(text, of: entry, newAlternateID: UUID()) != nil
        }
        try expect(!keeps("hello there", entry), "text pasted as it was heard is no edit")
        try expect(!keeps("\n hello there ", entry), "nor are spaces around it")
        try expect(!keeps(" \n", entry), "an emptied card keeps nothing")
        try expect(keeps("Hello there", entry), "one letter is an edit")

        let again = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "hello their", modelId: "m", modelName: "M", newAlternateID: UUID()
        )
        try expect(!keeps("hello there", again), "after Transcribe Again meanwhile, the card's untouched text is still a model's")
        let waiting = makeEntry(offset: 1, transcript: RecordingHistoryEntry.placeholderTranscript, status: .savedForLater)
        try expect(!keeps("typed", waiting), "a take still waiting for its transcript keeps waiting")
    }

    private static func editingAgainReplacesTheEdit() throws {
        let entry = makeEntry(offset: 1, transcript: "one")
        let first = TranscriptEditor.keepingEdit("two", of: entry, newAlternateID: UUID()) ?? entry
        let second = TranscriptEditor.keepingEdit("three", of: first, newAlternateID: UUID()) ?? first
        try expect(second.transcriptVariants.map(\.text) == ["three", "one"], "the second edit takes the first one's place")
        try expect(second.transcriptIsEdited, "and is still an edit")
        try expect(TranscriptEditor.keepingEdit("two", of: first, newAlternateID: UUID()) == nil, "pasting the same text again changes nothing")
    }

    private static func editsStayMarkedAsVersionsComeAndGo() throws {
        let entry = makeEntry(offset: 1, transcript: "heard")
        let edited = TranscriptEditor.keepingEdit("Mine.", of: entry, newAlternateID: UUID()) ?? entry
        let again = TranscriptEditor.addingRegeneration(
            to: edited, transcript: "heard again", modelId: "whisper", modelName: "Whisper", newAlternateID: UUID()
        )
        try expect(again.transcriptVariants.map(\.text) == ["heard again", "Mine.", "heard"], "Transcribe Again adds a version on top")
        try expect(again.transcriptVariants.map { $0.isEdited ?? false } == [false, true, false], "only the user's is an edit")
        let back = TranscriptEditor.removing(variantID: again.id, from: again)
        try expect(back.transcript == "Mine." && back.transcriptIsEdited, "removing it brings the edit back, still marked")
    }

    private static func versionsAreNamedForWhoWroteThem() throws {
        func titles(_ entry: RecordingHistoryEntry) -> [String] {
            entry.transcriptVariants.map { TranscriptEditor.title(of: $0, in: entry) }
        }
        let entry = makeEntry(offset: 1, transcript: "heard")
        try expect(titles(entry) == ["Parakeet"], "a take is its model's")
        let edited = TranscriptEditor.keepingEdit("Mine.", of: entry, newAlternateID: UUID()) ?? entry
        try expect(titles(edited) == ["Edited", "Original transcript · Parakeet"], "an edit names no model")
        let again = TranscriptEditor.addingRegeneration(
            to: edited, transcript: "heard again", modelId: "whisper", modelName: "Whisper", newAlternateID: UUID()
        )
        try expect(titles(again) == ["Whisper", "Edited", "Original transcript · Parakeet"], "nor once it is an older version")
        let withoutEdit = TranscriptEditor.removing(variantID: again.transcriptVariants[1].id, from: again)
        try expect(titles(withoutEdit) == ["Whisper", "Parakeet"], "without the edit there is no original")
        let unnamed = entry.updatingTranscripts(transcript: "heard", modelId: nil, modelName: nil, alternates: nil)
        try expect(titles(unnamed) == ["Transcript"], "a take from before models were recorded")

        // Making one current moves the others about, but not what they are.
        func using(_ text: String, in entry: RecordingHistoryEntry) throws -> RecordingHistoryEntry {
            try promoting(text, in: entry)
        }
        let edit = try using("Mine.", in: again)
        try expect(titles(edit) == ["Edited", "Whisper", "Original transcript · Parakeet"], "another model's text isn't the original")
        let heard = try using("heard", in: edit)
        try expect(titles(heard) == ["Parakeet", "Edited", "Whisper"], "nor when the original is current")
        try expect(titles(try using("Mine.", in: heard)) == ["Edited", "Original transcript · Parakeet", "Whisper"], "which it is again after")
    }

    private static func promoting(_ text: String, in entry: RecordingHistoryEntry) throws -> RecordingHistoryEntry {
        guard let id = entry.transcriptVariants.first(where: { $0.text == text })?.id,
              let updated = TranscriptEditor.promoting(variantID: id, in: entry, newAlternateID: UUID()) else {
            throw RecordingHistoryHarnessFailure(description: "\(text) can be made current")
        }
        return updated
    }

    private static func anOlderVersionCanBeCurrentAgain() throws {
        let entry = makeEntry(
            offset: 1, transcript: "one two three four", source: .meeting, isFavorite: true,
            summary: sampleSummary, originalAudio: original
        )
        let again = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "one two", modelId: "whisper", modelName: "Whisper", newAlternateID: UUID()
        )
        let back = try promoting("one two three four", in: again)
        try expect(back.transcriptVariants.map(\.text) == ["one two three four", "one two"], "it moves to the top, the other stays below")
        try expect(back.modelId == entry.modelId && back.modelName == entry.modelName, "with the model that wrote it")
        try expect(back.alternates?.first?.modelName == "Whisper", "and so does the one it replaced")
        try expect(Set(back.transcriptVariants.map(\.id)).count == 2 && back.id == entry.id, "each under an id of its own")
        try expect(back.updatingTranscripts(transcript: entry.transcript, modelId: entry.modelId, modelName: entry.modelName, alternates: nil) == entry,
                   "nothing else changes")

        let stored = try JSONDecoder().decode(RecordingHistoryEntry.self, from: JSONEncoder().encode(back))
        try expect(stored == back, "it is still current after a relaunch")

        var shuffled = TranscriptEditor.addingRegeneration(
            to: back, transcript: "three", modelId: "m", modelName: "M", newAlternateID: UUID()
        )
        for text in ["one two", "three", "one two", "one two three four", "three"] {
            shuffled = try promoting(text, in: shuffled)
            try expect(shuffled.transcript == text, "\(text) is current")
            try expect(shuffled.transcriptVariants.map(\.text).sorted() == ["one two", "one two three four", "three"], "none lost or doubled")
            try expect(Set(shuffled.transcriptVariants.map(\.id)).count == 3, "no id used twice")
        }

        try expect(TranscriptEditor.promoting(variantID: back.id, in: back, newAlternateID: UUID()) == nil, "the current one already is")
        try expect(TranscriptEditor.promoting(variantID: UUID(), in: back, newAlternateID: UUID()) == nil, "an unknown one changes nothing")
    }

    private static func insightsSayWhichVersionTheyCameFrom() throws {
        func summary(of text: String) -> TranscriptSummary {
            TranscriptSummary(
                text: "S", generatedAt: Date(timeIntervalSinceReferenceDate: 0), modelId: "m", sourceDigest: TranscriptDigest.of(text)
            )
        }
        let entry = makeEntry(offset: 1, transcript: "whole", source: .meeting).updatingSummary(summary(of: "whole"))
        let again = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "half", modelId: "w", modelName: "W", newAlternateID: UUID()
        )
        try expect(again.isStale(.summary), "a summary of the version before is out of date")
        let back = try promoting("whole", in: again)
        try expect(back.summary == entry.summary && !back.isStale(.summary), "and right again once that version is current")
        let ofHalf = again.updatingSummary(summary(of: "half"))
        try expect(!ofHalf.isStale(.summary) && (try promoting("whole", in: ofHalf)).isStale(.summary), "one of the newer version then isn't")
    }

    private static func undoSurvivesAVersionMadeCurrentMeanwhile() throws {
        func version(_ text: String) -> TranscriptVariant {
            TranscriptVariant(id: UUID(), text: text, modelId: "id-\(text)", modelName: text)
        }
        let entry = makeEntry(offset: 1).updatingTranscripts(
            transcript: "current", modelId: "m", modelName: "M", alternates: [version("second"), version("third")]
        )
        for removed in ["current", "second", "third"] {
            let id = entry.transcriptVariants.first { $0.text == removed }!.id
            guard let taken = TranscriptEditor.takingOut(variantID: id, from: entry, spareID: UUID()),
                  let other = taken.entry.alternates?.first?.text else {
                throw RecordingHistoryHarnessFailure(description: "\(removed) can be removed")
            }
            let used = try promoting(other, in: taken.entry)
            guard let restored = TranscriptEditor.restoring(taken.piece, to: used) else {
                throw RecordingHistoryHarnessFailure(description: "\(removed) can still come back")
            }
            try expect(restored.transcript == other, "\(other) stays current")
            try expect(restored.transcriptVariants.map(\.text).sorted() == ["current", "second", "third"], "\(removed) is back, once")
            try expect(Set(restored.transcriptVariants.map(\.id)).count == 3, "no id used twice")
            let roundTrip = try promoting(taken.entry.transcript, in: used)
            try expect(TranscriptEditor.restoring(taken.piece, to: roundTrip)?.transcript == entry.transcript,
                       "as if nothing happened once the first one is current again")
        }
    }

    private static func removingTheVideoKeepsEverythingElse() throws {
        let entry = makeEntry(
            offset: 1, source: .meeting, isFavorite: true, summary: sampleSummary,
            originalAudio: original, videoFileName: "x.mp4"
        )
        try expect(
            entry.audioFileNames == [entry.audioFileName, "x-original.wav", "x.mp4"],
            "an entry owns its audio, its original and its screen video"
        )
        let removed = entry.updatingVideo(fileName: nil)
        try expect(removed.audioFileNames == [entry.audioFileName, "x-original.wav"], "only the video goes")
        try expect(removed.updatingVideo(fileName: "x.mp4") == entry, "and nothing else changes")
        try expect(entry.removingOriginalAudio().videoFileName == "x.mp4", "removing the original leaves the video")
        let id = UUID()
        try expect(RecordingHistoryEntry.videoFileName(for: id) == "\(id.uuidString).mp4", "a video is named for its entry")
    }

    private static func removingTheOriginalKeepsEverythingElse() throws {
        let entry = makeEntry(offset: 1, source: .meeting, isFavorite: true, summary: sampleSummary, originalAudio: original)
        try expect(entry.audioFileNames == [entry.audioFileName, "x-original.wav"], "an entry owns both files")
        let removed = entry.removingOriginalAudio()
        try expect(removed.originalAudio == nil, "the original goes")
        try expect(removed.audioFileNames == [entry.audioFileName], "leaving only the audio")
        try expect(removed == entry.updatingFavorite(true).removingOriginalAudio(), "and nothing else changes")
        try expect(removed.summary == sampleSummary && removed.isFavorited, "summary and star kept")
    }

    private static func prunedEntryTakesItsOriginalWithIt() throws {
        let old = makeEntry(offset: 1, originalAudio: original, videoFileName: "x.mp4")
        let outcome = RecordingHistoryPruner.prune([old, makeEntry(offset: 2)], maxWithAudio: 1, maxTextOnly: 0, pinned: [])
        try expect(outcome.removed == [old], "the oldest plain entry is pruned")
        try expect(outcome.removed.flatMap(\.audioFileNames).contains("x-original.wav"), "and its original's file with it")
        try expect(outcome.removed.flatMap(\.audioFileNames).contains("x.mp4"), "and its screen video's")
    }

    // MARK: Text-only rows

    private static func pruning(_ entries: [RecordingHistoryEntry], pinned: Set<UUID> = []) -> RecordingHistoryPruner.Outcome {
        RecordingHistoryPruner.prune(entries, maxWithAudio: cap, maxTextOnly: textCap, pinned: pinned)
    }

    private static func dictations(_ offsets: ClosedRange<Int>) -> [RecordingHistoryEntry] {
        offsets.reversed().map { makeEntry(offset: TimeInterval($0), transcript: "words \($0)") }
    }

    private static func pastTheAudioCapOnlyTheAudioGoes() throws {
        let full = dictations(1...cap)
        let untouched = pruning(full)
        try expect(untouched.kept == full, "a library at the cap is left as it is")
        try expect(untouched.unusedFileNames.isEmpty && untouched.madeTextOnly.isEmpty, "and no file is let go")

        let app = RecordingHistoryEntry.PasteDestination(bundleID: "com.apple.Notes", name: "Notes")
        let oldest = makeEntry(offset: 0, transcript: "the oldest words", originalAudio: original, pastedInto: app)
        let outcome = pruning(full + [oldest])
        try expect(outcome.removed.isEmpty, "the row past the cap stays")
        try expect(outcome.kept.dropLast() == full[...], "the newest \(cap) keep everything")
        guard let kept = outcome.kept.last else { return }
        try expect(kept.id == oldest.id && kept.isTextOnly, "the oldest is text only")
        try expect(kept.transcript == "the oldest words" && kept.pastedInto == app && kept.modelName == "Parakeet",
                   "with its words, its app and its model")
        try expect(outcome.madeTextOnly == [oldest], "and is handed back as it was")
        try expect(outcome.unusedFileNames == oldest.audioFileNames, "for its audio and its original to be deleted")
        try expect(kept.audioFileNames.isEmpty, "a text-only row owns no file")
        try expect(kept.updatingFavorite(true).isTextOnly, "and an edit doesn't make it look as if it had one")

        let next = pruning([makeEntry(offset: TimeInterval(cap + 1))] + outcome.kept)
        try expect(next.madeTextOnly.map(\.id) == [full.last!.id], "the next dictation takes one more row's audio")
        try expect(next.kept.count == cap + 2 && next.removed.isEmpty, "and nobody's words")
    }

    private static func textOnlyRowsHaveACapOfTheirOwn() throws {
        let all = dictations(1...(cap + textCap + 5))
        let outcome = pruning(all.shuffled())
        try expect(outcome.kept.count == cap + textCap, "both caps full")
        try expect(outcome.kept.prefix(cap).allSatisfy { !$0.isTextOnly }, "the newest \(cap) have their audio")
        try expect(outcome.kept.dropFirst(cap).allSatisfy(\.isTextOnly), "the \(textCap) before them their text")
        try expect(outcome.removed == Array(all.suffix(5)), "the oldest go entirely")
        try expect(outcome.unusedFileNames.count == textCap + 5, "with every file no row owns any more")
        try expect(isNewestFirst(outcome.kept), "newest first")

        let next = pruning([makeEntry(offset: 5_000)] + outcome.kept)
        try expect(next.removed.map(\.id) == [outcome.kept.last!.id], "one more dictation, one row fewer")
        try expect(next.unusedFileNames.count == 1, "whose audio was long gone: only the newly silent row's file goes")
    }

    private static func starringATextOnlyRowKeepsIt() throws {
        let old = makeEntry(offset: 0, transcript: "keep me").removingAudio()
        let starred = old.updatingFavorite(true)
        let later = dictations(1...(cap + textCap))
        let kept = pruning(later + [starred])
        try expect(kept.kept.contains(starred) && kept.removed.isEmpty, "a starred text-only row is past both caps' reach")
        try expect(pruning(later + [old]).removed == [old], "without the star it is the one to go")

        let unstarred = RecordingHistoryPruner.stampingLostProtection(
            from: starred, to: starred.updatingFavorite(false), at: Date(timeIntervalSinceReferenceDate: 9_000)
        )
        let after = pruning(later + [unstarred])
        try expect(after.kept.contains(unstarred), "unstarred, it queues as the newest text-only row")
        try expect(after.kept.filter { !$0.isTextOnly }.count == cap, "without taking a place from a row with audio")
    }

    private static func whatIsProtectedOrInUseKeepsItsAudio() throws {
        let failed = makeEntry(offset: 0.1, transcript: RecordingHistoryEntry.placeholderTranscript, status: failedStatus)
        let legacy = makeEntry(offset: 0.2, transcript: RecordingHistoryEntry.legacyRecoveredTranscript)
        let conversation = makeEntry(offset: 0.3, source: .meeting)
        let busy = makeEntry(offset: 0.4)
        let old = [busy, conversation, legacy, failed]
        let outcome = pruning(dictations(1...cap) + old, pinned: [busy.id])
        try expect(old.allSatisfy(outcome.kept.contains), "waiting for a transcript, a conversation, or in use: kept whole")
        try expect(outcome.unusedFileNames.isEmpty, "with their files")
    }

    // MARK: Launch

    private static func aRowWithoutItsAudioKeepsItsWords() throws {
        func launched(_ entry: RecordingHistoryEntry, onDisk: Set<String>) -> RecordingHistoryEntry? {
            RecordingHistoryPruner.reconciling(entry) { onDisk.contains($0) }
        }
        let real = makeEntry(offset: 1, source: .meeting, summary: sampleSummary, originalAudio: original)
        try expect(launched(real, onDisk: Set(real.audioFileNames)) == real, "a row with its files is unchanged")
        let gone = launched(real, onDisk: [])
        try expect(gone == real, "without them it stays, summary and all")
        try expect(gone?.audioFileNames == real.audioFileNames,
                   "still naming them, so files put back play and the sweep leaves them be")
        try expect(gone?.isTextOnly == false, "and isn't mistaken for a row whose audio the cap removed")

        let waiting = makeEntry(
            offset: 2, transcript: RecordingHistoryEntry.placeholderTranscript, source: .meeting, status: failedStatus,
            originalAudio: original
        )
        try expect(launched(waiting, onDisk: []) == nil, "with no words and no audio there is nothing to keep")
        let legacy = makeEntry(offset: 2, transcript: RecordingHistoryEntry.legacyRecoveredTranscript, source: .meeting)
        try expect(launched(legacy, onDisk: []) == nil, "nor in an older build's")
        try expect(launched(waiting, onDisk: [waiting.audioFileName]) == waiting, "its audio keeps it")
        try expect(launched(waiting, onDisk: ["x-original.wav"]) == waiting, "so does its kept original")
        let videoName = RecordingHistoryEntry.videoFileName(for: waiting.id)
        try expect(launched(waiting, onDisk: [videoName])?.videoFileName == videoName, "and its screen video, named again")

        let filmed = real.updatingVideo(fileName: RecordingHistoryEntry.videoFileName(for: real.id))
        try expect(launched(filmed, onDisk: [real.audioFileName]) == real, "a video that is gone only loses the video")
    }

    private static func launchKeepsTextOnlyRowsAndPrunesLikeAnInsert() throws {
        let stored = pruning(dictations(1...(cap + 50))).kept
        let onDisk = Set(stored.flatMap(\.audioFileNames))
        try expect(onDisk.count == cap, "only the rows with audio have files")
        let loaded = pruning(stored.compactMap { entry in
            RecordingHistoryPruner.reconciling(entry) { onDisk.contains($0) }
        })
        try expect(loaded.kept == stored, "a relaunch changes nothing")
        try expect(loaded.removed.isEmpty && loaded.madeTextOnly.isEmpty, "so there is nothing to write or delete")

        // An Undo left the library over the cap when the app quit.
        let over = pruning(stored + [makeEntry(offset: TimeInterval(cap + 60))])
        try expect(over.madeTextOnly.count == 1 && over.removed.isEmpty, "launch trims it as the next dictation would")
    }

    // MARK: Undo of a removed insight or version

    private static func takingOut(
        _ kind: InsightKind, from entry: RecordingHistoryEntry
    ) throws -> (entry: RecordingHistoryEntry, piece: RemovedPiece) {
        guard let taken = TranscriptEditor.takingOut(kind, from: entry) else {
            throw RecordingHistoryHarnessFailure(description: "\(kind) can be removed")
        }
        return taken
    }

    private static func undoPutsBackOnlyWhatWasRemoved() throws {
        let ticked = TranscriptActionItems(
            items: (1...5).map { ActionItem(text: "Task \($0)", isDone: $0 <= 3) },
            generatedAt: Date(timeIntervalSinceReferenceDate: 0),
            modelId: "gpt-5.5",
            sourceDigest: "0123456789abcdef"
        )
        let entry = makeEntry(offset: 1, source: .meeting, summary: sampleSummary, actionItems: ticked)
        for kind in InsightKind.builtIns {
            let taken = try takingOut(kind, from: entry)
            try expect(!taken.entry.hasInsight(kind), "\(kind) goes")
            try expect(TranscriptEditor.restoring(taken.piece, to: taken.entry) == entry, "\(kind) comes back exactly as it was")
        }

        let taken = try takingOut(.actionItems, from: entry)
        let changed = taken.entry.updatingFavorite(true).updatingSpeakerNames(["Speaker 1": "Kara"]).updatingSummary(nil)
        let restored = TranscriptEditor.restoring(taken.piece, to: changed)
        try expect(restored?.actionItems == ticked, "all five items, three of them ticked")
        try expect(restored?.isFavorited == true, "a star given meanwhile stays")
        try expect(restored?.speakerNames == ["Speaker 1": "Kara"], "and so does a name")
        try expect(restored?.summary == nil, "and nothing else removed comes back with it")

        try expect(TranscriptEditor.takingOut(.summary, from: makeEntry(offset: 1)) == nil, "nothing to remove, nothing to undo")
    }

    private static func undoNeverReplacesSomethingNewer() throws {
        let entry = makeEntry(offset: 1, source: .meeting, summary: sampleSummary, actionItems: sampleActionItems)
        let newer = TranscriptSummary(
            text: "A newer reading.", generatedAt: Date(timeIntervalSinceReferenceDate: 9), modelId: "m", sourceDigest: "d"
        )
        let summary = try takingOut(.summary, from: entry)
        try expect(TranscriptEditor.restoring(summary.piece, to: summary.entry.updatingSummary(newer)) == nil, "a newer summary stays")
        let items = try takingOut(.actionItems, from: entry)
        let newerItems = TranscriptActionItems(
            items: [], generatedAt: Date(timeIntervalSinceReferenceDate: 9), modelId: "m", sourceDigest: "d"
        )
        try expect(TranscriptEditor.restoring(items.piece, to: items.entry.updatingActionItems(newerItems)) == nil, "so does a newer checklist")
    }

    private static func result(_ title: String) -> CustomInsight {
        CustomInsight(
            title: title, instruction: title, text: title,
            generatedAt: Date(timeIntervalSinceReferenceDate: 0), modelId: "m", sourceDigest: "d"
        )
    }

    private static func undoPutsAResultBackInItsPlace() throws {
        let results = ["new", "mid", "old"].map(result)
        let entry = makeEntry(offset: 1, customInsights: results)
        for removed in results {
            let taken = try takingOut(.custom(removed.id), from: entry)
            try expect(taken.entry.customInsightList.count == 2, "\(removed.title) goes")
            try expect(TranscriptEditor.restoring(taken.piece, to: taken.entry) == entry, "\(removed.title) comes back in its place")
        }

        let mid = try takingOut(.custom(results[1].id), from: makeEntry(offset: 1, customInsights: Array(results.suffix(2))))
        let arrived = result("arrived")
        let restored = TranscriptEditor.restoring(mid.piece, to: mid.entry.updatingCustomInsights([arrived, results[2]]))
        try expect(restored?.customInsightList.map(\.title) == ["arrived", "mid", "old"], "behind one that arrived meanwhile")

        let full = try takingOut(.custom(results[0].id), from: entry)
        let refilled = full.entry.updatingCustomInsights([arrived] + full.entry.customInsightList)
        try expect(TranscriptEditor.restoring(full.piece, to: refilled) == nil, "never past the limit on results")

        let only = try takingOut(.custom(results[0].id), from: makeEntry(offset: 1, customInsights: [results[0]]))
        try expect(only.entry.customInsights == nil, "the last one gone leaves no empty list behind")
    }

    private static func undoPutsAVersionBackInItsPlace() throws {
        func version(_ text: String, isEdited: Bool? = nil) -> TranscriptVariant {
            TranscriptVariant(id: UUID(), text: text, modelId: "id-\(text)", modelName: text, isEdited: isEdited)
        }
        let entry = makeEntry(offset: 1).updatingTranscripts(
            transcript: "current", modelId: "m", modelName: "M",
            alternates: [version("second", isEdited: true), version("third"), version("fourth")], isEdited: nil
        )
        func taking(_ id: UUID) throws -> (entry: RecordingHistoryEntry, piece: RemovedPiece) {
            guard let taken = TranscriptEditor.takingOut(variantID: id, from: entry, spareID: UUID()) else {
                throw RecordingHistoryHarnessFailure(description: "a version can be removed")
            }
            return taken
        }
        func texts(_ entry: RecordingHistoryEntry?) -> [String] { entry?.transcriptVariants.map(\.text) ?? [] }

        for variant in entry.transcriptVariants {
            let taken = try taking(variant.id)
            try expect(!texts(taken.entry).contains(variant.text), "\(variant.text) goes")
            try expect(TranscriptEditor.restoring(taken.piece, to: taken.entry) == entry,
                       "\(variant.text) comes back in its place, every version with its own id and model")
            let starred = TranscriptEditor.restoring(taken.piece, to: taken.entry.updatingFavorite(true))
            try expect(starred == entry.updatingFavorite(true), "keeping a star given meanwhile")
        }

        // Transcribe Again finished inside the window.
        for (removed, expected) in [
            ("current", ["newer", "current", "second", "third", "fourth"]),
            ("third", ["newer", "current", "second", "third", "fourth"]),
        ] {
            let taken = try taking(entry.transcriptVariants.first { $0.text == removed }!.id)
            let regenerated = TranscriptEditor.addingRegeneration(
                to: taken.entry, transcript: "newer", modelId: "n", modelName: "N", newAlternateID: UUID()
            )
            let restored = TranscriptEditor.restoring(taken.piece, to: regenerated)
            try expect(texts(restored) == expected, "\(removed) lines up behind the newer version: \(texts(restored))")
            try expect(Set(restored?.transcriptVariants.map(\.id) ?? []).count == 5, "with no id used twice")
        }

        try expect(TranscriptEditor.takingOut(variantID: UUID(), from: entry, spareID: UUID()) == nil, "an unknown version removes nothing")
        let single = makeEntry(offset: 1)
        try expect(TranscriptEditor.takingOut(variantID: single.id, from: single, spareID: UUID()) == nil, "nor does the only one")
    }

    private static func joinsMeetingPiecesDroppingEmpties() throws {
        let result = MeetingTranscriptJoiner.join(["Hello world", "  ", "", "second part"])
        try expect(result == "Hello world second part", "joins non-empty pieces with single spaces")
    }

    private static func joinTrimsEachPiece() throws {
        let result = MeetingTranscriptJoiner.join(["  leading", "trailing  ", "\nnewline\n"])
        try expect(result == "leading trailing newline", "trims whitespace/newlines around each piece")
        try expect(MeetingTranscriptJoiner.join([]).isEmpty, "empty input → empty string")
        try expect(MeetingTranscriptJoiner.join(["", "  "]).isEmpty, "all-empty input → empty string")
    }

    private static func pruneKeepsNewestAndRemovesOverflow() throws {
        let entries = [
            makeEntry(offset: 100),
            makeEntry(offset: 300),
            makeEntry(offset: 200),
        ]
        let outcome = RecordingHistoryPruner.prune(entries, maxWithAudio: 2, maxTextOnly: 0, pinned: [])
        try expect(outcome.kept.count == 2, "keeps as many as the cap allows")
        try expect(outcome.kept[0].createdAt.timeIntervalSinceReferenceDate == 300, "newest first")
        try expect(outcome.kept[1].createdAt.timeIntervalSinceReferenceDate == 200, "second newest second")
        try expect(outcome.removed.count == 1, "removes the overflow")
        try expect(outcome.removed[0].createdAt.timeIntervalSinceReferenceDate == 100, "oldest is removed")
    }

    private static func pruneSortsRegardlessOfInputOrder() throws {
        let ascending = [makeEntry(offset: 1), makeEntry(offset: 2), makeEntry(offset: 3)]
        let outcome = RecordingHistoryPruner.prune(ascending, maxWithAudio: 10, maxTextOnly: 0, pinned: [])
        let times = outcome.kept.map { $0.createdAt.timeIntervalSinceReferenceDate }
        try expect(times == [3, 2, 1], "unsorted input is normalized to newest-first")
    }

    private static func pruneWithNonPositiveMaxRemovesEveryUnprotected() throws {
        let favorite = makeEntry(offset: 0, isFavorite: true)
        let entries = [makeEntry(offset: 1), favorite, makeEntry(offset: 2)]
        let zero = RecordingHistoryPruner.prune(entries, maxWithAudio: 0, maxTextOnly: 0, pinned: [])
        try expect(zero.kept == [favorite], "a cap of 0 keeps only protected entries")
        try expect(zero.removed.count == 2, "a cap of 0 removes every unprotected entry")
        let negative = RecordingHistoryPruner.prune(entries, maxWithAudio: -5, maxTextOnly: 0, pinned: [])
        try expect(negative.kept == [favorite] && negative.removed.count == 2, "a negative cap acts like 0")
    }

    private static func pruneUnderCapKeepsAll() throws {
        let entries = [makeEntry(offset: 1), makeEntry(offset: 2)]
        let outcome = RecordingHistoryPruner.prune(entries, maxWithAudio: 5, maxTextOnly: 0, pinned: [])
        try expect(outcome.kept.count == 2 && outcome.removed.isEmpty, "below cap keeps everything")
    }

    private static func protectionCoversFavoritesConversationsInsightsAndSpeakers() throws {
        let isProtected = RecordingHistoryPruner.isProtected
        try expect(!isProtected(makeEntry(offset: 1)), "a legacy entry with no source is an ordinary dictation")
        try expect(!isProtected(makeEntry(offset: 1, source: .dictation)), "a plain dictation is prunable")
        try expect(!isProtected(makeEntry(offset: 1, isFavorite: false)), "an unstarred entry is prunable")
        try expect(isProtected(makeEntry(offset: 1, isFavorite: true)), "favorites are protected")
        try expect(isProtected(makeEntry(offset: 1, source: .meeting)), "conversations are protected")
        try expect(isProtected(makeEntry(offset: 1, summary: sampleSummary)), "a summary protects its recording")
        try expect(isProtected(makeEntry(offset: 1, actionItems: sampleActionItems)), "action items protect their recording")
        try expect(isProtected(makeEntry(offset: 1, customInsights: [sampleCustomInsight])), "a custom result protects its recording")
        try expect(!isProtected(makeEntry(offset: 1, customInsights: [])), "an empty custom list is no insight")
        try expect(isProtected(makeEntry(offset: 1, speakerNames: ["Speaker 1": "Kara"])), "speaker names protect their recording")
        try expect(!isProtected(makeEntry(offset: 1, speakerNames: [:])), "an empty name map is no names")
        try expect(isProtected(makeEntry(offset: 1, source: .dictation, status: failedStatus)),
                   "a take still waiting for its transcript is protected")
    }

    private static func favoriteSurvives250Inserts() throws {
        let favorite = makeEntry(offset: 0, isFavorite: true)
        let (library, removed) = insertingDictations(250, after: 0, into: [favorite])
        try expect(library.contains(favorite), "the oldest entry survives 250 inserts when it's a favorite")
        try expect(!removed.contains(favorite), "the favorite is never handed back for deletion")
        try expect(library.count == cap + 1, "favorite plus a full cap of dictations (got \(library.count))")
        try expect(unprotectedCount(library) == cap, "the cap counts only unprotected entries")
        try expect(removed.count == 50, "exactly the overflow of dictations is pruned (got \(removed.count))")
        try expect(
            removed.map { $0.createdAt.timeIntervalSinceReferenceDate }.sorted() == (1...50).map(TimeInterval.init),
            "the pruned dictations are the 50 oldest"
        )
        try expect(isNewestFirst(library), "the library stays newest-first")
    }

    private static func conversationSurvives250Dictations() throws {
        let conversation = makeEntry(offset: 0, source: .meeting)
        let (library, removed) = insertingDictations(250, after: 0, into: [conversation])
        try expect(library.contains(conversation), "a conversation survives 250 dictations")
        try expect(!removed.contains(conversation), "the conversation is never pruned")
        try expect(library.last == conversation, "the oldest entry keeps its place at the end")
        try expect(isNewestFirst(library), "the library stays newest-first")
    }

    private static func insightAndSpeakerEntriesSurvive250Inserts() throws {
        let protected = [
            makeEntry(offset: 0.1, summary: sampleSummary),
            makeEntry(offset: 0.2, actionItems: sampleActionItems),
            makeEntry(offset: 0.3, customInsights: [sampleCustomInsight]),
            makeEntry(offset: 0.4, speakerNames: ["Speaker 1": "Kara"]),
        ]
        let (library, removed) = insertingDictations(250, after: 1, into: protected)
        for entry in protected {
            try expect(library.contains(entry), "an entry with insights or speaker names survives 250 inserts")
        }
        try expect(removed.allSatisfy { !RecordingHistoryPruner.isProtected($0) }, "only unprotected entries are pruned")
        try expect(unprotectedCount(library) == cap, "the dictations still fill exactly the cap")
        try expect(isNewestFirst(library), "the library stays newest-first")
    }

    /// A take whose transcription failed waits in History for a top-up or
    /// another model. Hundreds of dictations made meanwhile must not prune it,
    /// and once it is transcribed it is an ordinary dictation again, ranked
    /// from that moment.
    private static func failedTakeSurvives250DictationsUntilTranscribed() throws {
        let failed = makeEntry(offset: 0, transcript: "placeholder", source: .dictation, status: failedStatus)
        let (library, removed) = insertingDictations(250, after: 0, into: [failed])
        try expect(library.contains(failed), "a failed take survives 250 dictations")
        try expect(!removed.contains(failed), "the failed take is never handed back for deletion")
        try expect(unprotectedCount(library) == cap, "the dictations still fill exactly the cap")

        guard let resolved = failed.resolvingPlaceholder(transcript: "hello", modelId: "parakeet", modelName: "Parakeet") else {
            throw RecordingHistoryHarnessFailure(description: "a failed take resolves")
        }
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        let stamped = RecordingHistoryPruner.stampingLostProtection(from: failed, to: resolved, at: now)
        try expect(!RecordingHistoryPruner.isProtected(stamped), "a transcribed take is an ordinary dictation")
        try expect(RecordingHistoryPruner.retainedSince(stamped) == now,
                   "and queues behind the cap from when it was transcribed, not from when it was recorded")
    }

    /// Protected entries are never evicted, even when they alone outnumber the
    /// cap; the unprotected ones interleaved with them are still capped.
    private static func protectedEntriesBeyondCapAreAllKept() throws {
        var entries: [RecordingHistoryEntry] = []
        for i in 0..<(cap + 50) {
            // Even offsets, alternating favorites and conversations.
            entries.append(i % 2 == 0
                ? makeEntry(offset: TimeInterval(i * 2), isFavorite: true)
                : makeEntry(offset: TimeInterval(i * 2), source: .meeting))
        }
        // Odd offsets, spread through the protected ones.
        let dictations = (0..<5).map { makeEntry(offset: TimeInterval($0 * 100 + 1)) }
        let outcome = RecordingHistoryPruner.prune((dictations + entries).shuffled(), maxWithAudio: 2, maxTextOnly: 0, pinned: [])
        try expect(outcome.kept.count == cap + 50 + 2, "every protected entry kept, plus the newest 2 dictations")
        try expect(entries.allSatisfy(outcome.kept.contains), "no protected entry is removed past the cap")
        try expect(
            outcome.removed.map(\.id) == dictations.prefix(3).reversed().map(\.id),
            "the 3 oldest dictations go, newest-first"
        )
        try expect(isNewestFirst(outcome.kept), "protected and unprotected entries interleave newest-first")
    }

    /// What the store's `mutateEntry` does with each edit: stamp the moment
    /// protection is lost, and only then.
    private static func lostProtectionIsStampedOnlyWhenLost() throws {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        func stamped(_ original: RecordingHistoryEntry, _ updated: RecordingHistoryEntry) -> Date? {
            RecordingHistoryPruner.stampingLostProtection(from: original, to: updated, at: now).unprotectedAt
        }
        let favorite = makeEntry(offset: 1, isFavorite: true)
        try expect(stamped(favorite, favorite.updatingFavorite(false)) == now, "unstarring stamps the moment")

        let summarized = makeEntry(offset: 1, summary: sampleSummary)
        try expect(stamped(summarized, summarized.updatingSummary(nil)) == now, "removing the last insight stamps it")

        let named = makeEntry(offset: 1, speakerNames: ["Speaker 1": "Kara"])
        try expect(stamped(named, named.updatingSpeakerNames(nil)) == now, "clearing speaker names stamps it")

        let starredAndSummarized = makeEntry(offset: 1, isFavorite: true, summary: sampleSummary)
        try expect(
            stamped(starredAndSummarized, starredAndSummarized.updatingFavorite(false)) == nil,
            "still protected by its summary, so nothing is lost"
        )
        let conversation = makeEntry(offset: 1, source: .meeting, isFavorite: true)
        try expect(stamped(conversation, conversation.updatingFavorite(false)) == nil, "a conversation stays protected")

        let plain = makeEntry(offset: 1)
        try expect(stamped(plain, plain.updatingFavorite(true)) == nil, "gaining protection stamps nothing")
        try expect(stamped(plain, plain.updatingFavorite(false)) == nil, "an unprotected edit stamps nothing")
    }

    private static func unprotectedAtRoundTripsAndSurvivesEdits() throws {
        let when = Date(timeIntervalSinceReferenceDate: 500)
        let entry = makeEntry(offset: 1).updatingUnprotectedAt(when)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let round = try decoder.decode([RecordingHistoryEntry].self, from: encoder.encode([entry])).first
        try expect(round?.unprotectedAt == when, "unprotectedAt round-trips through Codable")

        let legacy = """
        [{"id":"\(UUID().uuidString)","createdAt":"2026-01-01T00:00:00Z","transcript":"t","audioFileName":"a.wav","durationSeconds":1,"sampleRate":16000}]
        """
        let decoded = try decoder.decode([RecordingHistoryEntry].self, from: Data(legacy.utf8)).first
        try expect(decoded?.unprotectedAt == nil, "an index written before unprotectedAt decodes as never unprotected")

        try expect(entry.updatingSummary(sampleSummary).unprotectedAt == when, "other edits carry the date through")
        try expect(entry.updatingFavorite(true).unprotectedAt == when, "starring again keeps it (unused while protected)")
    }

    /// Unstarring an old favorite must not turn the next dictation into its
    /// deletion: it queues behind the newest dictations as of the unstar and
    /// rolls off only after `cap` newer ones, like any other.
    private static func unstarredOldFavoriteSurvivesTheNextInsert() throws {
        let favorite = makeEntry(offset: 0, isFavorite: true)
        let (full, _) = insertingDictations(cap, after: 0, into: [favorite])
        let unstarredAt = Date(timeIntervalSinceReferenceDate: TimeInterval(cap) + 0.5)
        let library = full.map { entry in
            entry.id == favorite.id
                ? RecordingHistoryPruner.stampingLostProtection(from: entry, to: entry.updatingFavorite(false), at: unstarredAt)
                : entry
        }

        let (afterOne, removedByOne) = insertingDictations(1, after: TimeInterval(cap), into: library)
        try expect(afterOne.contains { $0.id == favorite.id }, "the unstarred recording survives the next insert")
        try expect(
            removedByOne.map { $0.createdAt.timeIntervalSinceReferenceDate } == [2, 1],
            "the oldest dictations go in its place"
        )
        try expect(afterOne.last?.id == favorite.id, "it keeps its place in the list, oldest at the bottom")
        try expect(isNewestFirst(afterOne), "the list stays newest-first by recording date")

        // 200 dictations newer than the unstar in all, then it goes like any other.
        let (afterMost, _) = insertingDictations(cap - 2, after: TimeInterval(cap + 1), into: afterOne)
        try expect(afterMost.contains { $0.id == favorite.id }, "still there with fewer than 200 newer dictations")
        let (afterAll, removedLast) = insertingDictations(1, after: TimeInterval(2 * cap - 1), into: afterMost)
        try expect(!afterAll.contains { $0.id == favorite.id }, "gone once 200 newer dictations have been made")
        try expect(removedLast.map(\.id) == [favorite.id], "and it is the one removed")
    }

    /// An insight or regeneration running on an old dictation pins it: the
    /// dictations landing meanwhile can't prune the row its result is for, and
    /// pinning never pushes another entry out early. Once the job ends the pin
    /// is released and the cap applies as if it had never been there.
    private static func entryWithARunningJobSurvivesInserts() throws {
        let (full, _) = insertingDictations(cap, after: 0, into: [])
        let busy = full.last!
        try expect(busy.createdAt.timeIntervalSinceReferenceDate == 1, "the oldest dictation is the one in use")

        let (during, removedDuring) = insertingDictations(5, after: TimeInterval(cap), into: full, pinned: [busy.id])
        try expect(during.contains(busy), "a pinned entry survives inserts past the cap")
        try expect(
            removedDuring.map { $0.createdAt.timeIntervalSinceReferenceDate }.sorted() == [2, 3, 4, 5],
            "the others go exactly when they would have anyway"
        )
        try expect(unprotectedCount(during) == cap + 1, "the pinned entry is the only overflow")

        // The job ends; the next insert prunes it as usual.
        let (after, removedAfter) = insertingDictations(1, after: TimeInterval(cap + 5), into: during)
        try expect(removedAfter.map(\.id).contains(busy.id), "once released, the pinned entry is pruned")
        let (neverPinned, _) = insertingDictations(6, after: TimeInterval(cap), into: full)
        try expect(
            after.map(\.createdAt) == neverPinned.map(\.createdAt),
            "and the library matches one where it was never pinned"
        )

        let zero = RecordingHistoryPruner.prune(full, maxWithAudio: 0, maxTextOnly: 0, pinned: [busy.id])
        try expect(zero.kept == [busy], "a pinned entry is kept even with no room at all")
    }

    /// The verified defect: Clear All, a dictation landing inside the undo
    /// window, then Undo deleted the new dictation — Undo reserved room for the
    /// restored batch by pruning the visible list, which held only the new one.
    private static func undoAfterClearAllKeepsTheNewRecording() throws {
        let favorite = makeEntry(offset: 0, isFavorite: true)
        let conversation = makeEntry(offset: 0.5, source: .meeting)
        let (full, _) = insertingDictations(cap, after: 0, into: [favorite, conversation])
        try expect(unprotectedCount(full) == cap, "start at the cap")

        // Clear All: the whole library moves into the undo window.
        let pending = full
        var library: [RecordingHistoryEntry] = []

        // A dictation lands while the Undo toast is up.
        let fresh = makeEntry(offset: TimeInterval(cap + 1))
        let landed = inserting(fresh, into: library)
        try expect(landed.removed.isEmpty, "nothing to prune in an empty list")
        library = landed.kept

        // Undo.
        library = RecordingHistoryPruner.restoring(pending, into: library)
        try expect(library.contains(fresh), "Undo keeps the recording made during the window")
        try expect(library.first == fresh, "the new recording is the newest row")
        try expect(pending.allSatisfy(library.contains), "Undo brings back every cleared entry")
        try expect(library.count == pending.count + 1, "nothing is evicted by Undo")
        try expect(isNewestFirst(library), "restored entries interleave newest-first")

        // The next recording trims the overflow: oldest unprotected first,
        // never the recording made during the window, never a protected entry.
        let next = makeEntry(offset: TimeInterval(cap + 2))
        let outcome = inserting(next, into: library)
        try expect(
            outcome.removed.map { $0.createdAt.timeIntervalSinceReferenceDate } == [2, 1],
            "the next insert prunes the two oldest dictations"
        )
        for kept in [fresh, next, favorite, conversation] {
            try expect(outcome.kept.contains(kept), "new and protected recordings survive the trim")
        }
        try expect(unprotectedCount(outcome.kept) == cap, "back within the cap")
        try expect(isNewestFirst(outcome.kept), "the library stays newest-first")
    }

    /// Undo keeps its promise even for the oldest dictation at the cap, and the
    /// next insert then lands exactly where the cap would have without the
    /// deletion.
    private static func undoBringsBackEvenTheOldestEntry() throws {
        let (full, _) = insertingDictations(cap, after: 0, into: [])
        let oldest = full.last!

        // Delete the oldest; a dictation lands inside the window.
        var library = Array(full.dropLast())
        let fresh = makeEntry(offset: TimeInterval(cap + 1))
        let landed = inserting(fresh, into: library)
        try expect(landed.removed.isEmpty, "one below the cap, so nothing is pruned")
        library = RecordingHistoryPruner.restoring([oldest], into: landed.kept)
        try expect(library.contains(oldest), "Undo brings back the entry it promised")
        try expect(library.contains(fresh), "and keeps the one made during the window")

        let next = makeEntry(offset: TimeInterval(cap + 2))
        let afterUndo = inserting(next, into: library).kept
        let neverDeleted = inserting(next, into: inserting(fresh, into: full).kept).kept
        try expect(afterUndo == neverDeleted, "one insert later, the library matches a world without the deletion")
    }

    /// Review: Clear All parked a dictation's row mid-transcription; the take
    /// then filed a second row, and Undo brought the first back beside it.
    private static func clearAllSparesATakeStillTranscribing() throws {
        let transcribing = makeEntry(offset: 3, transcript: RecordingHistoryEntry.placeholderTranscript, status: failedStatus)
        let older = makeEntry(offset: 1)
        let old = makeEntry(offset: 2, isFavorite: true)
        let library = [transcribing, old, older]

        let cleared = RecordingHistoryPruner.clearingAll(library, sparing: [transcribing.id])
        try expect(cleared.kept == [transcribing], "the row being transcribed stays")
        try expect(cleared.removed == [old, older], "everything else goes to the undo window, in order")

        let starred = RecordingHistoryPruner.clearingAll(library, sparing: [transcribing.id], keepingFavorites: true)
        try expect(starred.kept == [transcribing, old] && starred.removed == [older], "a favorite stays too when asked to")

        let everything = RecordingHistoryPruner.clearingAll(library, sparing: [])
        try expect(everything.kept.isEmpty && everything.removed == library, "with nothing in flight, all of it goes")
    }

    /// Review: a take whose row sat in the undo window filed a second row, and
    /// Undo then restored the first beside it.
    private static func aTakeReclaimsItsRowFromTheUndoWindow() throws {
        let take = makeEntry(offset: 2, transcript: RecordingHistoryEntry.placeholderTranscript, status: failedStatus)
        let other = makeEntry(offset: 1)
        let fresh = makeEntry(offset: 3)
        let parked = [take, other]

        guard let reclaimed = RecordingHistoryPruner.reclaiming(take.id, from: parked, into: [fresh]) else {
            throw RecordingHistoryHarnessFailure(description: "a parked row can be reclaimed")
        }
        try expect(reclaimed.entries == [fresh, take], "the row is visible again, newest-first")
        try expect(reclaimed.parked == [other], "the rest of the batch stays in its window")
        try expect(
            Set((reclaimed.entries + reclaimed.parked).map(\.id)) == Set((parked + [fresh]).map(\.id)),
            "visible and parked together still hold what the index lists"
        )
        let undone = RecordingHistoryPruner.restoring(reclaimed.parked, into: reclaimed.entries)
        try expect(undone.filter { $0.id == take.id }.count == 1, "Undo afterwards can't bring the take back twice")

        try expect(
            RecordingHistoryPruner.reclaiming(fresh.id, from: parked, into: [fresh]) == nil,
            "a row not in the window isn't reclaimed"
        )
        let alone = RecordingHistoryPruner.reclaiming(take.id, from: [take], into: [])
        try expect(alone?.parked.isEmpty == true, "reclaiming a lone deletion empties the window")
    }

    private static func codableRoundTrips() throws {
        let entry = makeEntry(offset: 42, transcript: "round trip \u{1F600}")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode([entry])
        let decoded = try decoder.decode([RecordingHistoryEntry].self, from: data)
        try expect(decoded == [entry], "Codable round-trips with iso8601 dates")
    }

    private static func favoriteFieldRoundTrips() throws {
        let favorited = RecordingHistoryEntry(
            id: UUID(),
            createdAt: Date(timeIntervalSinceReferenceDate: 7),
            transcript: "starred",
            audioFileName: "x.wav",
            durationSeconds: 1.0,
            sampleRate: 16_000,
            modelId: nil,
            modelName: nil,
            source: .meeting,
            isFavorite: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let round = try decoder.decode([RecordingHistoryEntry].self, from: encoder.encode([favorited]))
        try expect(round.first?.isFavorited == true, "isFavorite=true round-trips")

        // An index written before favorites existed must decode as not-favorited.
        let legacy = """
        [{"id":"\(UUID().uuidString)","createdAt":"2026-01-01T00:00:00Z","transcript":"t","audioFileName":"a.wav","durationSeconds":1,"sampleRate":16000}]
        """
        let decoded = try decoder.decode([RecordingHistoryEntry].self, from: Data(legacy.utf8))
        try expect(decoded.first?.isFavorited == false, "missing isFavorite decodes as not favorited")
    }

    private static func alternatesRoundTripAndDefaultEmpty() throws {
        let entry = RecordingHistoryEntry(
            id: UUID(),
            createdAt: Date(timeIntervalSinceReferenceDate: 11),
            transcript: "active",
            audioFileName: "a.wav",
            durationSeconds: 1.0,
            sampleRate: 16_000,
            modelId: "gpt4o",
            modelName: "GPT-4o",
            source: .meeting,
            alternates: [TranscriptVariant(id: UUID(), text: "older", modelId: "parakeet", modelName: "Parakeet")]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let round = try decoder.decode([RecordingHistoryEntry].self, from: encoder.encode([entry])).first
        try expect(round == entry, "alternates round-trip through Codable")
        try expect(round?.transcriptVariants.count == 2, "active + one alternate = two variants")
        try expect(round?.transcriptVariants.first?.text == "active", "active variant is first")

        // A legacy index with no alternates key decodes as a single transcript.
        let legacy = """
        [{"id":"\(UUID().uuidString)","createdAt":"2026-01-01T00:00:00Z","transcript":"t","audioFileName":"a.wav","durationSeconds":1,"sampleRate":16000}]
        """
        let decoded = try decoder.decode([RecordingHistoryEntry].self, from: Data(legacy.utf8)).first
        try expect(decoded?.hasAlternateTranscripts == false, "missing alternates decodes as none")
        try expect(decoded?.transcriptVariants.count == 1, "legacy entry has exactly one transcript")
    }

    private static func regenerationKeepsPreviousTranscript() throws {
        let entry = makeEntry(offset: 5, transcript: "first")
        let altID = UUID()
        let after = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "second", modelId: "gpt4o", modelName: "GPT-4o", newAlternateID: altID
        )
        try expect(after.transcript == "second", "new transcript becomes active")
        try expect(after.modelName == "GPT-4o", "active model updated")
        try expect(after.alternates?.count == 1, "previous transcript preserved as one alternate")
        try expect(after.alternates?.first?.text == "first", "alternate carries the old text")
        try expect(after.alternates?.first?.id == altID, "alternate uses the supplied id")
        try expect(after.transcriptVariants.map(\.text) == ["second", "first"], "newest (active) first")
    }

    private static func removingActivePromotesNewestAlternate() throws {
        let entry = makeEntry(offset: 5, transcript: "first")
        let mid = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "second", modelId: "gpt4o", modelName: "GPT-4o", newAlternateID: UUID()
        )
        // Removing the active ("second") should promote "first" back to active.
        let after = TranscriptEditor.removing(variantID: mid.id, from: mid)
        try expect(after.transcript == "first", "newest alternate promoted to active")
        try expect(after.modelName == "Parakeet", "promoted model restored")
        try expect(after.hasAlternateTranscripts == false, "no alternates remain")
        try expect(after.id == entry.id, "entry identity (and audio) preserved")
    }

    private static func removingAlternateDropsItOnly() throws {
        let entry = makeEntry(offset: 5, transcript: "first")
        let mid = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "second", modelId: "gpt4o", modelName: "GPT-4o", newAlternateID: UUID()
        )
        let altID = mid.alternates![0].id
        let after = TranscriptEditor.removing(variantID: altID, from: mid)
        try expect(after.transcript == "second", "active is untouched when an alternate is removed")
        try expect(after.hasAlternateTranscripts == false, "the one alternate is gone")
    }

    private static func removingOnlyTranscriptIsNoOp() throws {
        let entry = makeEntry(offset: 5, transcript: "only")
        let after = TranscriptEditor.removing(variantID: entry.id, from: entry)
        try expect(after == entry, "can't remove the sole transcript")

        // An unknown variant id leaves the entry unchanged too.
        let mid = TranscriptEditor.addingRegeneration(
            to: entry, transcript: "second", modelId: nil, modelName: nil, newAlternateID: UUID()
        )
        try expect(TranscriptEditor.removing(variantID: UUID(), from: mid) == mid, "unknown id is a no-op")
    }

    private static func decodesIndexMissingOptionalModelFields() throws {
        // An index written before model metadata existed must still decode.
        let json = """
        [{
          "id": "\(UUID().uuidString)",
          "createdAt": "2026-01-01T00:00:00Z",
          "transcript": "legacy",
          "audioFileName": "legacy.wav",
          "durationSeconds": 2.5,
          "sampleRate": 16000
        }]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([RecordingHistoryEntry].self, from: Data(json.utf8))
        try expect(decoded.count == 1, "legacy entry decodes")
        try expect(decoded[0].modelId == nil && decoded[0].modelName == nil, "missing model fields decode to nil")
        try expect(decoded[0].transcript == "legacy", "other fields intact")
    }
}
