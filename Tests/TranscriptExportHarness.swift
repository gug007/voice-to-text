import Foundation

struct TranscriptExportHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw TranscriptExportHarnessFailure(
            description: "\(message):\n--- expected ---\n\(expected)\n--- got ---\n\(actual)"
        )
    }
}

private typealias Turn = TranscriptExport.Turn

private let utc = TimeZone(identifier: "UTC")!

/// 2026-11-26 10:02:15 UTC.
private let createdAt: Date = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 10, minute: 2, second: 15))!
}()

private func entry(
    transcript: String,
    source: RecordingHistoryEntry.Source = .meeting,
    speakerNames: [String: String]? = nil,
    summary: TranscriptSummary? = nil,
    actionItems: TranscriptActionItems? = nil,
    customInsights: [CustomInsight]? = nil,
    sourceFileName: String? = nil
) -> RecordingHistoryEntry {
    let id = UUID()
    return RecordingHistoryEntry(
        id: id,
        createdAt: createdAt,
        transcript: transcript,
        audioFileName: "\(id.uuidString).wav",
        durationSeconds: 1920,
        sampleRate: 16_000,
        modelId: "gpt-4o-transcribe-diarize",
        modelName: "GPT-4o Transcribe Diarize",
        source: source,
        speakerNames: speakerNames,
        summary: summary,
        actionItems: actionItems,
        customInsights: customInsights,
        sourceFileName: sourceFileName
    )
}

private let header = TranscriptExport.Header(
    source: .meeting,
    dateLine: "Thursday, 26 November 2026 at 10:02",
    duration: "32 min",
    model: "GPT-4o Transcribe Diarize · OpenAI"
)

@main
struct TranscriptExportHarness {
    static func main() throws {
        try unlabeledTranscriptIsOneTurn()
        try labelsBecomeNamedTurns()
        try sharedNamesMergeAdjacentTurns()
        try labelPrefixesDontCollide()
        try unlabeledLinesInsideADiarizedTranscriptStayApart()
        try speakersAreListedOnceInOrder()
        try conversationMarkdownCarriesEverything()
        try dictationMarkdownIsJustTheFacts()
        try staleInsightsSaySo()
        try plainTextIsJustTheWords()
        try fileNames()
        try importedFilesNameTheirDocuments()
        try checklistShape()
        try formats()
        try batchesKeepWhatQualifiesInOrder()
        try combinedDocumentsKeepTheirHeadings()
        try namesNeverOverwrite()
        try resultsSayWhatWasLeftOut()
        print("TranscriptExportHarness: all checks passed")
    }

    // MARK: - Turns

    private static func unlabeledTranscriptIsOneTurn() throws {
        try expect(
            TranscriptExport.turns(in: "  Draft a reply.\nThen send it. \n", speakerNames: [:]),
            [Turn(speaker: nil, text: "Draft a reply.\nThen send it.")],
            "a dictation is one unlabeled turn, its own newlines kept"
        )
        try expect(TranscriptExport.turns(in: " \n ", speakerNames: [:]), [], "nothing said is no turns")

        let paragraphs = "Draft a reply. Then send it.\n\nNext, the budget."
        let turns = TranscriptExport.turns(of: entry(transcript: paragraphs))
        try expect(TranscriptExport.plainText(turns), paragraphs + "\n", "a conversation's paragraphs are kept in the text file")
        let markdown = TranscriptExport.markdown(entry(transcript: paragraphs), header: header, turns: turns)
        try expect(markdown.hasSuffix("## Transcript\n\n" + paragraphs + "\n"), true, "and in the Markdown")
    }

    private static func labelsBecomeNamedTurns() throws {
        let transcript = "Speaker 1: Let's start.\nSpeaker 2: Sure.\nSpeaker 1: Numbers first."
        try expect(
            TranscriptExport.turns(in: transcript, speakerNames: ["Speaker 1": " Ana ", "Speaker 2": "   "]),
            [
                Turn(speaker: "Ana", text: "Let's start."),
                Turn(speaker: "Speaker 2", text: "Sure."),
                Turn(speaker: "Ana", text: "Numbers first."),
            ],
            "names are trimmed; a blank name falls back to the label"
        )
    }

