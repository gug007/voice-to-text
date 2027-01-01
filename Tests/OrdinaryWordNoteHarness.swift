import Foundation

struct OrdinaryWordNoteHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ actual: String?, _ expected: String?, _ message: String) throws {
    if actual != expected {
        throw OrdinaryWordNoteHarnessFailure(
            description: "\(message): expected \(expected ?? "nil"), got \(actual ?? "nil")"
        )
    }
}

@main
struct OrdinaryWordNoteHarness {
    static func main() throws {
        try onlyASingleWordIsAskedAbout()
        try theNoteSaysWhatChanges()
        try theExampleSuitsTheWord()
        print("Ordinary word note harness passed")
    }

    private static func onlyASingleWordIsAskedAbout() throws {
        try expect(OrdinaryWordNote.word(in: "cloud"), "cloud", "a word")
        try expect(OrdinaryWordNote.word(in: "  Cloud \n"), "Cloud", "as typed, without the spaces around it")
        try expect(OrdinaryWordNote.word(in: "don’t"), "don’t", "an apostrophe is part of the word")
        try expect(OrdinaryWordNote.word(in: "cloud code"), nil, "a phrase is what the note asks for")
        for text in ["", "   ", "-", "gpt4", "next.js", "c++", "42"] {
            try expect(OrdinaryWordNote.word(in: text), nil, "“\(text)” isn't a dictionary's to judge")
        }
    }

    private static func theNoteSaysWhatChanges() throws {
        try expect(
            OrdinaryWordNote.text(word: "cloud", replacement: "Claude"),
            "“cloud” is an ordinary word. Every “cloud” you say will be written “Claude”. A phrase like “cloud code” is safer.",
            "both fields filled in"
        )
        try expect(
            OrdinaryWordNote.text(word: "cloud", replacement: "  "),
            "“cloud” is an ordinary word. Every “cloud” you say will change. A phrase like “cloud code” is safer.",
            "nothing to write yet"
        )
    }

    private static func theExampleSuitsTheWord() throws {
        try expect(OrdinaryWordNote.examplePhrase(with: "super"), "super code", "any other word")
        try expect(OrdinaryWordNote.examplePhrase(with: "Code"), "Code review", "not \"code code\"")
        try expect(OrdinaryWordNote.examplePhrase(with: "облако"), "облако код", "a Russian word, in its alphabet")
        try expect(OrdinaryWordNote.examplePhrase(with: "код"), "код проекта", "not the same word twice there either")
    }
}
