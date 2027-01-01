import Foundation

struct CloudKeyChecksHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw CloudKeyChecksHarnessFailure(description: message)
    }
}

@main
struct CloudKeyChecksHarness {
    @MainActor
    static func main() throws {
        try aRefusedTakeCountsLikeAFailedTest()
        try aGoodKeyThatIsNotAllowedIsNotRejected()
        try aLaterRequestThatWorksClearsIt()
        try aFailureThatProvesTheKeyClearsItToo()
        try otherFailuresLeaveTheVerdict()
        try aNewKeyIsNotTheRefusedOne()
        try aTakeSaysNothingAgainstAPassedTest()
        try anUndoneRemovalBringsTheVerdictBack()
        print("Cloud key checks harness passed")
    }

    private static let start = Date(timeIntervalSince1970: 1_790_000_000)
    private static let wrongKey = http(401, "invalid_api_key")

    private static func http(_ status: Int, _ apiCode: String? = nil) -> CloudTranscriptionError.Cause {
        .http(status: status, retryAfter: nil, apiCode: apiCode)
    }

    @MainActor
    private static func refused(_ provider: CloudProvider = .openAI, key: String = "4f2a") -> CloudKeyChecks {
        let checks = CloudKeyChecks()
        checks.noteFailure(wrongKey, provider: provider, keySuffix: key, at: start)
        return checks
    }

    @MainActor
    private static func aRefusedTakeCountsLikeAFailedTest() throws {
        let checks = refused()
        try expect(checks.isRejected(.openAI, keySuffix: "4f2a"), "the key is rejected")
        try expect(
            checks.check(for: .openAI, keySuffix: "4f2a")
                == .init(keySuffix: "4f2a", date: start, verdict: .rejected, source: .take),
            "and it was a take that said so, so nothing claims a test"
        )
        try expect(!checks.isRejected(.groq, keySuffix: "4f2a"), "another provider's key isn't")

        let local = CloudKeyChecks()
        local.noteFailure(wrongKey, provider: nil, keySuffix: nil)
        try expect(CloudProvider.allCases.allSatisfy { !local.isRejected($0, keySuffix: nil) }, "a local model has no key")
    }

    @MainActor
    private static func aLaterRequestThatWorksClearsIt() throws {
        let checks = refused()
        checks.noteSuccess(provider: .groq, keySuffix: "4f2a")
        checks.noteSuccess(provider: nil, keySuffix: nil)
        try expect(checks.isRejected(.openAI, keySuffix: "4f2a"), "another provider's success, or a local model's, says nothing")
        checks.noteSuccess(provider: .openAI, keySuffix: "4f2a")
        try expect(checks.check(for: .openAI, keySuffix: "4f2a") == nil, "the key works again")

        let tested = CloudKeyChecks()
        tested.record(.rejected, for: .openAI, keySuffix: "4f2a", at: start)
        tested.noteSuccess(provider: .openAI, keySuffix: "4f2a")
        try expect(!tested.isRejected(.openAI, keySuffix: "4f2a"), "a rejection Test found goes the same way")
    }

    @MainActor
    private static func aFailureThatProvesTheKeyClearsItToo() throws {
        for cause in [http(402), http(429, "insufficient_quota"), http(401, "quota_exceeded"), http(429)] {
            let checks = refused()
            checks.noteFailure(cause, provider: .openAI, keySuffix: "4f2a")
            try expect(!checks.isRejected(.openAI, keySuffix: "4f2a"), "\(cause): the provider knew the key")
        }
    }

    @MainActor
    private static func otherFailuresLeaveTheVerdict() throws {
        let causes: [CloudTranscriptionError.Cause?] = [
            .transport(.notConnectedToInternet), .transport(.timedOut), http(500), http(400), http(404, "model_not_found"), nil,
        ]
        for cause in causes {
            let checks = refused()
            checks.noteFailure(cause, provider: .openAI, keySuffix: "4f2a")
            try expect(checks.isRejected(.openAI, keySuffix: "4f2a"), "\(cause as Any) says nothing about the key")
            let fresh = CloudKeyChecks()
            fresh.noteFailure(cause, provider: .openAI, keySuffix: "4f2a")
            try expect(fresh.check(for: .openAI, keySuffix: "4f2a") == nil, "\(cause as Any) isn't a refused key")
        }
    }

    /// A key limited to some permissions, or to some addresses, works for
    /// everything else: "rejected this key" would have it replaced for nothing.
    @MainActor
    private static func aGoodKeyThatIsNotAllowedIsNotRejected() throws {
        let refusals = [
            http(401, "missing_scope"), http(401, "missing_permissions"), http(403, "insufficient_permissions"),
            http(401, "detected_unusual_activity"), http(401), http(401, "unauthorized"), http(403),
        ]
        for cause in refusals {
            let checks = CloudKeyChecks()
            checks.noteFailure(cause, provider: .openAI, keySuffix: "4f2a")
            try expect(checks.check(for: .openAI, keySuffix: "4f2a") == nil, "\(cause) doesn't say that the key is wrong")
            checks.record(.ok, for: .openAI, keySuffix: "4f2a", at: start)
            checks.noteFailure(cause, provider: .openAI, keySuffix: "4f2a")
            try expect(checks.check(for: .openAI, keySuffix: "4f2a")?.verdict == .ok, "\(cause): \"Key works\" stays")
        }
        let named = CloudKeyChecks()
        named.noteFailure(http(403, "invalid_api_key"), provider: .groq, keySuffix: "4f2a")
        try expect(named.isRejected(.groq, keySuffix: "4f2a"), "one that names the key does, whatever the status")
    }

    @MainActor
    private static func aNewKeyIsNotTheRefusedOne() throws {
        let checks = refused()
        try expect(!checks.isRejected(.openAI, keySuffix: "9b1c"), "a new key starts clean")
        try expect(!checks.isRejected(.openAI, keySuffix: nil), "and so does no key")
        checks.noteSuccess(provider: .openAI, keySuffix: "9b1c")
        try expect(checks.isRejected(.openAI, keySuffix: "4f2a"), "the new key working doesn't clear the old one")

        // A take under way when the key was replaced comes back refused.
        let replaced = CloudKeyChecks()
        replaced.record(.ok, for: .openAI, keySuffix: "9b1c", at: start)
        replaced.noteFailure(wrongKey, provider: .openAI, keySuffix: "4f2a", at: start)
        try expect(!replaced.isRejected(.openAI, keySuffix: "9b1c"), "the old key's refusal isn't the new key's")
    }

    @MainActor
    private static func aTakeSaysNothingAgainstAPassedTest() throws {
        let checks = CloudKeyChecks()
        checks.record(.ok, for: .openAI, keySuffix: "4f2a", at: start)
        checks.noteSuccess(provider: .openAI, keySuffix: "4f2a")
        try expect(checks.check(for: .openAI, keySuffix: "4f2a")?.verdict == .ok, "\"Key works\" stays")
    }

    @MainActor
    private static func anUndoneRemovalBringsTheVerdictBack() throws {
        let checks = refused()
        let check = checks.check(for: .openAI, keySuffix: "4f2a")!
        checks.clear(.openAI)
        try expect(!checks.isRejected(.openAI, keySuffix: "4f2a"), "gone with the key")
        checks.restore(check, for: .openAI)
        try expect(checks.isRejected(.openAI, keySuffix: "4f2a"), "back with it")
    }
}
