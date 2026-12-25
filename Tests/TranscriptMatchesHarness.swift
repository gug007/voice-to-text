import Foundation

struct TranscriptMatchesHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw TranscriptMatchesHarnessFailure(description: message) }
}

@main
struct TranscriptMatchesHarness {
    static func main() throws {
        try stepsWrapAround()
        try labelsCount()
        try offsetsAreUTF16()
        try paragraphsSplitAtLineBreaks()
        try linesNumberedByParagraph()
        try linesNumberedThroughTheText()
        try impossibleNumbersGiveNothing()
        print("Transcript matches harness: PASS")
    }

    private static func stepsWrapAround() throws {
        var matches = TranscriptMatches(ranges: [0..<2, 5..<7, 9..<10])
        try expect(matches.current == 0..<2, "it starts on the first")
        matches.step(by: -1)
        try expect(matches.current == 9..<10, "back from the first is the last")
        matches.step(by: 1)
        try expect(matches.current == 0..<2, "on from the last is the first")
        matches.step(by: 1)
        try expect(matches.current == 5..<7, "then the second")
        var none = TranscriptMatches(ranges: [])
        none.step(by: 1)
        try expect(none.isEmpty && none.current == nil, "stepping through nothing does nothing")
    }

    private static func labelsCount() throws {
        var matches = TranscriptMatches(ranges: (0..<7).map { $0 * 3..<$0 * 3 + 1 })
        matches.step(by: 1)
        try expect(matches.label == "2 of 7 matches", matches.label)
        try expect(matches.announcement == "Match 2 of 7", matches.announcement)
        try expect(TranscriptMatches(ranges: [1..<2]).label == "1 match", "one is a match, not 1 of 1")
    }

    private static func offsetsAreUTF16() throws {
        let text = "👍🏽 café — money"
        let matches = TranscriptMatches([text.range(of: "money")!], in: text)
        let units = Array(text.utf16)
        try expect(matches.current.map { Array(units[$0]) } == Array("money".utf16), "past an emoji the offsets still hit")
        let twice = "one two one"
        let found = [twice.range(of: "one")!, twice.range(of: "one", options: .backwards)!]
        try expect(TranscriptMatches(found, in: twice, index: 1).current == 8..<11, "the place is kept in a changed text")
        try expect(TranscriptMatches(found, in: twice, index: 5).index == 1, "or the last match, with fewer of them")
        try expect(TranscriptMatches([], in: twice, index: 5).index == 0, "and none leaves nothing to be on")
    }

    private static func paragraphsSplitAtLineBreaks() throws {
        try expect(TranscriptLineStarts.paragraphs(of: "ab\n\ncd") == [0..<2, 3..<3, 4..<6], "an empty paragraph counts")
        try expect(TranscriptLineStarts.paragraphs(of: "ab\r\ncd") == [0..<2, 4..<6], "CR LF is one break")
        try expect(TranscriptLineStarts.paragraphs(of: "ab\n") == [0..<2, 3..<3], "a last break leaves an empty one")
        try expect(TranscriptLineStarts.paragraphs(of: "") == [0..<0], "no text is one empty paragraph")
    }

    private static func linesNumberedByParagraph() throws {
        let paragraphs = [0..<10, 11..<11, 12..<30]
        try expect(
            TranscriptLineStarts.offsets(lines: [0, 5, nil, 0, 9], paragraphs: paragraphs) == [0, 0, 11, 12, 12],
            "each line starts from its own paragraph"
        )
        try expect(
            TranscriptLineStarts.offsets(lines: [0, 5], paragraphs: paragraphs) == [0, 0],
            "a clamped text stops early"
        )
    }

    private static func linesNumberedThroughTheText() throws {
        let paragraphs = [0..<10, 11..<11, 12..<30]
        try expect(
            TranscriptLineStarts.offsets(lines: [0, 5, nil, 12, 21], paragraphs: paragraphs) == [0, 0, 0, 0, 0],
            "numbers that run through the text are offsets already"
        )
    }

    private static func impossibleNumbersGiveNothing() throws {
        try expect(TranscriptLineStarts.offsets(lines: [0, 0, 0], paragraphs: [0..<4]) == nil, "more paragraphs than there are")
        try expect(TranscriptLineStarts.offsets(lines: [0, 40], paragraphs: [0..<4]) == nil, "a line past the end")
        try expect(TranscriptLineStarts.offsets(lines: [], paragraphs: [0..<4]) == nil, "no lines")
    }
}
