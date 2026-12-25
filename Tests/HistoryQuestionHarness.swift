import Foundation

struct HistoryQuestionHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw HistoryQuestionHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private func expectTrue(_ condition: Bool, _ message: String) throws {
    if !condition { throw HistoryQuestionHarnessFailure(description: message) }
}

/// No network anywhere: this drives only the pure selection, prompt and
/// citation code.
@main
struct HistoryQuestionHarness {
    static let utc = TimeZone(identifier: "UTC")!
    static let base = Date(timeIntervalSince1970: 1_796_000_000)

    static func entry(
        _ transcript: String,
        daysAgo: Double = 0,
        source: RecordingHistoryEntry.Source? = .meeting,
        speakerNames: [String: String]? = nil,
        summary: String? = nil,
        actionItems: [String] = [],
        status: RecordingHistoryEntry.Status? = nil
    ) -> RecordingHistoryEntry {
        RecordingHistoryEntry(
            id: UUID(),
            createdAt: base.addingTimeInterval(-daysAgo * 86_400),
            transcript: transcript,
            audioFileName: "a.wav",
            durationSeconds: 60,
            sampleRate: 16_000,
            modelId: nil,
            modelName: nil,
            source: source,
            speakerNames: speakerNames,
            summary: summary.map { TranscriptSummary(text: $0, generatedAt: base, modelId: nil, sourceDigest: "d") },
            actionItems: actionItems.isEmpty ? nil : TranscriptActionItems(
                items: actionItems.map { ActionItem(id: UUID(), text: $0, owner: "Kara", isDone: false) },
                generatedAt: base,
                modelId: nil,
                sourceDigest: "d"
            ),
            status: status
        )
    }

    static func main() throws {
        try questionsLoseTheirStopWords()
        try stemsMatchRelatedWords()
        try onlyAQuestionIsCalledOne()
        try transcriptsAreCutIntoParagraphs()
        try recordingsQuoteTheirInsightsAndNamedSpeakers()
        try untranscribedRecordingsAreNeverQuoted()
        try theBestPassagesAreChosenAcrossRecordings()
        try excerptsAreCapped()
        try nothingMatchesNothingIsSent()
        try theRequestCarriesOnlyTheExcerpts()
        try citationsAreReadBack()
        try strayCitationsStayText()
        print("HistoryQuestionHarness: all checks passed")
    }

    private static func questionsLoseTheirStopWords() throws {
        try expect(
            HistoryQuestion.terms(in: "When did we decide to make the invite step skippable?"),
            ["decide", "make", "invite", "step", "skippable"],
            "stop words and punctuation go"
        )
        try expect(HistoryQuestion.terms(in: "Café café CAFE in 2026"), ["cafe", "2026"], "accents and case fold; duplicates go")
        try expect(HistoryQuestion.terms(in: "what is it?"), [], "a question of only stop words has no terms")
    }

    private static func onlyAQuestionIsCalledOne() throws {
        for words in ["what did we decide on refunds", "refunds?", "なぜ？"] {
            try expect(HistoryQuestion.offerTitle(for: words), "Ask This Question", words)
        }
        for words in ["refunds", "Kara budget", " refunds "] {
            try expect(HistoryQuestion.offerTitle(for: words), "Ask About This", words)
        }
    }

    private static func stemsMatchRelatedWords() throws {
        try expectTrue(HistoryQuestion.word("decided", matches: "decide"), "decide finds decided")
        try expectTrue(HistoryQuestion.word("decision", matches: "decide"), "decide finds decision")
        try expectTrue(HistoryQuestion.word("invitation", matches: "invite"), "invite finds invitation")
        try expectTrue(HistoryQuestion.word("steps", matches: "step"), "step finds steps")
        try expectTrue(!HistoryQuestion.word("skip", matches: "skippable"), "a long term needs most of itself")
        try expectTrue(!HistoryQuestion.word("ui", matches: "u"), "a one-letter term matches only itself")
        try expectTrue(!HistoryQuestion.word("api", matches: "ap"), "two-letter terms match exactly")
    }

