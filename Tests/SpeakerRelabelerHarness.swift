import Foundation

struct SpeakerRelabelerHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw SpeakerRelabelerHarnessFailure(description: message)
    }
}

@main
struct SpeakerRelabelerHarness {
    static func main() throws {
        try labelsExtractedInOrderAndDeduped()
        try midSentenceMentionIsNotALabel()
        try unlabeledTranscriptHasNoLabels()
        try renameSingleLabel()
        try sameNameMergesAdjacentTurns()
        try unmappedLabelsUntouched()
        try emptyAndWhitespaceNamesIgnored()
        try unlabeledTranscriptReturnedIdentical()
        try anEmptyLineSetsTurnsApartOnScreen()
        try theLayoutAddsNothingButEmptyLines()
        try eachSpeakerIsQuotedOnce()
        print("Speaker relabeler harness passed")
    }

    private static func labelsExtractedInOrderAndDeduped() throws {
        let transcript = "Speaker 2: hi\nSpeaker 1: hello\nSpeaker 2: again"
        let labels = SpeakerRelabeler.speakerLabels(in: transcript)
        try expect(labels == ["Speaker 2", "Speaker 1"], "labels are first-appearance order, deduped")
    }

    private static func midSentenceMentionIsNotALabel() throws {
        // "Speaker 2" only appears inside the text, never as a line prefix.
        let transcript = "Speaker 1: I think Speaker 2 already left the room"
        let labels = SpeakerRelabeler.speakerLabels(in: transcript)
        try expect(labels == ["Speaker 1"], "a mid-sentence 'Speaker 2' is not counted as a label")
    }

    private static func unlabeledTranscriptHasNoLabels() throws {
        let labels = SpeakerRelabeler.speakerLabels(in: "just some plain dictation text")
        try expect(labels == [], "an unlabeled transcript yields no labels")
    }

    private static func renameSingleLabel() throws {
        let transcript = "Speaker 1: hello\nSpeaker 2: hi there"
        let out = SpeakerRelabeler.apply(names: ["Speaker 1": "Kara"], to: transcript)
        try expect(out == "Kara: hello\nSpeaker 2: hi there", "mapped label renamed; unmapped label kept")
    }

    private static func sameNameMergesAdjacentTurns() throws {
        // Two labels mapped to one name make adjacent turns merge with a space.
        let transcript = "Speaker 1: hello\nSpeaker 2: there\nSpeaker 1: bye"
        let out = SpeakerRelabeler.apply(
            names: ["Speaker 1": "Kara", "Speaker 2": "Kara"], to: transcript
        )
        try expect(out == "Kara: hello there bye", "same name merges every adjacent turn into one line")
    }

    private static func unmappedLabelsUntouched() throws {
        let transcript = "Speaker 1: a\nSpeaker 2: b\nSpeaker 3: c"
        let out = SpeakerRelabeler.apply(names: ["Speaker 2": "Bo"], to: transcript)
        try expect(
            out == "Speaker 1: a\nBo: b\nSpeaker 3: c",
            "only the mapped label changes; neighbors keep canonical labels and stay separate"
        )
    }

    private static func emptyAndWhitespaceNamesIgnored() throws {
        let transcript = "Speaker 1: a\nSpeaker 2: b"
        // Empty map returns input unchanged.
        try expect(
            SpeakerRelabeler.apply(names: [:], to: transcript) == transcript,
            "empty map returns the input unchanged"
        )
        // Whitespace-only names are treated as absent → nothing renamed.
        try expect(
            SpeakerRelabeler.apply(names: ["Speaker 1": "   "], to: transcript) == transcript,
            "whitespace-only name is treated as absent"
        )
        // A real name is trimmed.
        try expect(
            SpeakerRelabeler.apply(names: ["Speaker 1": "  Kara  "], to: transcript)
                == "Kara: a\nSpeaker 2: b",
            "mapped names are trimmed"
        )
    }

