import Foundation

struct ConversationQuitCopyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw ConversationQuitCopyHarnessFailure(description: message) }
}

private func expectTitle(_ seconds: TimeInterval, _ expected: String) throws {
    let actual = ConversationQuitCopy.recordingTitle(recordedSeconds: seconds)
    try expect(actual == expected, "\(seconds)s: expected “\(expected)”, got “\(actual)”")
}

@main
struct ConversationQuitCopyHarness {
    static func main() throws {
        try titles()
        try message()
        print("ConversationQuitCopyHarness passed")
    }

    static func titles() throws {
        try expectTitle(0, "A conversation is still recording")
        try expectTitle(59.9, "A conversation is still recording")
        try expectTitle(60, "A 1-minute conversation is still recording")
        try expectTitle(8 * 60, "An 8-minute conversation is still recording")
        try expectTitle(11 * 60, "An 11-minute conversation is still recording")
        try expectTitle(18 * 60, "An 18-minute conversation is still recording")
        try expectTitle(42 * 60 + 10, "A 42-minute conversation is still recording")
        try expectTitle(58 * 60, "A 58-minute conversation is still recording")
        try expectTitle(3600, "A 1-hour conversation is still recording")
        try expectTitle(72 * 60, "A 1-hour 12-minute conversation is still recording")
        try expectTitle(8 * 3600 + 60, "An 8-hour 1-minute conversation is still recording")
    }

    /// The prompt offers these two and Keep Recording; the text explains the
    /// two by the names on their buttons.
    static func message() throws {
        let message = ConversationQuitCopy.recordingMessage
        try expect(message.contains("Stop & Transcribe") && message.contains("Stop & Save"), "both choices are explained")
        try expect(!message.contains("Quit Anyway"), "a button that isn't there isn't mentioned")
        try expect(ConversationQuitCopy.finishingMessage(transcribing: true).contains("everything is transcribed and saved to History"), "Stop & Transcribe waits for the transcript")
        try expect(ConversationQuitCopy.finishingMessage(transcribing: false).contains("everything is saved to History"), "Stop & Save promises no transcript")
    }
}