    private static func transcriptsAreCutIntoParagraphs() throws {
        try expect(
            HistoryQuestion.paragraphs(of: "Speaker 1: Hi.\n\nSpeaker 2: Hello there."),
            ["Speaker 1: Hi.", "Speaker 2: Hello there."],
            "one passage per line, blank lines dropped"
        )
        let sentence = String(repeating: "word ", count: 30).trimmingCharacters(in: .whitespaces) + "."
        let long = Array(repeating: sentence, count: 6).joined(separator: " ")
        let pieces = HistoryQuestion.paragraphs(of: long, maxCharacters: 400)
        try expectTrue(pieces.count > 1, "a long paragraph is split")
        try expectTrue(pieces.allSatisfy { $0.count <= 400 }, "no piece is over the limit")
        try expectTrue(pieces.allSatisfy { $0.hasSuffix(".") }, "splits fall between sentences")
        let runOn = String(repeating: "abc ", count: 300)
        let cut = HistoryQuestion.paragraphs(of: runOn, maxCharacters: 400)
        try expectTrue(cut.allSatisfy { $0.count <= 400 && !$0.hasPrefix(" ") }, "a run-on sentence is cut between words")
        try expect(cut.joined(separator: " ").split(separator: " ").count, 300, "and loses no word")
    }

    private static func recordingsQuoteTheirInsightsAndNamedSpeakers() throws {
        let meeting = entry(
            "Speaker 1: Let's ship it.\nSpeaker 2: Agreed.",
            speakerNames: ["Speaker 1": "Kara"],
            summary: "They agreed to ship.",
            actionItems: ["Ship the build"]
        )
        let recording = try unwrap(HistoryQuestion.recording(from: meeting), "a transcribed recording")
        try expect(
            recording.passages.map(\.origin),
            ["Transcript", "Transcript", "Summary", "Action items"],
            "transcript lines, then the insights"
        )
        try expect(recording.passages[0].text, "Kara: Let's ship it.", "the names the user gave are used")
        try expect(recording.passages[3].text, "- Ship the build (Kara)", "action items with their owner")
        try expect(recording.kind, "Conversation", "the kind is named")
    }

    private static func untranscribedRecordingsAreNeverQuoted() throws {
        let failed = entry(
            RecordingHistoryEntry.placeholderTranscript,
            status: .init(kind: .failed, message: "Offline.")
        )
        try expect(HistoryQuestion.recording(from: failed), nil, "a placeholder is not quoted")
    }

    private static func theBestPassagesAreChosenAcrossRecordings() throws {
        let first = entry("Speaker 1: The invite step should be skippable, we decided.\nSpeaker 2: Lunch?", daysAgo: 10)
        let second = entry("Speaker 1: Skippable invite step is done.", daysAgo: 2)
        let unrelated = entry("We talked about the budget.", daysAgo: 1)
        let recordings = [unrelated, second, first].compactMap(HistoryQuestion.recording(from:))
        let excerpts = HistoryQuestion.excerpts(for: "When did we decide to make the invite step skippable?", in: recordings)
        try expect(excerpts.map(\.number), [1, 2], "numbered from 1")
        try expect(
            excerpts.map(\.text),
            ["Speaker 1: The invite step should be skippable, we decided.", "Speaker 1: Skippable invite step is done."],
            "the passage matching most of the question first; unmatched passages and recordings are left out"
        )
        try expect(excerpts[0].recordingID, recordings[2].id, "each excerpt knows its recording")
    }

