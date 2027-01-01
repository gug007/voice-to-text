import Foundation

struct ClearAllQuestionHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ actual: String?, _ expected: String?, _ message: String) throws {
    if actual != expected {
        throw ClearAllQuestionHarnessFailure(description: "\(message): expected \(expected ?? "nil"), got \(actual ?? "nil")")
    }
}

/// What Clear All asks: the counts, what a filter hides, what stays.
@main
struct ClearAllQuestionHarness {
    private static let gone = "This permanently removes the recordings and their transcripts from this Mac."

    static func main() throws {
        try theQuestionCountsWhatGoes()
        try hiddenRecordingsAreMentionedOnlyWhenSomeMayBe()
        try whatIsStillTranscribingStays()
        try favoritesCanBeKeptWhenThereIsSomethingElse()
        print("Clear All question harness passed")
    }

    private static func theQuestionCountsWhatGoes() throws {
        var question = ClearAllQuestion(dictations: 202, conversations: 12, size: "1.10 GB")
        try expect(question.title, "Delete all 214 recordings?", "both kinds")
        try expect(question.message, "202 dictations and 12 conversations, 1.10 GB. \(gone)", "with what they take up")
        question.size = ""
        try expect(question.message, "202 dictations and 12 conversations. \(gone)", "or without, before it is known")

        try expect(ClearAllQuestion(dictations: 3, size: "2 MB").message, "3 dictations, 2 MB. \(gone)", "only dictations")
        try expect(ClearAllQuestion(dictations: 1, conversations: 1).message, "1 dictation and 1 conversation. \(gone)", "one of each")

        let one = ClearAllQuestion(conversations: 1, size: "30 MB")
        try expect(one.title, "Delete 1 recording?", "a single one")
        try expect(one.message, "1 conversation, 30 MB. This permanently removes the recording and its transcript from this Mac.", "is one all through")
    }

    private static func hiddenRecordingsAreMentionedOnlyWhenSomeMayBe() throws {
        let question = ClearAllQuestion(dictations: 202, conversations: 12, size: "1.10 GB", isNarrowed: true)
        try expect(
            question.message,
            "202 dictations and 12 conversations, 1.10 GB. Recordings hidden by your filters are deleted too. \(gone)",
            "under a filter or a search"
        )
    }

    private static func whatIsStillTranscribingStays() throws {
        var question = ClearAllQuestion(dictations: 2, transcribing: 1)
        try expect(question.message, "2 dictations. \(gone) One still being transcribed stays.", "it is spared, and not counted")
        question.transcribing = 2
        try expect(question.message, "2 dictations. \(gone) 2 still being transcribed stay.", "so are two")
    }

    private static func favoritesCanBeKeptWhenThereIsSomethingElse() throws {
        try expect(ClearAllQuestion(dictations: 202, conversations: 12, favorites: 8).keepingFavoritesTitle, "Delete All Except 8 Favorites", "eight")
        try expect(ClearAllQuestion(dictations: 2, favorites: 1).keepingFavoritesTitle, "Delete All Except 1 Favorite", "one")
        try expect(ClearAllQuestion(dictations: 2).keepingFavoritesTitle, nil, "none")
        try expect(ClearAllQuestion(dictations: 2, favorites: 2).keepingFavoritesTitle, nil, "with nothing else it would delete nothing")
    }
}