    private static func sharedNamesMergeAdjacentTurns() throws {
        let transcript = "Speaker 1: Hi.\nSpeaker 2: Same person.\nSpeaker 3: Someone else."
        try expect(
            TranscriptExport.turns(in: transcript, speakerNames: ["Speaker 1": "Ana", "Speaker 2": "Ana"]),
            [
                Turn(speaker: "Ana", text: "Hi. Same person."),
                Turn(speaker: "Speaker 3", text: "Someone else."),
            ],
            "two labels given one name read as one speaker, as on screen"
        )
        let entry = entry(transcript: transcript, speakerNames: ["Speaker 1": "Ana", "Speaker 2": "Ana"])
        try expect(
            TranscriptExport.plainText(TranscriptExport.turns(of: entry)),
            entry.displayTranscript
                .replacingOccurrences(of: "\n", with: "\n\n") + "\n",
            "the exported words are Copy Transcript's, a paragraph per turn"
        )
    }

    private static func labelPrefixesDontCollide() throws {
        let transcript = (1...12).map { "Speaker \($0): line \($0)" }.joined(separator: "\n")
        let turns = TranscriptExport.turns(in: transcript, speakerNames: ["Speaker 1": "One", "Speaker 12": "Twelve"])
        try expect(turns.count, 12, "every speaker keeps their turn")
        try expect(turns[0], Turn(speaker: "One", text: "line 1"), "Speaker 1 is named")
        try expect(turns[11], Turn(speaker: "Twelve", text: "line 12"), "Speaker 12 is not read as Speaker 1")
        try expect(turns[9], Turn(speaker: "Speaker 10", text: "line 10"), "Speaker 10 keeps its label")
    }

    private static func unlabeledLinesInsideADiarizedTranscriptStayApart() throws {
        let transcript = "Speaker 1: Hello.\n\nMusic plays.\nSpeaker 2 said something.\nSpeaker 2: Hi."
        try expect(
            TranscriptExport.turns(in: transcript, speakerNames: [:]),
            [
                Turn(speaker: "Speaker 1", text: "Hello."),
                Turn(speaker: nil, text: "Music plays."),
                Turn(speaker: nil, text: "Speaker 2 said something."),
                Turn(speaker: "Speaker 2", text: "Hi."),
            ],
            "blank lines drop; unlabeled lines and mid-sentence mentions stay their own turns"
        )
    }

    private static func speakersAreListedOnceInOrder() throws {
        let turns = [
            Turn(speaker: "Ben", text: "a"),
            Turn(speaker: nil, text: "b"),
            Turn(speaker: "Ana", text: "c"),
            Turn(speaker: "Ben", text: "d"),
        ]
        try expect(TranscriptExport.speakers(in: turns), ["Ben", "Ana"], "first appearance, no repeats")
    }

    // MARK: - Markdown

