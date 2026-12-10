import Foundation

struct ConversationDiscardPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ConversationDiscardPolicyHarnessFailure(description: message)
    }
}

private func expectTitle(_ seconds: TimeInterval, _ expected: String) throws {
    let actual = ConversationDiscardPolicy.confirmationTitle(recordedSeconds: seconds)
    if actual != expected {
        throw ConversationDiscardPolicyHarnessFailure(description: "\(seconds)s: expected “\(expected)”, got “\(actual)”")
    }
}

@main
struct ConversationDiscardPolicyHarness {
    static func main() throws {
        try undoWindow()
        try confirmation()
        try titles()
        print("ConversationDiscardPolicyHarness passed")
    }

    static func undoWindow() throws {
        try expect(ConversationDiscardPolicy.undoSeconds == 10, "Undo lasts ten seconds")
        try expect(ConversationDiscardPolicy.confirmationMessage.contains("10 seconds"), "the confirmation says how long Undo lasts")
    }

    static func confirmation() throws {
        try expect(!ConversationDiscardPolicy.needsConfirmation(recordedSeconds: 0), "nothing recorded: no question")
        try expect(!ConversationDiscardPolicy.needsConfirmation(recordedSeconds: 299), "under five minutes the Undo is enough")
        try expect(!ConversationDiscardPolicy.needsConfirmation(recordedSeconds: 300), "five minutes exactly is not over five")
        try expect(ConversationDiscardPolicy.needsConfirmation(recordedSeconds: 300.5), "over five minutes asks")
        try expect(ConversationDiscardPolicy.needsConfirmation(recordedSeconds: 3 * 3600), "an afternoon asks")
    }

    static func titles() throws {
        try expectTitle(42 * 60 + 10, "Discard this 42-minute recording?")
        try expectTitle(5 * 60 + 1, "Discard this 5-minute recording?")
        try expectTitle(59 * 60 + 59, "Discard this 59-minute recording?")
        try expectTitle(3600, "Discard this 1-hour recording?")
        try expectTitle(72 * 60 + 30, "Discard this 1-hour 12-minute recording?")
        try expectTitle(2 * 3600 + 5, "Discard this 2-hour recording?")
        try expectTitle(-4, "Discard this 0-minute recording?")
    }
}
