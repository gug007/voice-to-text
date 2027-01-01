import Foundation
import Observation

/// Provider-agnostic verification outcome. The engines keep their own
/// connection-test enums; the config factories in `APIKeyEntryView` map onto
/// this one so the field never has to know which provider it is talking to.
nonisolated enum APIKeyVerification: Equatable, Sendable {
    case ok
    case rejected
    case failed(String)
}

/// The last verdict on each provider's key, for this run of the app: from
/// Test, from connecting it, or from a take whose provider said it is wrong. Tied
/// to the key it is about, by its last characters: a different key hides it.
///
/// Takes come in where `CloudCreditStatus` hears of them, with the key they
/// were sent with: a key replaced while one was under way isn't the refused
/// one. A refusal stands until a later request with that key works, whatever
/// sent it, or the key changes. Imported files and insights only clear one.
@Observable
@MainActor
final class CloudKeyChecks {
    static let shared = CloudKeyChecks()

    struct Check: Equatable {
        enum Source: Equatable {
            /// Test, or the key field.
            case test
            /// A dictation, an action on it, or a recording transcribed again.
            case take
        }

        let keySuffix: String?
        let date: Date
        let verdict: APIKeyVerification
        let source: Source
    }

    private var checks: [CloudProvider: Check] = [:]

    init() {}

    func record(_ verdict: APIKeyVerification, for provider: CloudProvider, keySuffix: String?, at date: Date = .now) {
        checks[provider] = Check(keySuffix: keySuffix, date: date, verdict: verdict, source: .test)
    }

    /// A take sent with the key ending in `keySuffix` failed, for `cause` when
    /// the provider or the network gave one. Only a provider that names the key
    /// counts against it: the same 401 also answers a good key that isn't
    /// allowed what was asked. An empty balance or a rate limit is about the
    /// account: the provider knew the key.
    func noteFailure(
        _ cause: CloudTranscriptionError.Cause?,
        provider: CloudProvider?,
        keySuffix: String?,
        at date: Date = .now
    ) {
        guard let provider, let cause else { return }
        if TranscriptionFailure.namesWrongKey(cause) {
            checks[provider] = Check(keySuffix: keySuffix, date: date, verdict: .rejected, source: .take)
            return
        }
        switch TranscriptionFailure.classify(cause) {
        case .quotaExhausted, .rateLimited:
            noteSuccess(provider: provider, keySuffix: keySuffix)
        case .unauthorized, .offline, .server, .modelUnavailable, .other:
            break
        }
    }

    /// A request sent with the key ending in `keySuffix` worked, so a
    /// rejection of that key no longer holds. Any other verdict stays: it
    /// agrees, or it is about another key.
    func noteSuccess(provider: CloudProvider?, keySuffix: String?) {
        guard let provider, isRejected(provider, keySuffix: keySuffix) else { return }
        checks[provider] = nil
    }

    func clear(_ provider: CloudProvider) {
        checks[provider] = nil
    }

    /// Puts back the verdict of a key whose removal was undone.
    func restore(_ check: Check, for provider: CloudProvider) {
        checks[provider] = check
    }

    func check(for provider: CloudProvider, keySuffix: String?) -> Check? {
        guard let check = checks[provider], check.keySuffix == keySuffix else { return nil }
        return check
    }

    func isRejected(_ provider: CloudProvider, keySuffix: String?) -> Bool {
        check(for: provider, keySuffix: keySuffix)?.verdict == .rejected
    }
}
