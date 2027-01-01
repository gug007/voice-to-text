import Foundation

struct TranscriptionFailureHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw TranscriptionFailureHarnessFailure(description: message)
    }
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw TranscriptionFailureHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private let endpoint = URL(string: "https://api.openai.com/v1/audio/transcriptions")!
private let now = Date(timeIntervalSince1970: 1_790_000_000)

private func response(_ status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
    HTTPURLResponse(url: endpoint, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
}

private func openAIBody(code: String?) -> Data {
    let codeField = code.map { "\"\($0)\"" } ?? "null"
    return Data("{\"error\": {\"message\": \"nope\", \"type\": \"x\", \"code\": \(codeField)}}".utf8)
}

private func httpFailure(
    _ status: Int,
    headers: [String: String] = [:],
    code: String? = nil
) -> TranscriptionFailure {
    TranscriptionFailure.classify(
        CloudTranscriptionError.http(response(status, headers: headers), body: openAIBody(code: code), reason: "OpenAI: nope", now: now)
    )
}

private struct EngineError: LocalizedError {
    var errorDescription: String? { "Model load failed: out of memory" }
}

@main
struct TranscriptionFailureHarness {
    static func main() throws {
        try refusedKeysAreUnauthorized()
        try otherForbiddensKeepTheEngineMessage()
        try aMissingModelIsItsOwnFailure()
        try rateLimitsCarryRetryAfter()
        try absurdRetryAftersAreBounded()
        try exhaustedQuotaIsNotARateLimit()
        try groqFailuresClassifyByStatus()
        try elevenLabsFailuresSayWhatIsWrong()
        try elevenLabsWordsAreSafeToShow()
        try serverErrorsAreServer()
        try otherStatusesKeepTheEngineMessage()
        try onlyNoNetworkCodesAreOffline()
        try foreignErrorsAreOther()
        try aKeyWithoutThePermissionIsNotAWrongOne()
        try messagesSayWhatHelps()
        try waitsReadNaturally()
        try describesLikeTheErrorItReplaced()
        print("Transcription failure harness passed")
    }

    private static func refusedKeysAreUnauthorized() throws {
        try expect(httpFailure(401), .unauthorized, "401 is a refused key")
        try expect(httpFailure(401, code: "invalid_api_key"), .unauthorized, "with or without a code")
        try expect(httpFailure(403, code: "invalid_api_key"), .unauthorized, "a 403 that names the key")
    }

    /// OpenAI's 403s are mostly not about the key, and the engine's own
    /// message for them is the useful one.
    private static func otherForbiddensKeepTheEngineMessage() throws {
        try expect(httpFailure(403, code: "unsupported_country_region_territory"), .other, "a region block")
        try expect(httpFailure(403), .other, "an unexplained 403")
    }

    private static func aMissingModelIsItsOwnFailure() throws {
        for status in [400, 403, 404] {
            try expect(httpFailure(status, code: "model_not_found"), .modelUnavailable, "HTTP \(status) for a missing model")
        }
        try expect(httpFailure(404), .other, "a 404 alone is not about a model")
        try expect(TranscriptionFailure.modelUnavailable.message(provider: "OpenAI", fallback: "engine"), "engine",
                   "the engine's words name what to use instead")
        for message in [
            "The model `whisper-1` has been deprecated, learn more here: https://platform.openai.com/docs/deprecations",
            "The model `gpt-4o-transcribe` does not exist or you do not have access to it.",
        ] {
            try expect(CloudTranscriptionError.namesMissingModel(code: nil, message: message), true, message)
        }
        for message in ["Rate limit reached for gpt-4o-transcribe on requests per min", "The model produced invalid content.", nil] {
            try expect(CloudTranscriptionError.namesMissingModel(code: nil, message: message), false, message ?? "no message")
        }
    }

    private static func rateLimitsCarryRetryAfter() throws {
        try expect(httpFailure(429, headers: ["Retry-After": "20"]), .rateLimited(retryAfter: 20), "delta-seconds")
        try expect(httpFailure(429, headers: ["retry-after-ms": "1500"]), .rateLimited(retryAfter: 1.5), "OpenAI's milliseconds")
        try expect(
            httpFailure(429, headers: ["retry-after-ms": "250", "Retry-After": "9"]),
            .rateLimited(retryAfter: 0.25),
            "milliseconds win: they are the precise one"
        )
        let date = "Wed, 28 Jul 2027 07:07:10 GMT"  // 30 s after the `now` below
        try expect(
            TranscriptionFailure.classify(.http(
                status: 429,
                retryAfter: CloudTranscriptionError.retryAfter(
                    milliseconds: nil,
                    header: date,
                    now: Date(timeIntervalSince1970: 1_816_758_400)
                ),
                apiCode: nil
            )),
            .rateLimited(retryAfter: 30),
            "an HTTP date is measured from now"
        )
        try expect(httpFailure(429), .rateLimited(retryAfter: nil), "no header, no promise")
        try expect(httpFailure(429, headers: ["Retry-After": "soon"]), .rateLimited(retryAfter: nil), "garbage is ignored")
        try expect(httpFailure(429, headers: ["Retry-After": "-5"]), .rateLimited(retryAfter: nil), "a negative wait is ignored")
    }

    /// `Double` parses these, and an unchecked one traps when the card turns
    /// it into whole seconds.
    private static func absurdRetryAftersAreBounded() throws {
        let day = CloudTranscriptionError.maxRetryAfter
        try expect(httpFailure(429, headers: ["Retry-After": "inf"]), .rateLimited(retryAfter: nil), "infinity is no answer")
        try expect(httpFailure(429, headers: ["Retry-After": "nan"]), .rateLimited(retryAfter: nil), "nor is NaN")
        try expect(httpFailure(429, headers: ["Retry-After": "1e30"]), .rateLimited(retryAfter: day), "a huge wait is clamped to a day")
        try expect(httpFailure(429, headers: ["retry-after-ms": "inf", "Retry-After": "7"]), .rateLimited(retryAfter: 7), "a non-finite ms header falls back to seconds")
        try expect(httpFailure(429, headers: ["retry-after-ms": "1e40"]), .rateLimited(retryAfter: day), "huge milliseconds are clamped")
        try expect(
            CloudTranscriptionError.retryAfter(milliseconds: nil, header: "Fri, 31 Dec 9999 23:59:59 GMT", now: now) == day,
            true,
            "a far-future date is clamped too"
        )
        try expect(TranscriptionFailure.waitDescription(.infinity), "1440 min", "the wait text never traps")
        try expect(TranscriptionFailure.waitDescription(1e30), "1440 min", "on any value")
        try expect(TranscriptionFailure.waitDescription(-3), "1s", "or a negative one")
        _ = TranscriptionFailure.waitDescription(.nan)
    }

    private static func exhaustedQuotaIsNotARateLimit() throws {
        try expect(
            httpFailure(429, headers: ["Retry-After": "20"], code: "insufficient_quota"),
            .quotaExhausted,
            "an empty balance doesn't refill by waiting"
        )
        try expect(httpFailure(402), .quotaExhausted, "payment required is an empty balance too")
        try expect(httpFailure(429, code: "rate_limit_exceeded"), .rateLimited(retryAfter: nil), "a real rate limit")
    }

    /// Groq answers in OpenAI's envelope, with a lowercase `retry-after` in
    /// seconds — its audio-seconds-per-hour limits can mean minutes — and no
    /// empty-balance code of its own, so its status alone decides.
    private static func groqFailuresClassifyByStatus() throws {
        let groq = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!
        let fallback = "Transcription failed: Groq: nope"
        func failure(_ status: Int, headers: [String: String] = [:], body: String) -> CloudTranscriptionError {
            CloudTranscriptionError.http(
                HTTPURLResponse(url: groq, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!,
                body: Data(body.utf8),
                reason: "Groq: nope",
                now: now
            )
        }

        let limited = failure(
            429,
            headers: ["retry-after": "37"],
            body: #"{"error":{"message":"Rate limit reached for model `whisper-large-v3-turbo` in organization `org_x` on seconds of audio per hour (ASPH): Limit 7200, Used 7190, Requested 30. Please try again in 37s.","type":"seconds","code":"rate_limit_exceeded"}}"#
        )
        try expect(limited.cause, .http(status: 429, retryAfter: 37, apiCode: "rate_limit_exceeded"), "Groq's lowercase retry-after and code are read")
        let limitedFailure = TranscriptionFailure.classify(limited)
        try expect(limitedFailure, .rateLimited(retryAfter: 37), "a Groq 429 is a rate limit, not an empty balance")
        try expect(
            limitedFailure.message(provider: "Groq", fallback: fallback),
            "Groq is rate-limiting requests. Retry in 37s.",
            "the card names Groq and the wait"
        )

        let refused = failure(
            401,
            body: #"{"error":{"message":"Invalid API Key","type":"invalid_request_error","code":"invalid_api_key"}}"#
        )
        try expect(TranscriptionFailure.classify(refused), .unauthorized, "a Groq 401 is a refused key")
        try expect(
            TranscriptionFailure.classify(refused).message(provider: "Groq", fallback: fallback),
            "Groq didn't accept your API key.",
            "the card names Groq"
        )

        try expect(TranscriptionFailure.classify(failure(503, body: "")), .server, "a Groq 5xx is the provider's trouble")
        try expect(TranscriptionFailure.classify(failure(413, body: "")), .other, "too large keeps the engine's message")
        try expect(TranscriptionFailure.classify(failure(498, body: "")), .other, "flex capacity keeps the engine's message")
        try expect(TranscriptionFailure.classify(failure(402, body: "")), .quotaExhausted, "the simulated empty balance")
    }

    private static func elevenLabs(_ status: Int, _ body: String, headers: [String: String] = [:]) -> CloudTranscriptionError {
        CloudTranscriptionError.elevenLabs(
            HTTPURLResponse(
                url: URL(string: "https://api.elevenlabs.io/v1/speech-to-text")!,
                statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
            )!,
            body: Data(body.utf8), apiKey: "sk_secret", now: now
        )
    }

    /// The body as ElevenLabs documents it, with only the names given.
    private static func detail(type: String? = nil, code: String? = nil, status: String? = nil, message: String = "What happened.") -> String {
        let fields = [("type", type), ("code", code), ("status", status), ("message", message), ("request_id", "r1")]
            .compactMap { name, value in value.map { "\"\(name)\": \"\($0)\"" } }
        return "{\"detail\": {\(fields.joined(separator: ", "))}}"
    }

    private static func elevenLabsFailuresSayWhatIsWrong() throws {
        func kind(_ status: Int, _ body: String, headers: [String: String] = [:]) -> TranscriptionFailure {
            TranscriptionFailure.classify(elevenLabs(status, body, headers: headers))
        }
        for body in [
            detail(type: "authentication_error", code: "invalid_api_key", status: "invalid_api_key"),
            detail(status: "invalid_api_key"),
            detail(type: "authentication_error", code: "missing_api_key"),
            "",
        ] {
            try expect(kind(401, body), .unauthorized, "a refused key: \(body)")
        }
        try expect(kind(401, detail(type: "authentication_error", code: "unauthorized", status: "quota_exceeded")), .quotaExhausted,
                   "an empty balance sent as a 401 isn't a wrong key")
        for (status, body) in [
            (401, detail(status: "quota_exceeded")), (400, detail(status: "quota_exceeded")),
            (402, detail(type: "payment_required", code: "insufficient_credits")), (402, ""),
            (429, detail(code: "quota_exceeded")),
        ] {
            try expect(kind(status, body), .quotaExhausted, "HTTP \(status), out of credit: \(body)")
        }

        for body in [detail(type: "authentication_error", code: "unauthorized", status: "invalid_api_key"), "", "{}"] {
            try expect(CloudTranscriptionError.namesMissingPermission(Data(body.utf8)), false, "the key test refuses a bad key: \(body)")
        }
        let paused = elevenLabs(401, detail(status: "detected_unusual_activity", message: "Unusual activity detected."))
        try expect(TranscriptionFailure.classify(paused), .other, "the key itself is fine")
        try expect(paused.localizedDescription, "Transcription failed: ElevenLabs: Unusual activity detected.", "so the card says what ElevenLabs said")
        for body in [
            detail(type: "authentication_error", code: "missing_permissions", message: "The API key you used is missing the permission speech_to_text."),
            detail(status: "missing_permissions"), detail(type: "authorization_error", code: "insufficient_permissions", message: ""),
        ] {
            try expect(CloudTranscriptionError.namesMissingPermission(Data(body.utf8)), true, "the key test takes that key: \(body)")
            for status in [401, 403] {
                let error = elevenLabs(status, body)
                try expect(TranscriptionFailure.classify(error), .other, "HTTP \(status), a key without the permission: \(body)")
                let card = TranscriptionFailure.other.message(provider: "ElevenLabs", fallback: error.localizedDescription)
                try expect(card, "Transcription failed: ElevenLabs: this key can't use Speech to Text. "
                    + "Turn on that permission in your ElevenLabs account, or use another key.", "in words that say what to do")
                try expect(card.count <= 150, true, "that fit the failure card's two lines: \(card.count)")
            }
        }

        for (status, code) in [(404, "model_not_found"), (403, "model_access_denied"), (400, "model_not_found")] {
            let error = elevenLabs(status, detail(type: "not_found", code: code, message: "No model scribe_v3"))
            try expect(TranscriptionFailure.classify(error), .modelUnavailable, "HTTP \(status) \(code)")
            try expect(error.reason, "ElevenLabs: No model scribe_v3. Pick another model in Settings → Models.", "and what to do")
        }

        for code in ["rate_limit_exceeded", "concurrent_limit_exceeded", "system_busy"] {
            try expect(kind(429, detail(type: "rate_limit_error", code: code)), .rateLimited(retryAfter: nil), code)
        }
        try expect(kind(429, detail(code: "system_busy"), headers: ["Retry-After": "12"]), .rateLimited(retryAfter: 12), "with its wait")
        for status in [500, 502, 503, 504] {
            try expect(kind(status, detail(type: "internal_error")), .server, "HTTP \(status)")
        }
        try expect(kind(400, detail(type: "validation_error", code: "invalid_parameters")), .other, "a bad request")
        try expect(kind(422, #"{"detail": [{"loc": ["body", "file"], "msg": "Field required", "type": "missing"}]}"#), .other, "a bad field")
    }

    private static func elevenLabsWordsAreSafeToShow() throws {
        for (status, body, reason) in [
            (400, detail(message: " Audio is too long. "), "Audio is too long."),
            (422, #"{"detail": [{"loc": ["body", "model_id"], "msg": "Field required"}, {"msg": "Bad value"}]}"#,
             "Field required (model_id), Bad value"),
            (404, #"{"detail": "Not Found"}"#, "Not Found"),
            (400, detail(message: ""), "HTTP 400"),
            (400, #"{"detail": {"status": 7}}"#, "HTTP 400"),
            (400, #"{"detail": []}"#, "HTTP 400"),
            (400, #"{"surprise": {"nested": true}}"#, "HTTP 400"),
            (502, "<html>Bad Gateway</html>", "HTTP 502"),
            (500, "", "HTTP 500"),
            (401, detail(message: "Key sk_secret is invalid"), "Key your key is invalid"),
        ] {
            try expect(elevenLabs(status, body).reason, "ElevenLabs: \(reason)", body)
        }
    }

    private static func serverErrorsAreServer() throws {
        for status in [500, 502, 503, 504] {
            try expect(httpFailure(status), .server, "\(status) is the provider's trouble")
        }
    }

    private static func otherStatusesKeepTheEngineMessage() throws {
        try expect(httpFailure(400), .other, "a bad request")
        try expect(httpFailure(404), .other, "an unknown model has its own message")
        try expect(httpFailure(413), .other, "too large")
    }

    private static func onlyNoNetworkCodesAreOffline() throws {
        let transport = { (code: URLError.Code) in
            TranscriptionFailure.classify(CloudTranscriptionError(cause: .transport(code), reason: "Network error: x"))
        }
        for code: URLError.Code in [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff] {
            try expect(transport(code), .offline, "\(code.rawValue) means no network")
        }
        for code: URLError.Code in [.timedOut, .cannotConnectToHost, .networkConnectionLost, .secureConnectionFailed, .cancelled] {
            try expect(transport(code), .other, "\(code.rawValue) can be the server's fault")
        }
        try expect(
            TranscriptionFailure.classify(URLError(.notConnectedToInternet)),
            .offline,
            "a bare URLError is read the same way"
        )
    }

    private static func foreignErrorsAreOther() throws {
        try expect(TranscriptionFailure.classify(EngineError()), .other, "an engine's own error")
        try expect(TranscriptionFailure.classify(CancellationError()), .other, "a cancellation")
    }

    /// OpenAI refuses a key limited to some permissions with the status of a
    /// wrong one. The bodies are the ones people have posted: with its code,
    /// and without.
    private static func aKeyWithoutThePermissionIsNotAWrongOne() throws {
        func cause(_ status: Int, _ code: String, _ message: String) -> CloudTranscriptionError.Cause {
            let body = #"{"error": {"message": "\#(message)", "type": "invalid_request_error", "param": null, "code": \#(code)}}"#
            return CloudTranscriptionError.http(response(status), body: Data(body.utf8), reason: "x").cause
        }
        let message = "You have insufficient permissions for this operation. Missing scopes: model.request."
        for code in [#""missing_scope""#, "null"] {
            let limited = cause(401, code, message)
            try expect(limited, .http(status: 401, retryAfter: nil, apiCode: "missing_scope"), "one name for it, code \(code)")
            try expect(TranscriptionFailure.classify(limited), .other, "not a refused key")
            try expect(TranscriptionFailure.namesMissingPermission(limited), true, "a missing permission")
            try expect(TranscriptionFailure.namesWrongKey(limited), false, "and nothing wrong with the key")
        }
        let body = Data(#"{"error": {"message": "\#(message)", "code": null}}"#.utf8)
        try expect(CloudTranscriptionError.namesMissingPermission(body), true, "Test reads it off the answer")

        let wrong = cause(401, #""invalid_api_key""#, "Incorrect API key provided: sk-4f2a. Insufficient permissions.")
        try expect(TranscriptionFailure.namesWrongKey(wrong), true, "a code is taken at its word")
        try expect(TranscriptionFailure.namesMissingPermission(wrong), false, "whatever the message says")
        let bare = cause(401, "null", "nope")
        try expect(TranscriptionFailure.classify(bare), .unauthorized, "a 401 that says nothing still points at the key")
        try expect(TranscriptionFailure.namesWrongKey(bare), false, "but doesn't say that it is wrong")
        try expect(TranscriptionFailure.namesWrongKey(.transport(.timedOut)), false, "no answer, no verdict")
    }

    private static func messagesSayWhatHelps() throws {
        let fallback = "Transcription failed: OpenAI: nope"
        try expect(
            TranscriptionFailure.unauthorized.message(provider: "ElevenLabs", fallback: fallback),
            "ElevenLabs didn't accept your API key. Check that it's right and allows Speech to Text.",
            "a live session can't tell a bad key from one without the permission"
        )
        try expect(
            TranscriptionFailure.unauthorized.message(provider: "OpenAI", fallback: fallback),
            "OpenAI didn't accept your API key.",
            "names the provider"
        )
        try expect(
            TranscriptionFailure.rateLimited(retryAfter: 20).message(provider: "OpenAI", fallback: fallback),
            "OpenAI is rate-limiting requests. Retry in 20s.",
            "says how long to wait"
        )
        try expect(
            TranscriptionFailure.rateLimited(retryAfter: nil).message(provider: "OpenAI", fallback: fallback),
            "OpenAI is rate-limiting requests. Wait a moment, then retry.",
            "or that it doesn't know"
        )
        try expect(
            TranscriptionFailure.offline.message(provider: "OpenAI", fallback: fallback),
            "You're offline. Retry once you're connected, or switch to a model on this Mac.",
            "suggests a local model"
        )
        try expect(
            TranscriptionFailure.server.message(provider: nil, fallback: fallback),
            "The transcription service is having trouble right now. Retry in a moment.",
            "no provider name to give"
        )
        try expect(
            TranscriptionFailure.quotaExhausted.message(provider: "OpenAI", fallback: fallback),
            "OpenAI says your account is out of credit. Top up, or transcribe with a model on this Mac.",
            "an empty balance points at the two ways out"
        )
        try expect(TranscriptionFailure.other.message(provider: "OpenAI", fallback: fallback), fallback, "other keeps the engine's message")
    }

    private static func waitsReadNaturally() throws {
        try expect(TranscriptionFailure.waitDescription(0.2), "1s", "never zero")
        try expect(TranscriptionFailure.waitDescription(1.5), "2s", "rounded up, so retrying on time works")
        try expect(TranscriptionFailure.waitDescription(59), "59s", "seconds under a minute")
        try expect(TranscriptionFailure.waitDescription(59.5), "1 min", "a minute")
        try expect(TranscriptionFailure.waitDescription(61), "2 min", "minutes rounded up")
    }

    private static func describesLikeTheErrorItReplaced() throws {
        let error = CloudTranscriptionError.http(response(401), body: openAIBody(code: "invalid_api_key"), reason: "OpenAI: Incorrect API key provided.")
        try expect(
            error.localizedDescription,
            "Transcription failed: OpenAI: Incorrect API key provided.",
            "the same sentence the engine always threw"
        )
        try expect(error.cause, .http(status: 401, retryAfter: nil, apiCode: "invalid_api_key"), "status and code are kept")
        for body in ["", "nonsense", "{}", #"{"error": "text"}"#, #"{"error": {"message": "x"}}"#] {
            let error = CloudTranscriptionError.http(response(401), body: Data(body.utf8), reason: "OpenAI: nope")
            try expect(error.cause, .http(status: 401, retryAfter: nil, apiCode: nil), "no code in \(body)")
        }
    }
}
