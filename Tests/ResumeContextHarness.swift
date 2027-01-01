import Foundation

struct ResumeContextHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ResumeContextHarnessFailure(description: message)
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw ResumeContextHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

/// The text with its selection in brackets: "Send [the draft] now", or "Send []now"
/// for a caret.
private func context(_ marked: String) -> ResumeContext {
    let before = marked.components(separatedBy: "[")
    let after = before[1].components(separatedBy: "]")
    let start = (before[0] as NSString).length
    return ResumeContext(
        fullText: before[0] + after[0] + after[1],
        selection: NSRange(location: start, length: (after[0] as NSString).length)
    )
}

/// The result with the caret as "|".
private func spliced(_ marked: String, with words: String) -> String {
    let splice = context(marked).splicing(words)
    let text = splice.text as NSString
    return text.substring(to: splice.caret) + "|" + text.substring(from: splice.caret)
}

@main
struct ResumeContextHarness {
    static func main() throws {
        try aCaretInsertsWithOneSpaceWhereNoneStands()
        try selectedWordsGiveWayExactlyWhereTheyStood()
        try whiteSpaceAtTheEdgesOfASelectionStays()
        try whiteSpaceAloneIsACaret()
        try partOfAWordIsReplacedInPlace()
        try theWholeTextCanBeReplaced()
        try offsetsAreTheEditorsOwn()
        try aStaleSelectionIsClamped()
        try nothingIsLostUntilTheTakeLands()
        try theButtonKnowsWhatTheTakeWillDo()
        print("Resume context harness passed")
    }

    private static func aCaretInsertsWithOneSpaceWhereNoneStands() throws {
        try expectEqual(spliced("Send the draft[]", with: "today."), "Send the draft today.|", "at the end")
        try expectEqual(spliced("Send the draft []", with: "today."), "Send the draft today.|", "after a space")
        try expectEqual(spliced("Send[]now", with: "it"), "Send it| now", "between two words")
        try expectEqual(spliced("Send [] now", with: "it"), "Send it| now", "between two spaces")
        try expectEqual(spliced("[]now", with: "Send it"), "Send it| now", "at the start")
        try expectEqual(spliced("One.\n[]", with: "Two."), "One.\nTwo.|", "on a new line")
        try expectEqual(spliced("[]", with: "Hello."), "Hello.|", "into nothing")
    }

    private static func selectedWordsGiveWayExactlyWhereTheyStood() throws {
        try expectEqual(spliced("Send [the draft] now", with: "a copy"), "Send a copy| now", "mid-sentence")
        try expectEqual(spliced("See you [Tuesday].", with: "Thursday"), "See you Thursday|.", "before a full stop")
        try expectEqual(spliced("Ask (“[Anna]”) first", with: "Ben"), "Ask (“Ben|”) first", "inside quotes")
        try expectEqual(spliced("[Hi] all", with: "Hello"), "Hello| all", "at the start")
        try expectEqual(spliced("Meet at [nine]", with: "ten"), "Meet at ten|", "at the end")
        try expectEqual(spliced("One.\n[Two.]\nThree.", with: "2."), "One.\n2.|\nThree.", "a whole line")
    }

    /// A double-click and a drag often take the space beside a word along.
    private static func whiteSpaceAtTheEdgesOfASelectionStays() throws {
        try expectEqual(spliced("Send [the draft ]now", with: "a copy"), "Send a copy| now", "a space after")
        try expectEqual(spliced("Send[ the draft] now", with: "a copy"), "Send a copy| now", "a space before")
        try expectEqual(spliced("One.\n[Two.\n]Three.", with: "2."), "One.\n2.|\nThree.", "a line break after")
        try expectEqual(context("Send [ the draft ]now").replaced, "the draft", "only the words are crossed out")
    }

    private static func whiteSpaceAloneIsACaret() throws {
        let space = context("Send[ ]now")
        try expectEqual(space.replaced, "", "nothing to cross out")
        try expectEqual(spliced("Send[ ]now", with: "it"), "Send it| now", "inserted, and the words stay apart")
    }

    /// Only what is selected goes, so a wrong ending can be said again.
    private static func partOfAWordIsReplacedInPlace() throws {
        try expectEqual(spliced("un[happy] end", with: "real"), "unreal| end", "no space is added inside a word")
    }

    private static func theWholeTextCanBeReplaced() throws {
        try expectEqual(spliced("[Send the draft now.]", with: "Never mind."), "Never mind.|", "everything")
    }

    /// `NSTextView` counts in UTF-16, which an emoji or an accent makes
    /// longer than the characters.
    private static func offsetsAreTheEditorsOwn() throws {
        try expectEqual(spliced("Great 👩‍👩‍👧 [work] team", with: "job"), "Great 👩‍👩‍👧 job| team", "after an emoji")
        try expectEqual(spliced("Le café [est] prêt", with: "sera"), "Le café sera| prêt", "after an accent")
        try expectEqual(spliced("Hi [👋🏽] all", with: "there"), "Hi there| all", "an emoji itself")
    }

    private static func aStaleSelectionIsClamped() throws {
        let past = ResumeContext(fullText: "Short", selection: NSRange(location: 40, length: 6))
        try expectEqual(past.selection, NSRange(location: 5, length: 0), "past the end is the end")
        try expectEqual(past.splicing("text").text, "Short text", "and it still inserts")
        let over = ResumeContext(fullText: "Short text", selection: NSRange(location: 6, length: 60))
        try expectEqual(over.replaced, "text", "a selection that overruns stops at the end")
    }

    /// Cancel, silence and a failure put `fullText` and `selection` back.
    private static func nothingIsLostUntilTheTakeLands() throws {
        for marked in ["Send [the draft ]now", "Send[] now", "[All of it]", "One[\n]two", "A [👋🏽] b"] {
            let resume = context(marked)
            try expectEqual(resume.prefix + resume.replaced + resume.suffix, resume.fullText, "\(marked) is all on the card")
            try expectEqual(resume.fullText, marked.filter { $0 != "[" && $0 != "]" }, "\(marked) is kept as it was")
        }
        try expectEqual(
            context("Send [the draft ]now").selection, NSRange(location: 5, length: 10),
            "the selection comes back whole"
        )
    }

    private static func theButtonKnowsWhatTheTakeWillDo() throws {
        for marked in ["Send [the draft] now", "Send [the draft ]now", "Send[] now", "Send[ ]now", "[All]", "[]"] {
            let resume = context(marked)
            try expectEqual(
                ResumeContext.replacesWords(in: resume.fullText, selection: resume.selection),
                !resume.replaced.isEmpty,
                "\(marked): Replace on the button means words are crossed out"
            )
        }
    }
}