    private static func conversationMarkdownCarriesEverything() throws {
        let transcript = "Speaker 1: Let's start with the onboarding numbers.\nSpeaker 2: Crash rate is down.\nSpeaker 3: Ship it."
        let digest = TranscriptDigest.of(transcript)
        let generated = Date(timeIntervalSince1970: 1_800_000_000)
        let recording = entry(
            transcript: transcript,
            speakerNames: ["Speaker 1": "Ana", "Speaker 2": "Ben", "Speaker 3": "Chloe"],
            summary: TranscriptSummary(
                text: "Keep the beta flag on until Friday; ship the new copy.\n",
                generatedAt: generated,
                modelId: "gpt-5-mini",
                sourceDigest: digest
            ),
            actionItems: TranscriptActionItems(
                items: [
                    ActionItem(text: "Check crash numbers", owner: "Ana", due: "Thu"),
                    ActionItem(text: "Draft the release notes", owner: "Ben", isDone: true),
                    ActionItem(text: "Book the room"),
                ],
                generatedAt: generated,
                modelId: "gpt-5-mini",
                sourceDigest: digest
            ),
            customInsights: [
                CustomInsight(
                    title: "Risks",
                    instruction: "List the risks",
                    text: "- The beta flag hides a crash.",
                    generatedAt: generated,
                    modelId: "gpt-5-mini",
                    sourceDigest: digest
                ),
                CustomInsight(
                    title: "Empty",
                    instruction: "Say nothing",
                    text: "  ",
                    generatedAt: generated,
                    modelId: "gpt-5-mini",
                    sourceDigest: digest
                ),
            ]
        )
        let expected = """
        # Conversation · Thursday, 26 November 2026 at 10:02

        - Duration: 32 min
        - Model: GPT-4o Transcribe Diarize · OpenAI
        - Speakers: Ana, Ben, Chloe

        ## Summary

        Keep the beta flag on until Friday; ship the new copy.

        ## Action Items

        - [ ] Check crash numbers — Ana (Thu)
        - [x] Draft the release notes — Ben
        - [ ] Book the room

        ## Risks

        - The beta flag hides a crash.

        ## Transcript

        **Ana:** Let's start with the onboarding numbers.

        **Ben:** Crash rate is down.

        **Chloe:** Ship it.

        """
        try expect(
            TranscriptExport.markdown(recording, header: header, turns: TranscriptExport.turns(of: recording)),
            expected,
            "a conversation exports title, facts, insights in tab order, then named turns"
        )
    }

    private static func dictationMarkdownIsJustTheFacts() throws {
        let recording = entry(transcript: "Move the retry logic into the upload client.", source: .dictation)
        let dictationHeader = TranscriptExport.Header(
            source: .dictation,
            dateLine: "Thursday, 26 November 2026 at 10:02",
            duration: "7 sec",
            model: nil
        )
        try expect(
            TranscriptExport.markdown(recording, header: dictationHeader, turns: TranscriptExport.turns(of: recording)),
            """
            # Dictation · Thursday, 26 November 2026 at 10:02

            - Duration: 7 sec

            ## Transcript

            Move the retry logic into the upload client.

            """,
            "no speakers, no model it never named, no empty insight sections"
        )
    }

    private static func staleInsightsSaySo() throws {
        let recording = entry(
            transcript: "Speaker 1: Current words.\nSpeaker 2: Yes.",
            summary: TranscriptSummary(
                text: "About the old words.",
                generatedAt: Date(timeIntervalSince1970: 0),
                modelId: nil,
                sourceDigest: TranscriptDigest.of("an earlier transcript")
            )
        )
        let markdown = TranscriptExport.markdown(recording, header: header, turns: TranscriptExport.turns(of: recording))
        try expect(
            markdown.contains("## Summary\n\n\(TranscriptExport.staleNote)\n\nAbout the old words."),
            true,
            "a summary of an earlier transcript carries the stale banner's sentence"
        )
    }

    // MARK: - Plain text

    private static func plainTextIsJustTheWords() throws {
        try expect(
            TranscriptExport.plainText([Turn(speaker: nil, text: "Just a dictation.")]),
            "Just a dictation.\n",
            "a dictation is its text and a final newline"
        )
        try expect(
            TranscriptExport.plainText([Turn(speaker: "Ana", text: "Hi."), Turn(speaker: "Ben", text: "Hello.")]),
            "Ana: Hi.\n\nBen: Hello.\n",
            "a conversation is one named paragraph per turn"
        )
        try expect(TranscriptExport.plainText([]), "", "nothing to say writes nothing")
    }

    // MARK: - File names

