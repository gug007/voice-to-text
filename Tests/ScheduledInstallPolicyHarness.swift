import Foundation

struct ScheduledInstallPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ScheduledInstallPolicyHarnessFailure(description: message)
    }
}

private typealias Decision = ScheduledInstallPolicy.Decision

private extension ScheduledInstallPolicy {
    /// One look, with everything in order unless said otherwise.
    mutating func look(
        _ now: TimeInterval,
        offer: Offer = .available(version: "1.1"),
        conversation: Conversation = .over,
        isClear: Bool = true
    ) -> Decision {
        update(offer: offer, conversation: conversation, isClear: isClear, now: now)
    }
}

@main
struct ScheduledInstallPolicyHarness {
    static let settle = ScheduledInstallPolicy.settleTime

    static func main() throws {
        try waitsForTheConversation()
        try settlesFirst()
        try waitsForEverythingElse()
        try failureDoesNotInstall()
        try offerChanges()
        try lastWaitSettlesToo()
        print("Scheduled install policy harness passed")
    }

    static func waitsForTheConversation() throws {
        var policy = ScheduledInstallPolicy(version: "1.1")
        for now in stride(from: 0.0, through: 7200, by: 600) {
            try expect(policy.look(now, conversation: .inProgress) == .wait, "waits however long the conversation is")
        }
        try expect(policy.look(7201) == .wait, "its end alone doesn't install")
        try expect(policy.look(7201 + settle) == .install, "it does once that has held")
    }

    static func settlesFirst() throws {
        var policy = ScheduledInstallPolicy(version: "1.1")
        try expect(policy.look(0) == .wait, "quiet begins")
        try expect(policy.look(settle - 0.1) == .wait, "not quite yet")
        // The gap between a recording's stop and its transcription.
        try expect(policy.look(settle, conversation: .inProgress) == .wait, "it was only a gap")
        try expect(policy.look(settle + 1) == .wait, "and the count starts over")
        try expect(policy.look(settle * 2) == .wait, "from the new quiet, not the first")
        try expect(policy.look(settle * 2 + 1) == .install, "then installs")
    }

    /// The wait between the download and the quit.
    static func lastWaitSettlesToo() throws {
        var quiet = ScheduledInstallPolicy.Quiet()
        try expect(!quiet.hasSettled(isClear: false, now: 0), "a dictation is open")
        try expect(!quiet.hasSettled(isClear: true, now: 1), "a paste alone isn't the end of it")
        try expect(!quiet.hasSettled(isClear: false, now: 3), "the next dictation starts")
        try expect(!quiet.hasSettled(isClear: true, now: 4), "and the count with it")
        try expect(!quiet.hasSettled(isClear: true, now: 4 + settle - 0.1), "not quite yet")
        try expect(quiet.hasSettled(isClear: true, now: 4 + settle), "then it may quit")
    }

    static func waitsForEverythingElse() throws {
        var policy = ScheduledInstallPolicy(version: "1.1")
        try expect(policy.look(0) == .wait, "quiet begins")
        try expect(policy.look(settle, isClear: false) == .wait, "a dictation at the last moment holds it")
        try expect(policy.look(settle + 60, isClear: false) == .wait, "for as long as it lasts")
        try expect(policy.look(settle + 61) == .wait, "then settles again")
        try expect(policy.look(settle * 2 + 61) == .install, "and installs")
    }

    static func failureDoesNotInstall() throws {
        var policy = ScheduledInstallPolicy(version: "1.1")
        try expect(policy.look(0, conversation: .inProgress) == .wait, "recording")
        try expect(policy.look(1, conversation: .failed) == .drop, "an error takes the wish off")
        var settling = ScheduledInstallPolicy(version: "1.1")
        try expect(settling.look(0) == .wait, "quiet begins")
        try expect(settling.look(settle, conversation: .failed) == .drop, "even at the last moment")
    }

    static func offerChanges() throws {
        var gone = ScheduledInstallPolicy(version: "1.1")
        try expect(gone.look(0, offer: .gone, conversation: .inProgress) == .drop, "an update that is gone takes the wish with it")

        var policy = ScheduledInstallPolicy(version: "1.1")
        try expect(policy.look(0) == .wait, "quiet begins")
        try expect(policy.look(settle, offer: .checking) == .wait, "never in the middle of a check")
        try expect(policy.look(settle + 1, offer: .available(version: "1.2")) == .wait, "a newer version is waited for alike")
        try expect(policy.version == "1.2", "and is the one that will be installed")
        try expect(policy.look(settle * 2 + 1, offer: .available(version: "1.2")) == .install, "which it is")
    }
}
