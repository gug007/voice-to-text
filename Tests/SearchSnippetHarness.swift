import Foundation

struct SearchSnippetHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw SearchSnippetHarnessFailure(description: message)
    }
}

private func snippet(_ source: String, _ terms: [String], length: Int = SearchSnippet.length) throws -> SearchSnippet {
    guard let made = SearchSnippet.make(in: source, terms: terms, length: length) else {
        throw SearchSnippetHarnessFailure(description: "expected a snippet for \(terms) in \(source.prefix(40))…")
    }
    return made
}

/// The text the snippet says it matched, read back by its UTF-16 range.
private func marked(_ made: SearchSnippet) -> String {
    (made.text as NSString).substring(with: NSRange(location: made.matchLocation, length: made.matchLength))
}

private func words(_ count: Int, from first: Int = 0) -> String {
    (first..<(first + count)).map { "word\($0)" }.joined(separator: " ")
}

@main
struct SearchSnippetHarness {
    static func main() throws {
        try centresTheMatch()
        try givesUnusedRoomToTheOtherSide()
        try keepsShortTextWhole()
        try matchesIgnoringCaseAndAccents()
        try picksTheEarliestTerm()
        try foldsWhitespace()
        try cutsBetweenWords()
        try countsInUTF16()
        try handlesTextWithoutSpaces()
        try findsNothing()
        try emphasizesMatches()
        print("Search snippet harness passed")
    }

    private static func centresTheMatch() throws {
        let source = words(60) + " budget " + words(60, from: 100)
        let made = try snippet(source, ["budget"])
        try expect(made.text.hasPrefix("\u{2026}") && made.text.hasSuffix("\u{2026}"), "cut at both ends: \(made.text)")
        try expect(marked(made) == "budget", "the range marks the match")
        try expect(made.text.count <= SearchSnippet.length + 2, "about the asked length, plus two ellipses: \(made.text.count)")
        try expect(made.text.count >= SearchSnippet.length - 2 * SearchSnippet.wordSlack, "not much shorter either: \(made.text.count)")
        let before = made.matchLocation
        let after = made.text.utf16.count - made.matchLocation - made.matchLength
        try expect(abs(before - after) <= 2 * SearchSnippet.wordSlack, "the match sits in the middle (\(before) before, \(after) after)")
    }

    private static func givesUnusedRoomToTheOtherSide() throws {
        let atStart = try snippet("Budget review first. " + words(80), ["budget"])
        try expect(!atStart.text.hasPrefix("\u{2026}"), "nothing cut before a match at the start")
        try expect(atStart.matchLocation == 0 && marked(atStart) == "Budget", "the match is the first word, as written")
        try expect(atStart.text.hasSuffix("\u{2026}"), "the rest is cut after")
        try expect(atStart.text.count >= SearchSnippet.length - SearchSnippet.wordSlack, "the room before went after: \(atStart.text.count)")

        let atEnd = try snippet(words(80) + " and that was the budget", ["budget"])
        try expect(atEnd.text.hasPrefix("\u{2026}") && !atEnd.text.hasSuffix("\u{2026}"), "cut only before a match at the end")
        try expect(atEnd.text.hasSuffix("the budget"), "ends on the match")
        try expect(atEnd.text.count >= SearchSnippet.length - SearchSnippet.wordSlack, "the room after went before: \(atEnd.text.count)")
    }

    private static func keepsShortTextWhole() throws {
        let made = try snippet("We moved the launch to May.", ["launch"])
        try expect(made.text == "We moved the launch to May.", "short text is whole, no ellipses")
        try expect(made.matchLocation == 13 && made.matchLength == 6, "range of the match")

        let padded = try snippet("   \n launch   \n", ["launch"])
        try expect(padded.text == "launch", "only whitespace around: trimmed, nothing marked as cut")
        try expect(padded.matchLocation == 0, "the match starts the snippet")
    }

    private static func matchesIgnoringCaseAndAccents() throws {
        let munich = try snippet("The office in München opens soon.", ["munchen"])
        try expect(marked(munich) == "München", "an unaccented query finds the accented word, shown as written")
        let cafe = try snippet("Meet at the CAFE downstairs.", ["café"])
        try expect(marked(cafe) == "CAFE", "an accented query finds the plain word, any case")
        let decomposed = "Meet at the Cafe\u{301} downstairs."
        let combining = try snippet(decomposed, ["café"])
        try expect(marked(combining) == "Cafe\u{301}", "a combining accent stays with its letter")
        try expect(combining.matchLength == 5, "five UTF-16 units: four letters and the mark")
        let partial = try snippet(decomposed, ["cafe"])
        try expect(marked(partial) == "Cafe\u{301}", "a match never splits a letter from its accent")
    }

