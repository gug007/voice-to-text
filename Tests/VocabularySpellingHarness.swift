import Foundation

struct VocabularySpellingHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw VocabularySpellingHarnessFailure(description: message)
    }
}

@main
struct VocabularySpellingHarness {
    /// What a spelling dictionary would know of the words used here.
    private static let dictionary: Set<String> = [
        "git", "hub", "get", "it", "chat", "view", "linked", "in", "swift", "cloud", "code", "into", "to",
        "explain", "cast", "app", "store", "every", "day", "everyday", "work", "login", "log", "das",
    ]

    private static func spelled(_ text: String, _ vocabulary: [String]) -> String {
        VocabularySpelling.apply(
            VocabularySpelling.matches(of: vocabulary, in: text),
            to: text,
            knownWords: dictionary
        )
    }

    static func main() throws {
        try onlySpellingIsFixed()
        try ordinaryWordsAreLeftAlone()
        try nearWordsAreLeftAlone()
        try partsOfLongerThingsAreLeftAlone()
        try longerWordWinsAnOverlap()
        try pausesKeepToTheirWords()
        print("Vocabulary spelling harness passed")
    }

    private static func onlySpellingIsFixed() throws {
        for (text, term, fixed) in [
            ("ask chat GPT, then push", "ChatGPT", "ask ChatGPT, then push"),
            ("Update Explaincast.", "ExplainCast", "Update ExplainCast."),
            ("open Git Hub now", "GitHub", "open GitHub now"),
            ("Github's page", "GitHub", "GitHub's page"),
            ("a github-hosted page", "GitHub", "a github-hosted page"),
            ("in claudecode today", "Claude Code", "in Claude Code today"),
            ("in Claude code today", "Claude Code", "in Claude Code today"),
            ("a voice-totext test", "voice-to-text", "a voice-to-text test"),
            ("на гитхаб, да", "ГитХаб", "на ГитХаб, да"),
        ] {
            try expect(spelled(text, [term]) == fixed, "\(text) → \(spelled(text, [term]))")
        }
        try expect(VocabularySpelling.matches(of: ["GitHub"], in: "GitHub, GitHub.").isEmpty, "right already, nothing to ask about")
    }

    private static func ordinaryWordsAreLeftAlone() throws {
        for (text, term) in [
            ("in the chat view", "ChatView"),
            ("he linked in the page", "LinkedIn"),
            ("Linked in the page", "LinkedIn"),
            ("a swift answer", "Swift"),
            ("put it in to the box", "Into"),
            ("I do it every day", "Everyday"),
            ("Every Day", "Everyday"),
            ("log in first", "Login"),
            ("get it", "GetIt"),
            ("was das ist", "DAS"),
        ] {
            try expect(spelled(text, [term]) == text, "\(term) was not meant: \(spelled(text, [term]))")
        }
    }

    private static func nearWordsAreLeftAlone() throws {
        let vocabulary = ["Claude", "GitHub", "Codex", "UI", "PR"]
        for text in ["the cloud is dark", "get the hub", "the codecs are old", "u i", "pr"] {
            try expect(spelled(text, vocabulary) == text, "another word stays: \(spelled(text, vocabulary))")
        }
    }

    private static func partsOfLongerThingsAreLeftAlone() throws {
        for text in ["see github.com/x", "mail me@github", "my.github", "/usr/github", "githubs", "mygithub", "a_github", "my-github"] {
            try expect(spelled(text, ["GitHub"]) == text, "part of something longer: \(spelled(text, ["GitHub"]))")
        }
        try expect(spelled("on github. Then", ["GitHub"]) == "on GitHub. Then", "a full stop ends the word")
    }

    /// A conversation's paragraphs break at the pauses, which count only while
    /// there is one after every word but the last.
    private static func pausesKeepToTheirWords() throws {
        for (text, pauses, expected) in [
            ("so (chat GPT did it. Then", [1, 2, 3, 4, 5], [1, 3, 4, 5]),
            ("in claudecode today. Then", [1, 2, 3], [1, 0, 2, 3]),
            ("chat gpt and  Git Hub and claudecode", [1, 2, 3, 4, 5, 6], [2, 3, 5, 6, 0]),
            ("Explaincast is on. Then", [1, 2, 3], [1, 2, 3]),
        ] as [(String, [Double], [Double])] {
            let matches = VocabularySpelling.matches(of: ["ChatGPT", "Claude Code", "GitHub", "ExplainCast"], in: text)
            let moved = VocabularySpelling.pauses(pauses, applying: matches, to: text, knownWords: dictionary)
            try expect(moved == expected, "\(text): \(moved)")
            let words = VocabularySpelling.apply(matches, to: text, knownWords: dictionary).split(separator: " ").count
            try expect(moved.count == words - 1, "one after every word but the last: \(moved.count) for \(words) words")
        }
        let matches = VocabularySpelling.matches(of: ["ChatGPT"], in: "ask chat GPT")
        try expect(
            VocabularySpelling.pauses([1], applying: matches, to: "ask chat GPT", knownWords: dictionary) == [1],
            "timings that were of no use stay as they were"
        )
    }

    private static func longerWordWinsAnOverlap() throws {
        try expect(spelled("in claude code now", ["Claude", "Claude Code"]) == "in Claude Code now", "the longer listed word")
        try expect(spelled("claude and chat gpt", ["ChatGPT", "Claude"]) == "Claude and ChatGPT", "each in its own place")
        try expect(spelled("", ["Claude"]) == "" && spelled("claude", []) == "claude", "nothing to do")
    }
}
