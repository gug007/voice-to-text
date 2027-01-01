import Foundation

/// A cloud transcription request that failed, carrying what the failure
/// card needs to tell the user something useful: whether the request got an
/// answer at all, and if so which status. Engines used to flatten this into
/// one sentence, so a bad key, a rate limit and a dropped Wi-Fi all got the
/// same Retry — useless for the first two.
///
/// Reads exactly as the `TranscriptionEngineError.transcriptionFailed` it
/// replaces ("Transcription failed: …"), so every place that shows an
/// engine error verbatim — History's regenerate note, the conversation
/// card — is unchanged.
///
/// Foundation-only and `nonisolated`, like `TranscriptionFailure`, so the
/// harness compiles both standalone.
nonisolated struct CloudTranscriptionError: LocalizedError, Sendable {
    enum Cause: Equatable, Sendable {
        /// The request got no answer: offline, DNS, a dropped connection.
        case transport(URLError.Code)
        /// The server answered with a non-2xx status. `apiCode` is the
        /// provider's machine-readable error code, when the body had one.
        case http(status: Int, retryAfter: TimeInterval?, apiCode: String?)
    }

    let cause: Cause
    /// Written to follow "Transcription failed: ".
    let reason: String

    var errorDescription: String? { "Transcription failed: \(reason)" }

    /// A non-2xx response. `Retry-After` is honoured in all three shapes a
    /// server may send it: OpenAI's `retry-after-ms`, then delta-seconds or
    /// an HTTP date. The body's code is read from the `{"error": {"code"}}`
    /// envelope OpenAI and Groq use, or from ElevenLabs' `{"detail"}`.
    static func http(
        _ response: HTTPURLResponse,
        body: Data,
        reason: String,
        now: Date = Date()
    ) -> CloudTranscriptionError {
        CloudTranscriptionError(
            cause: .http(
                status: response.statusCode,
                retryAfter: retryAfter(
                    milliseconds: response.value(forHTTPHeaderField: "retry-after-ms"),
                    header: response.value(forHTTPHeaderField: "Retry-After"),
                    now: now
                ),
                apiCode: apiCode(in: body)
            ),
            reason: reason
        )
    }

    /// A non-2xx answer from ElevenLabs, in its own words, but for a missing
    /// permission: those name it only at the end of a long sentence, which
    /// History cuts, and not what to do. `apiKey` is the key that was sent,
    /// taken out should the words repeat it.
    static func elevenLabs(
        _ response: HTTPURLResponse,
        body: Data,
        apiKey: String,
        now: Date = Date()
    ) -> CloudTranscriptionError {
        let detail = ElevenLabsDetail(body)
        var message = detail?.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if message.isEmpty { message = "HTTP \(response.statusCode)" }
        if detail?.apiCode == missingModelCode {
            if message.last?.isPunctuation != true { message += "." }
            message += " Pick another model in Settings → Models."
        } else if let code = detail?.apiCode, TranscriptionFailure.missingPermissionCodes.contains(code) {
            message = "this key can't use Speech to Text. "
                + "Turn on that permission in your ElevenLabs account, or use another key."
        }
        let reason = "ElevenLabs: \(message.replacingOccurrences(of: apiKey, with: "your key"))"
        return http(response, body: body, reason: reason, now: now)
    }

    /// Whether the provider refused a good key that wasn't given a permission.
    static func namesMissingPermission(_ body: Data) -> Bool {
        apiCode(in: body).map(TranscriptionFailure.missingPermissionCodes.contains) == true
    }

    /// OpenAI's code for a key that is limited to some permissions, sent with
    /// a 401 like a wrong one.
    fileprivate static let missingScopeCode = "missing_scope"

    /// OpenAI's documentation says `code` can be missing, and this refusal has
    /// come without one, so its usual words count too.
    private static func namesMissingScope(code: String?, message: String?) -> Bool {
        if code == missingScopeCode { return true }
        guard code == nil, let message = message?.lowercased() else { return false }
        return message.contains("missing scopes") || message.contains("insufficient permissions")
    }

    /// OpenAI's code for a model it closed, or one this key can't use.
    static let missingModelCode = "model_not_found"

    /// Whether an error says the model itself is gone. OpenAI's shutdown
    /// notes promise no particular code, so its usual words count too.
    static func namesMissingModel(code: String?, message: String?) -> Bool {
        if code == missingModelCode { return true }
        guard let message = message?.lowercased(), message.contains("model") else { return false }
        return [missingModelCode, "has been deprecated", "does not exist", "no longer available", "no longer supported"]
            .contains { message.contains($0) }
    }

    /// The longest wait a server is taken at its word for. Anything past a day
    /// is a broken header, not advice — and `Double` happily parses "inf" and
    /// "1e30", which would trap the moment they were turned into an `Int`.
    static let maxRetryAfter: TimeInterval = 86_400

    static func retryAfter(milliseconds: String?, header: String?, now: Date) -> TimeInterval? {
        if let ms = milliseconds.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }),
           ms.isFinite, ms >= 0 {
            return min(ms / 1_000, maxRetryAfter)
        }
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else {
            return nil
        }
        if let seconds = Double(header) {
            return seconds.isFinite && seconds >= 0 ? min(seconds, maxRetryAfter) : nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: header) else { return nil }
        return min(max(0, date.timeIntervalSince(now)), maxRetryAfter)
    }

    private static func apiCode(in body: Data) -> String? {
        struct Envelope: Decodable {
            struct ErrorBody: Decodable { let code: String?; let message: String? }
            let error: ErrorBody
        }
        if let error = (try? JSONDecoder().decode(Envelope.self, from: body))?.error {
            return namesMissingScope(code: error.code, message: error.message) ? missingScopeCode : error.code
        }
        return ElevenLabsDetail(body)?.apiCode
    }
}