    private static func excerptsAreCapped() throws {
        let busy = entry((1...6).map { "Speaker 1: budget line \($0)" }.joined(separator: "\n"), daysAgo: 1)
        let others = (0..<8).map { entry("The budget again, take \($0).", daysAgo: Double(2 + $0)) }
        let recordings = ([busy] + others).compactMap(HistoryQuestion.recording(from:))
        let excerpts = HistoryQuestion.excerpts(for: "budget", in: recordings)
        try expect(excerpts.count, HistoryQuestion.maxExcerpts, "never more than the cap in all")
        try expect(
            excerpts.filter { $0.recordingID == recordings[0].id }.count,
            HistoryQuestion.maxExcerptsPerRecording,
            "never more than the per-recording cap from one"
        )
        try expectTrue(excerpts.allSatisfy { $0.text.count <= HistoryQuestion.maxExcerptCharacters }, "each one short")
    }

    private static func nothingMatchesNothingIsSent() throws {
        let recordings = [entry("We talked about the budget.")].compactMap(HistoryQuestion.recording(from:))
        try expect(HistoryQuestion.excerpts(for: "invite step", in: recordings), [], "no match, no excerpts")
        try expect(HistoryQuestion.excerpts(for: "what was it?", in: recordings), [], "no terms, no excerpts")
    }

    private static func theRequestCarriesOnlyTheExcerpts() throws {
        let secret = "This sentence is never sent."
        let meeting = entry("Speaker 1: The invite step is skippable now.\nSpeaker 2: \(secret)")
        let recordings = [meeting].compactMap(HistoryQuestion.recording(from:))
        let excerpts = HistoryQuestion.excerpts(for: "invite step", in: recordings)
        let body = try HistoryQuestion.makeBody(question: "invite step?", excerpts: excerpts, modelId: "test-model", timeZone: utc)
        let json = try unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any], "a JSON object")
        try expect(json["model"] as? String, "test-model", "the model the caller names")
        let messages = try unwrap(json["messages"] as? [[String: String]], "messages")
        try expect(messages.map { $0["role"] ?? "" }, ["system", "user"], "a system and a user message")
        let user = messages[1]["content"] ?? ""
        try expectTrue(user.hasPrefix("Question: invite step?"), "the question leads")
        try expectTrue(user.contains("[1] Conversation · "), "each excerpt is numbered and labelled")
        try expectTrue(user.contains("· Transcript\nSpeaker 1: The invite step is skippable now."), "with its text")
        try expectTrue(!user.contains(secret), "a passage that didn't match is not sent")
        try expectTrue(messages[0]["content"]?.contains("[2]") == true, "the model is told how to cite")
    }

    private static func citationsAreReadBack() throws {
        let answer = HistoryQuestion.parseAnswer("You decided on 3 Dec [1]. It shipped later [2][3], see also [1, 3].", excerptCount: 3)
        try expect(
            answer.parts,
            [
                .text("You decided on 3 Dec "), .citation(1), .text(". It shipped later "), .citation(2), .citation(3),
                .text(", see also "), .citation(1), .citation(3), .text("."),
            ],
            "single, adjacent and listed citations"
        )
        try expect(answer.citedNumbers, [1, 2, 3], "each cited excerpt once, in order")
        try expect(HistoryQuestion.parseAnswer("Both [1–3].", excerptCount: 3).citedNumbers, [1, 2, 3], "a range")
        try expect(
            answer.plainText,
            "You decided on 3 Dec [1]. It shipped later [2][3], see also [1][3].",
            "written back as plain text"
        )
    }

    private static func strayCitationsStayText() throws {
        let answer = HistoryQuestion.parseAnswer("Not here [9], nor [0], nor [a], nor [1, 7]. [2]", excerptCount: 2)
        try expect(answer.citedNumbers, [2], "only numbers that were sent are citations")
        try expect(answer.parts.first, .text("Not here [9], nor [0], nor [a], nor [1, 7]. "), "the rest stays as written")
        try expect(HistoryQuestion.parseAnswer("  \n", excerptCount: 2).parts, [], "an empty reply has no parts")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw HistoryQuestionHarnessFailure(description: "expected \(what)") }
        return value
    }
}