    private static func fileNames() throws {
        try expect(
            TranscriptExport.fileName(source: .meeting, createdAt: createdAt, fileExtension: "md", timeZone: utc),
            "Conversation 2026-11-26 at 10.02.15.md",
            "date and time, sortable, no colon or slash"
        )
        try expect(
            TranscriptExport.fileName(source: .dictation, createdAt: createdAt, fileExtension: "wav", timeZone: utc),
            "Dictation 2026-11-26 at 10.02.15.wav",
            "a dictation says so"
        )
        try expect(
            TranscriptExport.fileName(
                source: .meeting,
                createdAt: createdAt,
                fileExtension: "txt",
                timeZone: TimeZone(identifier: "Asia/Tokyo")!
            ),
            "Conversation 2026-11-26 at 19.02.15.txt",
            "in the user's own time zone"
        )
        let name = TranscriptExport.fileName(source: .meeting, createdAt: createdAt, fileExtension: "txt")
        try expect(name.contains(":") || name.contains("/"), false, "filesystem-safe in any time zone")
    }

    private static func importedFilesNameTheirDocuments() throws {
        func title(_ fileName: String) -> String? { entry(transcript: "Hi.", sourceFileName: fileName).sourceTitle }
        let imported = entry(transcript: "Hi.", sourceFileName: "interview-anna.m4a")
        try expect(
            TranscriptExport.Format.allCases.map { TranscriptExport.documentName(for: imported, as: $0, timeZone: utc) },
            ["interview-anna.md", "interview-anna.txt"],
            "a document takes the file's name, without its extension"
        )
        try expect(
            TranscriptExport.documentName(for: entry(transcript: "Hi."), as: .markdown, timeZone: utc),
            "Conversation 2026-11-26 at 10.02.15.md",
            "a recording made here keeps the dated name"
        )
        try expect(
            TranscriptExport.markdown(imported, header: header, turns: []).hasPrefix(
                "# interview-anna · Thursday, 26 November 2026 at 10:02\n"
            ),
            true,
            "the heading names the file too"
        )

        try expect(title("Talk v1.2.mp3"), "Talk v1.2", "only the extension goes")
        try expect(title("..hidden.wav"), "hidden", "never a hidden file")
        try expect(title(""), nil, "an empty name is no name")
        try expect(ImportedFileName.sanitized("a/b:c\nd"), "a-b-c-d", "nothing a file name can't hold")
        try expect(ImportedFileName.sanitized("  "), nil, "nor is a blank one")
        let long = title(String(repeating: "\u{0444}", count: 120) + ".m4a") ?? ""
        try expect(long.utf8.count, ImportedFileName.maxBytes, "a long name leaves room for its extension")

        var taken: Set<String> = []
        let names = [imported, imported].map {
            TranscriptExport.availableName(TranscriptExport.documentName(for: $0, as: .markdown), taken: &taken)
        }
        try expect(names, ["interview-anna.md", "interview-anna 2.md"], "a file transcribed twice exports twice")
    }

    // MARK: - Checklist and formats

    private static func checklistShape() throws {
        try expect(
            InsightClipboard.markdownChecklist([
                ActionItem(text: "Ship", owner: "Ana", due: "Friday", isDone: true),
                ActionItem(text: "Review", owner: "", due: ""),
            ]),
            "- [x] Ship — Ana (Friday)\n- [ ] Review",
            "copy and export share one checklist shape; empty owner and due are left out"
        )
    }

    // MARK: - Several recordings

    private static func row(
        _ transcript: String,
        minutesLater: Double,
        status: RecordingHistoryEntry.Status? = nil,
        video: String? = nil
    ) -> RecordingHistoryEntry {
        let id = UUID()
        return RecordingHistoryEntry(
            id: id, createdAt: createdAt.addingTimeInterval(minutesLater * 60), transcript: transcript,
            audioFileName: "\(id.uuidString).wav", durationSeconds: 5, sampleRate: 16_000,
            modelId: nil, modelName: nil, status: status, videoFileName: video
        )
    }