    private static func unlabeledTranscriptReturnedIdentical() throws {
        let transcript = "just some plain dictation text"
        let out = SpeakerRelabeler.apply(names: ["Speaker 1": "Kara"], to: transcript)
        try expect(out == transcript, "an unlabeled transcript is returned identical")
    }

    private static func layout(_ transcript: String, _ names: [String: String] = [:]) -> (text: String, names: [String]) {
        let layout = SpeakerRelabeler.layout(of: transcript, names: names)
        return (layout.text, layout.names.map { String(layout.text[$0]) })
    }

    private static func anEmptyLineSetsTurnsApartOnScreen() throws {
        let transcript = "Speaker 1: Hi, Speaker 2: is that you?\nSpeaker 2: Yes.\nSpeaker 1: Good."
        let plain = layout(transcript)
        try expect(
            plain.text == "Speaker 1: Hi, Speaker 2: is that you?\n\nSpeaker 2: Yes.\n\nSpeaker 1: Good.",
            "one empty line between turns: \(plain.text)"
        )
        try expect(plain.names == ["Speaker 1:", "Speaker 2:", "Speaker 1:"], "each turn's label is marked, a mention isn't")

        let named = layout(transcript, ["Speaker 1": "Zoë 🎧", "Speaker 2": "Tomás"])
        try expect(named.names == ["Zoë 🎧:", "Tomás:", "Zoë 🎧:"], "so are names, whatever they are written in: \(named.names)")

        let merged = layout(transcript, ["Speaker 1": "Kara", "Speaker 2": "Kara"])
        try expect(merged.text == "Kara: Hi, Speaker 2: is that you? Yes. Good.", "speakers given one name are still one turn")
        try expect(merged.names == ["Kara:"], "with one name")
    }

    private static func theLayoutAddsNothingButEmptyLines() throws {
        let unlabeled = "First paragraph.\n\nSecond one.\nIts next line."
        try expect(layout(unlabeled, ["Speaker 1": "Kara"]) == (unlabeled, []), "without labels it is the transcript")

        let spaced = "Speaker 1: One.\n\nSpeaker 2: Two."
        try expect(layout(spaced).text == spaced, "turns already apart aren't moved further")
        try expect(layout("Speaker 1: One.\nmore of it\nSpeaker 2: Two.").text == "Speaker 1: One.\nmore of it\n\nSpeaker 2: Two.",
                   "a turn's own lines stay together")
        try expect(layout("").text.isEmpty, "nothing stays nothing")

        for names in [[:], ["Speaker 1": "Kara"], ["Speaker 1": "Kara", "Speaker 2": "Kara"]] {
            let transcript = "Speaker 1: a b\nSpeaker 2: c\nSpeaker 3: d\nSpeaker 1: e"
            let copied = SpeakerRelabeler.apply(names: names, to: transcript)
            try expect(layout(transcript, names).text.replacingOccurrences(of: "\n\n", with: "\n") == copied,
                       "the words are the ones copied")
        }
    }

    private static func eachSpeakerIsQuotedOnce() throws {
        let quotes = SpeakerRelabeler.quotes(in: [
            "Speaker 1: Morning. Are we still on the fourteenth? I hope so.",
            "Speaker 2: Yes. Yes, sure.",
            "Speaker 1: The printer needs the files a week before that.",
            "Speaker 3: 我们下周四下午三点再开会讨论这个问题。",
            "Speaker 2: Right.",
            "Speaker 4: ",
            "and a line nobody is credited with for the record",
        ].joined(separator: "\n"))
        try expect(quotes["Speaker 1"] == "Are we still on the fourteenth?", "the first sentence of six words: \(quotes)")
        try expect(quotes["Speaker 2"] == "Yes, sure.", "the longest from one who never says as many")
        try expect(quotes["Speaker 3"] == "我们下周四下午三点再开会讨论这个问题。", "a language without spaces has words too")
        try expect(quotes["Speaker 4"] == nil && quotes.count == 3, "none from one who says nothing")
        try expect(SpeakerRelabeler.quotes(in: "Are we still on the fourteenth?").isEmpty, "nor without labels")
    }
}