/// ElevenLabs' error body, `{"detail": …}`: an object that names the problem,
/// a list of the fields that didn't validate, or a bare sentence.
nonisolated private struct ElevenLabsDetail {
    var message: String?
    /// The most telling of the three names an error carries: `code`, its
    /// broader `type`, and the older `status`, which can be the only one to say
    /// what is wrong. An empty balance has come as a 401 with only
    /// `"status": "quota_exceeded"` to tell it from a bad key.
    var apiCode: String?

    init?(_ body: Data) {
        guard let answer = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        switch answer["detail"] {
        case let problem as [String: Any]:
            message = problem["message"] as? String
            let names = ["code", "status", "type"].compactMap { problem[$0] as? String }
            if names.contains(where: Self.missingModelCodes.contains) {
                apiCode = CloudTranscriptionError.missingModelCode
            } else {
                apiCode = names.first(where: TranscriptionFailure.elevenLabsCodes.contains) ?? names.first
            }
        case let fields as [[String: Any]]:
            message = fields.compactMap { field in
                guard let text = field["msg"] as? String else { return nil }
                return (field["loc"] as? [Any])?.last.map { "\(text) (\($0))" } ?? text
            }.joined(separator: ", ")
        case let sentence as String:
            message = sentence
        default:
            return nil
        }
    }

    /// A model that is gone, and one this account can't use.
    private static let missingModelCodes: Set<String> = [CloudTranscriptionError.missingModelCode, "model_access_denied"]
}