    private static func batchesKeepWhatQualifiesInOrder() throws {
        let waiting = row(RecordingHistoryEntry.placeholderTranscript, minutesLater: 9, status: .savedForLater)
        let list = [waiting, row("late", minutesLater: 5, video: "v.mp4"), row("early", minutesLater: 1), row("twin", minutesLater: 1)]
        func names(_ kind: TranscriptExport.BatchKind) -> [String] {
            TranscriptExport.batch(list, as: kind, hasAudio: { $0.transcript != "twin" }).map(\.transcript)
        }
        try expect(names(.oneMarkdown), ["early", "twin", "late"], "one document reads oldest first, without what has no transcript")
        try expect(names(.markdownFiles), ["late", "early", "twin"], "a file each follows the list")
        try expect(names(.audio), [RecordingHistoryEntry.placeholderTranscript, "late", "early"], "only what still has its audio")
        try expect(names(.screenVideo), ["late"], "only what was filmed has a video")
    }

    private static func combinedDocumentsKeepTheirHeadings() throws {
        let first = TranscriptExport.markdown(entry(transcript: "One."), header: header, turns: [Turn(speaker: "Ana", text: "One.")])
        let second = TranscriptExport.markdown(entry(transcript: "Two."), header: header, turns: [Turn(speaker: nil, text: "Two.")])
        try expect(TranscriptExport.combined([first, second]), first + "\n---\n\n" + second, "whole documents, a rule between them")
        try expect(TranscriptExport.combined([first]), first, "one recording is its own document")
        try expect(
            TranscriptExport.combinedFileName(exportedAt: createdAt, timeZone: utc),
            "Recordings 2026-11-26 at 10.02.15.md",
            "the combined file is dated when it was exported"
        )
    }

    private static func namesNeverOverwrite() throws {
        var taken: Set<String> = ["dictation a.md", "dictation b 2.md"]
        func next(_ name: String) -> String { TranscriptExport.availableName(name, taken: &taken) }
        try expect(next("Dictation a.md"), "Dictation a 2.md", "a file already in the folder, whatever its case")
        try expect(next("Dictation a.md"), "Dictation a 3.md", "and the one just given out")
        try expect(next("Dictation b.md"), "Dictation b.md", "a free name is kept")
        try expect(next("Dictation b.md"), "Dictation b 3.md", "a taken number is passed over")
        try expect(next("Dictation 2026-11-26 at 10.02.15.wav"), "Dictation 2026-11-26 at 10.02.15.wav", "dots in the time aren't the extension")
        try expect(next("Dictation 2026-11-26 at 10.02.15.wav"), "Dictation 2026-11-26 at 10.02.15 2.wav", "the number goes before the extension")
    }

    private static func resultsSayWhatWasLeftOut() throws {
        func message(
            _ kind: TranscriptExport.BatchKind = .markdownFiles,
            of selected: Int, exported: Int, skipped: Int = 0, failed: Int = 0, stopped: Bool = false
        ) -> String {
            TranscriptExport.BatchResult(
                kind: kind, selected: selected, skipped: skipped, exported: exported, failed: failed, wasStopped: stopped
            ).message
        }
        try expect(message(of: 1, exported: 1), "Exported 1 recording.", "one")
        try expect(message(of: 10, exported: 10), "Exported 10 recordings.", "all")
        try expect(message(of: 10, exported: 9, skipped: 1), "Exported 9 of 10. 1 has no transcript yet.", "one left out")
        try expect(message(.screenVideo, of: 5, exported: 2, skipped: 3), "Exported 2 of 5. 3 have no screen video.", "no video")
        try expect(message(.audio, of: 5, exported: 4, skipped: 1), "Exported 4 of 5. 1 has no audio.", "no audio")
        try expect(message(.audio, of: 3, exported: 2, failed: 1), "Exported 2 of 3. 1 couldn't be saved.", "one failed")
        try expect(message(.audio, of: 8, exported: 3, stopped: true), "Stopped. Exported 3 of 8.", "stopped")
    }

    private static func formats() throws {
        try expect(
            TranscriptExport.Format.allCases.map(\.fileExtension),
            ["md", "txt"],
            "extensions"
        )
        try expect(
            TranscriptExport.Format.allCases.map(\.menuTitle),
            ["Markdown (.md)…", "Plain Text (.txt)…"],
            "menu titles"
        )
    }
}