    private static func picksTheEarliestTerm() throws {
        let source = "First the roadmap. Then Kara asked about the budget and the roadmap again."
        let made = try snippet(source, ["budget", "kara"])
        try expect(marked(made) == "Kara", "the earliest of several terms")
        let longer = try snippet("Budgets were cut.", ["budget", "budgets"])
        try expect(marked(longer) == "Budgets", "on a tie, the longer match")
        try expect(try snippet("Only the budget.", ["", "budget"]).matchLength == 6, "an empty term is ignored")
    }

    private static func foldsWhitespace() throws {
        let source = "Speaker 1: Hello there.\n\nSpeaker 2:\tAbout   the budget,\nwe need more.\n"
        let made = try snippet(source, ["budget"])
        try expect(!made.text.contains("\n") && !made.text.contains("\t") && !made.text.contains("  "), "one space between words: \(made.text)")
        try expect(made.text == "Speaker 1: Hello there. Speaker 2: About the budget, we need more.", "the whole short text, folded")
        try expect(marked(made) == "budget", "the range still marks the match after folding")
    }

    private static func cutsBetweenWords() throws {
        let source = words(60) + " budget " + words(60, from: 100)
        let made = try snippet(source, ["budget"])
        let inner = made.text.dropFirst().dropLast()
        let sourceWords = Set(source.split(separator: " ").map(String.init))
        for word in inner.split(separator: " ") {
            try expect(sourceWords.contains(String(word)), "no word is cut in half: \(word)")
        }
        let long = String(repeating: "x", count: 300)
        let unbroken = try snippet(long + " budget " + long, ["budget"])
        try expect(unbroken.text.count <= SearchSnippet.length + 2, "a word longer than the slack is cut where the budget ends")
        try expect(marked(unbroken) == "budget", "and the match is still marked")
    }

    private static func countsInUTF16() throws {
        let source = "👍🏽 Great call 🎉🎉 — the budget 💸 is approved."
        let made = try snippet(source, ["budget"])
        try expect(marked(made) == "budget", "emoji before the match don't shift the range")
        let emojiMatch = try snippet("Thumbs 👍🏽 up", ["👍🏽"])
        try expect(marked(emojiMatch) == "👍🏽" && emojiMatch.matchLength == 4, "an emoji match is four units long")
    }

    private static func handlesTextWithoutSpaces() throws {
        let filler = String(repeating: "会議の内容について話しました", count: 20)
        let made = try snippet(filler + "予算" + filler, ["予算"])
        try expect(marked(made) == "予算", "a match in text without spaces")
        try expect(made.text.hasPrefix("\u{2026}") && made.text.hasSuffix("\u{2026}"), "cut at both ends")
        try expect(made.text.count == SearchSnippet.length + 2, "cut exactly at the budget: \(made.text.count)")
    }

    private static func findsNothing() throws {
        try expect(SearchSnippet.make(in: "Nothing here.", terms: ["budget"]) == nil, "no match, no snippet")
        try expect(SearchSnippet.make(in: "Nothing here.", terms: []) == nil, "no terms, no snippet")
        try expect(SearchSnippet.make(in: "", terms: ["a"]) == nil, "empty text")
        let tight = try snippet("one two budget three four", ["budget"], length: 0)
        try expect(tight.text == "\u{2026}budget\u{2026}", "a zero budget is just the match: \(tight.text)")
    }

    private static func emphasizedRuns(_ attributed: AttributedString) -> [String] {
        attributed.runs.compactMap { run in
            run.inlinePresentationIntent == .stronglyEmphasized ? String(attributed[run.range].characters) : nil
        }
    }

    private static func emphasizesMatches() throws {
        let text = "\u{2026}Kara said the budget, the Budget, was fine\u{2026}"
        let match = NSRange(location: (text as NSString).range(of: "budget").location, length: 6)
        let bold = emphasizedRuns(SearchSnippet.emphasized(text, match: match, terms: ["budget", "kara"]))
        try expect(bold == ["Kara", "budget", "Budget"], "every term and the match are bold: \(bold)")
        let onlyMatch = emphasizedRuns(SearchSnippet.emphasized(text, match: match, terms: []))
        try expect(onlyMatch == ["budget"], "the Mac's match alone")
        let outOfRange = emphasizedRuns(SearchSnippet.emphasized("short", match: NSRange(location: 3, length: 10), terms: []))
        try expect(outOfRange.isEmpty, "a range past the end marks nothing")
        let accented = emphasizedRuns(SearchSnippet.emphasized("Office in München", match: nil, terms: ["munchen"]))
        try expect(accented == ["München"], "terms match ignoring accents")
    }
}