/// What kind of trouble a failed transcription ran into, as far as the user
/// can do anything about it — which is what decides what the failure card
/// says and offers.
nonisolated enum TranscriptionFailure: Equatable, Sendable {
    /// No network. Retry once connected, or use a model on this Mac.
    case offline
    /// The provider refused the API key (401, or a 403 that names the key).
    /// The card points at the key; Retry stays for after it's fixed.
    case unauthorized
    /// Too many requests. `retryAfter` is when the provider said to try
    /// again, if it said.
    case rateLimited(retryAfter: TimeInterval?)
    /// The account has no credit left (OpenAI's 429 `insufficient_quota`,
    /// ElevenLabs' `quota_exceeded`, a 402). Waiting doesn't help and neither
    /// does another model from the same provider — they all bill the same
    /// balance. A model on this Mac, or a top-up, does.
    case quotaExhausted
    /// The provider's own failure (5xx). Usually passes.
    case server
    /// The provider no longer has the model, or not for this account. Retry
    /// can't help; another model does. The engine's message names it.
    case modelUnavailable
    /// Anything else — the engine's own message says it best.
    case other

    static func classify(_ error: Error) -> TranscriptionFailure {
        if let cloud = error as? CloudTranscriptionError {
            return classify(cloud.cause)
        }
        if let url = error as? URLError {
            return classify(transport: url.code)
        }
        return .other
    }

    static func classify(_ cause: CloudTranscriptionError.Cause) -> TranscriptionFailure {
        switch cause {
        case .transport(let code):
            return classify(transport: code)
        case .http(let status, let retryAfter, let apiCode):
            if apiCode == CloudTranscriptionError.missingModelCode { return .modelUnavailable }
            if let apiCode, emptyBalanceCodes.contains(apiCode) { return .quotaExhausted }
            switch status {
            case 401:
                return apiCode.map(keyIsFineCodes.contains) == true ? .other : .unauthorized
            // A 403 is usually not about the key: OpenAI sends it for
            // unsupported regions. Only one that names the key is one.
            case 403:
                return apiCode.map(keyRelatedAPICodes.contains) == true ? .unauthorized : .other
            case 402:
                return .quotaExhausted
            case 429:
                // OpenAI answers an exhausted balance with a 429 too, and no
                // amount of waiting fixes that.
                return apiCode == "insufficient_quota" ? .quotaExhausted : .rateLimited(retryAfter: retryAfter)
            case 500...599:
                return .server
            default:
                return .other
            }
        }
    }

    /// The error code, OpenAI's and ElevenLabs' alike, for a key that isn't
    /// accepted.
    static let keyRelatedAPICodes: Set<String> = ["invalid_api_key"]

    /// ElevenLabs' names for an account with no credit left. They count
    /// whatever the status: it has sent one with a 401.
    private static let emptyBalanceCodes: Set<String> = ["quota_exceeded", "insufficient_credits", "payment_required"]

    /// The names for a good key made without a permission the request needs:
    /// ElevenLabs' two, and OpenAI's.
    fileprivate static let missingPermissionCodes: Set<String> = [
        "missing_permissions", "insufficient_permissions", CloudTranscriptionError.missingScopeCode,
    ]

    /// What also comes with a 401 when the key itself is good: a missing
    /// permission, or ElevenLabs' free use that is paused. The message says so.
    private static let keyIsFineCodes = missingPermissionCodes.union(["detected_unusual_activity"])

    /// The ElevenLabs codes that decide something here.
    fileprivate static let elevenLabsCodes = emptyBalanceCodes.union(keyIsFineCodes).union(keyRelatedAPICodes)

    /// Whether the provider said the key itself is wrong. `.unauthorized` is
    /// wider: a 401 that names nothing, or a live session refused at the door,
    /// can also be a good key that isn't allowed this, or not from here. The
    /// card asks to check the key either way; only this calls it rejected.
    static func namesWrongKey(_ cause: CloudTranscriptionError.Cause) -> Bool {
        guard classify(cause) == .unauthorized, case .http(_, _, let apiCode?) = cause else { return false }
        return keyRelatedAPICodes.contains(apiCode)
    }

    /// Whether the key is good but lacks a permission the request needs.
    static func namesMissingPermission(_ cause: CloudTranscriptionError.Cause) -> Bool {
        guard case .http(_, _, let apiCode?) = cause else { return false }
        return missingPermissionCodes.contains(apiCode)
    }

    /// Only the codes that mean this Mac has no usable network. A timeout or
    /// a refused connection can just as well be a slow or unwell server, and
    /// telling the user they're offline when they aren't is worse than the
    /// engine's own "Network error: …".
    static func classify(transport code: URLError.Code) -> TranscriptionFailure {
        switch code {
        case .notConnectedToInternet,
             .cannotFindHost,
             .dnsLookupFailed,
             .dataNotAllowed,
             .internationalRoamingOff:
            return .offline
        default:
            return .other
        }
    }

    /// The failure card's message. `provider` names the service ("OpenAI"),
    /// or nil for a local model; `fallback` is the engine's own message,
    /// which `.modelUnavailable` and `.other` keep.
    func message(provider: String?, fallback: String) -> String {
        let service = provider ?? "The transcription service"
        switch self {
        case .offline:
            return "You're offline. Retry once you're connected, or switch to a model on this Mac."
        case .unauthorized:
            let refusal = "\(service) didn't accept your API key."
            // A live session is refused the same way for a key that is good
            // but was made without that permission.
            guard provider == "ElevenLabs" else { return refusal }
            return "\(refusal) Check that it's right and allows Speech to Text."
        case .rateLimited(let retryAfter):
            guard let wait = retryAfter.map(Self.waitDescription) else {
                return "\(service) is rate-limiting requests. Wait a moment, then retry."
            }
            return "\(service) is rate-limiting requests. Retry in \(wait)."
        case .quotaExhausted:
            return "\(service) says your account is out of credit. Top up, or transcribe with a model on this Mac."
        case .server:
            return "\(service) is having trouble right now. Retry in a moment."
        case .modelUnavailable, .other:
            return fallback
        }
    }

    /// "20s" under a minute, whole minutes (rounded up) past it. Clamped like
    /// `CloudTranscriptionError.retryAfter`, so no value can trap the `Int`.
    static func waitDescription(_ seconds: TimeInterval) -> String {
        let limit = CloudTranscriptionError.maxRetryAfter
        let bounded = seconds.isFinite ? min(max(0, seconds), limit) : limit
        let whole = Int(bounded.rounded(.up))
        guard whole >= 60 else { return "\(max(1, whole))s" }
        return "\((whole + 59) / 60) min"
    }
}
