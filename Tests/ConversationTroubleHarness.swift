import Foundation

struct ConversationTroubleHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ actual: String, _ expected: String, _ message: String) throws {
    if actual != expected {
        throw ConversationTroubleHarnessFailure(description: "\(message): expected “\(expected)”, got “\(actual)”")
    }
}

@main
struct ConversationTroubleHarness {
    static func main() throws {
        func row(_ reason: String?, failed: Bool) -> String {
            ConversationTrouble(untranscribedReason: reason, transcriptFailed: failed).menuTitle
        }
        try expect(
            row(nil, failed: true), "Conversation Not Transcribed…",
            "a conversation whose transcript failed in the background"
        )
        try expect(
            row("You're offline.", failed: false), "Conversation Not Transcribed…",
            "an imported file that was saved without its transcript"
        )
        try expect(
            row(nil, failed: false), "Conversation Needs Attention…",
            "no access to the microphone, a failed start, a recording cut short: nothing is waiting for a transcript"
        )
        try expect(
            row(nil, failed: true), "Conversation Not Transcribed…",
            "a recording that couldn't start doesn't hide an earlier one without a transcript"
        )
        print("ConversationTroubleHarness passed")
    }
}
