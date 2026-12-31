import Foundation

struct ScribeEngineHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw ScribeEngineHarnessFailure(description: message) }
}

/// Stands in for the Keychain's.
nonisolated enum ElevenLabsAPIKey {
    static let key = "sk_0123456789abcdef"
    static func read() -> String? { key }
}

/// Stands in for the app's, which reads the user's settings.
nonisolated struct TranscriptionDecoderOptions {
    var language: String?
    nonisolated(unsafe) static var current = TranscriptionDecoderOptions(language: nil)
}

/// An HTTP server on this Mac that does one scripted thing per request.
private nonisolated final class StubServer: @unchecked Sendable {
    enum Step {
        case answer(Int, String)
        /// Reads this much of the body, then resets the connection.
        case drop(afterBytes: Int)
        /// Reads the whole body, then resets the connection.
        case dropAfterBody
        /// Reads the whole body and never answers.
        case hang
    }

    struct Request {
        let head: String
        var body = Data()

        func header(_ name: String) -> String? {
            head.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix(name.lowercased() + ": ") }
                .map { String($0.dropFirst(name.count + 2)) }
        }
    }

    let url: URL
    private let socket: Int32
    private let lock = NSLock()
    private var steps: [Step] = []
    private var received: [Request] = []
    private var closedByClient = 0

    var requests: [Request] { lock.withLock { received } }
    /// Requests the client hung up on while they waited for an answer.
    var hangUps: Int { lock.withLock { closedByClient } }

    init() throws {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        self.socket = socket
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(socket, $0, length) == 0 && listen(socket, 16) == 0 && getsockname(socket, $0, &length) == 0
            }
        }
        guard bound else { throw ScribeEngineHarnessFailure(description: "no local port to listen on") }
        url = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/v1/speech-to-text")!
        Thread.detachNewThread { [self] in
            while true {
                let connection = accept(socket, nil, nil)
                guard connection >= 0 else { return }
                var on: Int32 = 1
                setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
                Thread.detachNewThread { [self] in serve(connection) }
            }
        }
    }

    /// Clears what was seen and sets what the next requests get.
    func script(_ steps: Step...) { script(steps) }

    func script(_ steps: [Step]) {
        lock.withLock {
            self.steps = steps
            received = []
            closedByClient = 0
        }
    }

    private func serve(_ connection: Int32) {
        var buffer = Data()
        func read() -> Bool {
            var bytes = [UInt8](repeating: 0, count: 1 << 16)
            let count = recv(connection, &bytes, bytes.count, 0)
            if count > 0 { buffer.append(contentsOf: bytes[..<count]) }
            return count > 0
        }
        while true {
            while buffer.range(of: Data("\r\n\r\n".utf8)) == nil {
                guard read() else { close(connection); return }
            }
            let end = buffer.range(of: Data("\r\n\r\n".utf8))!.upperBound
            var request = Request(head: String(decoding: buffer[..<end], as: UTF8.self))
            buffer = Data(buffer[end...])
            let step = lock.withLock { steps.isEmpty ? .answer(500, "{}") : steps.removeFirst() }
            let size = Int(request.header("Content-Length") ?? "") ?? 0
            var wanted = size
            if case .drop(let bytes) = step { wanted = bytes }
            while buffer.count < wanted {
                guard read() else { break }
            }
            request.body = Data(buffer.prefix(size))
            buffer = Data(buffer.dropFirst(size))
            lock.withLock { received.append(request) }
            switch step {
            case .answer(let status, let json):
                let answer = "HTTP/1.1 \(status) Stub\r\nContent-Type: application/json\r\nContent-Length: \(json.utf8.count)\r\n\r\n\(json)"
                _ = answer.withCString { send(connection, $0, strlen($0), 0) }
            case .drop, .dropAfterBody:
                var reset = linger(l_onoff: 1, l_linger: 0)
                setsockopt(connection, SOL_SOCKET, SO_LINGER, &reset, socklen_t(MemoryLayout<linger>.size))
                close(connection)
                return
            case .hang:
                while read() {}
                lock.withLock { closedByClient += 1 }
                close(connection)
                return
            }
        }
    }
}

/// Drives the app's own engine against `StubServer`.
@main
struct ScribeEngineHarness {
    private static let second = [Float](repeating: 0.25, count: 16_000)

    static func main() async throws {
        defer { try? FileManager.default.removeItem(at: uploads) }
        let server = try StubServer()
        try await nothingIsSavedInTheCache(server)
        try await aDictationIsPlainText(server)
        try await aConversationIsLabeled(server)
        try await theLanguageSettingIsSent(server)
        try await tooShortIsNeverSent(server)
        try await refusalsSayWhatIsWrong(server)
        try await aWholeUploadIsNeverSentTwice(server)
        try await aBrokenUploadIsSentOnceMore(server)
        try await uploadsShareASessionSafely(server)
        try await cancellingStopsTheRequest(server)
        try await whatAQuitLeavesIsRemoved(server)
        print("Scribe engine harness passed")
    }

    /// Not the app's own, where another upload could be under way.
    private static let uploads = FileManager.default.temporaryDirectory
        .appendingPathComponent("scribe-engine-harness-\(UUID().uuidString)", isDirectory: true)

    private static func engine(_ server: StubServer) -> ElevenLabsTranscriptionEngine {
        ElevenLabsTranscriptionEngine(modelId: "scribe_v3", endpoint: server.url, uploadsFolder: uploads)
    }

    private static func leftovers() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: uploads.path)
    }

    /// The files in the caches folder that hold `text`.
    private static func cacheFiles(holding text: String) -> [String] {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(ProcessInfo.processInfo.processName)
        let files = FileManager.default.enumerator(at: caches, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return files.filter { (try? Data(contentsOf: $0))?.range(of: Data(text.utf8)) != nil }.map(\.lastPathComponent)
    }

    private static func wait(until isTrue: () -> Bool) async throws -> Bool {
        for _ in 0..<200 where !isTrue() { try await Task.sleep(for: .milliseconds(50)) }
        return isTrue()
    }

    /// A request on a plain session goes the same way at the same time, to
    /// show that the system does save them, where, and by when.
    private static func nothingIsSavedInTheCache(_ server: StubServer) async throws {
        // The system saves nothing in a home without one.
        try FileManager.default.createDirectory(
            at: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0], withIntermediateDirectories: true
        )
        server.script(
            .answer(200, #"{"text":"Spoken in private."}"#), .answer(200, #"{"text":"Spoken in private."}"#),
            .answer(200, #"{"text":"Spoken on a plain session."}"#)
        )
        _ = try await engine(server).transcribe(samples: second)
        var request = URLRequest(url: server.url)
        request.setValue(ElevenLabsAPIKey.key, forHTTPHeaderField: "xi-api-key")
        _ = try await CloudSession.shared.data(for: request)
        var plain = URLRequest(url: server.url.appendingPathComponent("plain"))
        plain.setValue("sk_plain", forHTTPHeaderField: "xi-api-key")
        _ = try await URLSession(configuration: .default).data(for: plain)

        try expect(try await wait { !cacheFiles(holding: "sk_plain").isEmpty && !cacheFiles(holding: "on a plain session").isEmpty },
                   "a plain session saves the key and the answer")
        try expect(URLCache.shared.cachedResponse(for: plain) != nil, "in memory too")
        for text in [ElevenLabsAPIKey.key, "Spoken in private"] {
            try expect(cacheFiles(holding: text).isEmpty, "\(text) is in \(cacheFiles(holding: text))")
        }
        try expect(URLCache.shared.cachedResponse(for: request) == nil, "nor is there an answer in memory")

        CloudSession.removeSavedRequests()
        try expect(try await wait { ["sk_plain", "on a plain session", "/plain"].allSatisfy { cacheFiles(holding: $0).isEmpty } },
                   "what earlier versions saved is gone from every file: \(cacheFiles(holding: "plain"))")
        try expect(URLCache.shared.cachedResponse(for: plain) == nil, "and from memory")
    }

    /// Quitting in mid-upload runs none of the engine's own clean-up.
    private static func whatAQuitLeavesIsRemoved(_ server: StubServer) async throws {
        server.script(.hang)
        let engine = engine(server)
        let running = Task { try await engine.transcribe(samples: second) }
        while server.requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try expect(try leftovers().count == 1, "the recording is there while it is sent")
        let mode = try FileManager.default.attributesOfItem(atPath: uploads.path)[.posixPermissions] as? Int
        try expect(mode == 0o700, "in a folder only the user can open: \(String(mode ?? 0, radix: 8))")
        ElevenLabsTranscriptionEngine.removeUploads(in: uploads)
        try expect(!FileManager.default.fileExists(atPath: uploads.path), "and gone after a quit or the next launch")
        running.cancel()
        _ = await running.result

        server.script(.answer(200, #"{"text":"Next."}"#))
        let next = try await engine.transcribe(samples: second)
        try expect(next == "Next.", "the folder is made again: \(next)")
        try expect(ElevenLabsTranscriptionEngine.uploadsFolder != uploads, "the app has a folder of its own")
    }

    private static func aDictationIsPlainText(_ server: StubServer) async throws {
        server.script(.answer(200, #"{"language_code":"eng","text":" Hello there. ","words":[]}"#))
        let samples = (0..<600_000).map { Float($0 % 200 - 100) / 100 }
        let text = try await engine(server).transcribe(samples: samples)
        try expect(text == "Hello there.", "the text, trimmed: \(text)")

        try expect(server.requests.count == 1, "one request, got \(server.requests.count)")
        let request = server.requests[0]
        try expect(request.head.hasPrefix("POST /v1/speech-to-text HTTP/1.1\r\n"), request.head)
        try expect(request.header("xi-api-key") == ElevenLabsAPIKey.key, "the key goes in its header")
        let type = request.header("Content-Type") ?? ""
        try expect(type.hasPrefix("multipart/form-data; boundary=Boundary-"), type)
        let boundary = String(type.dropFirst("multipart/form-data; boundary=".count))
        let sent = ScribeRequest(modelId: "scribe_v3", labelsSpeakers: false, boundary: boundary)
        try expect(request.body == sent.head + WAVEncoder.int16LEData(from: samples) + sent.tail,
                   "the body arrives whole, across blocks: \(request.body.count) bytes")
        try expect(Int64(request.body.count) == sent.bodySize(sampleCount: samples.count), "and is the size it is taken to be")
        try expect(try leftovers().isEmpty, "the temporary file is gone")
    }

    private static func aConversationIsLabeled(_ server: StubServer) async throws {
        server.script(.answer(200, """
        {"text":"Hi. Hello.","words":[
          {"text":"Hi.","type":"word","start":0,"end":0.4,"speaker_id":"speaker_0"},
          {"text":" ","type":"spacing","start":0.4,"end":0.9,"speaker_id":"speaker_0"},
          {"text":"Hello.","type":"word","start":0.9,"end":1.4,"speaker_id":"speaker_1"}]}
        """))
        let progress = Parts()
        let transcript = try await engine(server).transcribeTimed(samples: second, contextPrompt: nil) { progress.note($0, $1) }
        try expect(transcript.text == "Speaker 1: Hi.\nSpeaker 2: Hello.", transcript.text)
        try expect(progress.seen == ["1/1"], "one part, when it is done: \(progress.seen)")
        let body = String(decoding: server.requests[0].body.prefix(900), as: UTF8.self)
        try expect(body.contains("name=\"diarize\"\r\n\r\ntrue\r\n"), body)
    }

    private static func theLanguageSettingIsSent(_ server: StubServer) async throws {
        defer { TranscriptionDecoderOptions.current.language = nil }
        for (setting, sent) in [("de", "deu"), ("en-US", nil), ("eu", nil)] as [(String, String?)] {
            TranscriptionDecoderOptions.current.language = setting
            server.script(.answer(200, #"{"text":"Hallo."}"#))
            _ = try await engine(server).transcribe(samples: second)
            let body = String(decoding: server.requests[0].body.prefix(900), as: UTF8.self)
            try expect(body.contains("language_code") == (sent != nil), "\(setting): \(body)")
            if let sent { try expect(body.contains("name=\"language_code\"\r\n\r\n\(sent)\r\n"), body) }
        }
    }

    private static func tooShortIsNeverSent(_ server: StubServer) async throws {
        server.script()
        let short = Array(second.prefix(1_599))
        try expect(try await engine(server).transcribe(samples: short) == "", "under 100 ms there is nothing to say")
        let timed = try await engine(server).transcribeTimed(samples: [], contextPrompt: nil, progress: nil)
        try expect(timed.text == "" && server.requests.isEmpty, "and nothing is sent")
    }

    private static func failure(_ server: StubServer, _ status: Int, _ body: String) async throws -> CloudTranscriptionError {
        server.script(.answer(status, body), .answer(200, #"{"text":"sent again"}"#))
        do {
            let text = try await engine(server).transcribe(samples: second)
            throw ScribeEngineHarnessFailure(description: "HTTP \(status) gave a transcript: \(text)")
        } catch let error as CloudTranscriptionError {
            try expect(server.requests.count == 1, "HTTP \(status) isn't retried")
            try expect(try leftovers().isEmpty, "HTTP \(status) leaves no file")
            return error
        }
    }

    private static func refusalsSayWhatIsWrong(_ server: StubServer) async throws {
        let key = try await failure(server, 401, """
        {"detail":{"type":"authentication_error","code":"unauthorized","message":"Invalid API key","status":"invalid_api_key","request_id":"x"}}
        """)
        try expect(TranscriptionFailure.classify(key) == .unauthorized && key.reason == "ElevenLabs: Invalid API key", key.reason)
        let quota = try await failure(server, 401, """
        {"detail":{"status":"quota_exceeded","message":"This request exceeds your quota of 10000."}}
        """)
        try expect(TranscriptionFailure.classify(quota) == .quotaExhausted, "an empty balance: \(quota.cause)")
        let fields = try await failure(server, 422, """
        {"detail":[{"type":"missing","loc":["body","model_id"],"msg":"Field required"}]}
        """)
        try expect(TranscriptionFailure.classify(fields) == .other && fields.reason == "ElevenLabs: Field required (model_id)", fields.reason)
        let busy = try await failure(server, 429, #"{"detail":{"code":"system_busy","message":"Busy."}}"#)
        try expect(TranscriptionFailure.classify(busy) == .rateLimited(retryAfter: nil), "busy: \(busy.cause)")
        let down = try await failure(server, 503, "<html>Service Unavailable</html>")
        try expect(TranscriptionFailure.classify(down) == .server && down.reason == "ElevenLabs: HTTP 503", down.reason)

        server.script(.answer(200, "<html>"))
        do {
            _ = try await engine(server).transcribe(samples: second)
            throw ScribeEngineHarnessFailure(description: "a page isn't a transcript")
        } catch let error as TranscriptionEngineError {
            try expect(error.localizedDescription == "Transcription failed: Could not parse ElevenLabs response", error.localizedDescription)
        }
    }

    /// The server had all of it, so it may have transcribed and billed it.
    /// Run often: how much was sent is read as the connection dies.
    private static func aWholeUploadIsNeverSentTwice(_ server: StubServer) async throws {
        for round in 1...100 {
            server.script(.dropAfterBody, .answer(200, #"{"text":"sent again"}"#))
            let samples = round.isMultiple(of: 10) ? [Float](repeating: 0.1, count: 2_000_000) : second
            do {
                let text = try await engine(server).transcribe(samples: samples)
                throw ScribeEngineHarnessFailure(description: "round \(round): \(text)")
            } catch let error as CloudTranscriptionError {
                try expect(error.cause == .transport(.networkConnectionLost), "round \(round): \(error.cause)")
                try expect(server.requests.count == 1, "round \(round): \(server.requests.count) requests")
            }
        }
        // On a connection that has already carried a request, too.
        for round in 1...50 {
            server.script(.answer(200, #"{"text":"First."}"#), .dropAfterBody, .answer(200, #"{"text":"sent again"}"#))
            let engine = engine(server)
            _ = try await engine.transcribe(samples: second)
            do {
                let text = try await engine.transcribe(samples: second)
                throw ScribeEngineHarnessFailure(description: "reused, round \(round): \(text)")
            } catch is CloudTranscriptionError {
                try expect(server.requests.count == 2, "reused, round \(round): \(server.requests.count) requests")
            }
        }
        try expect(try leftovers().isEmpty, "and no file is left")
    }

    private static func aBrokenUploadIsSentOnceMore(_ server: StubServer) async throws {
        let long = [Float](repeating: 0.1, count: 16_000 * 600)
        server.script(.drop(afterBytes: 100_000), .answer(200, #"{"text":"Second time."}"#))
        let text = try await engine(server).transcribe(samples: long)
        try expect(text == "Second time." && server.requests.count == 2, "\(text), \(server.requests.count) requests")
        let size = ScribeRequest(modelId: "scribe_v3", labelsSpeakers: false).bodySize(sampleCount: long.count)
        try expect(Int64(server.requests[1].body.count) == size, "whole this time: \(server.requests[1].body.count)")

        server.script(.drop(afterBytes: 100_000), .drop(afterBytes: 100_000), .answer(200, #"{"text":"A third."}"#))
        do {
            let text = try await engine(server).transcribe(samples: long)
            throw ScribeEngineHarnessFailure(description: "sent a third time: \(text)")
        } catch let error as CloudTranscriptionError {
            try expect(error.reason.hasPrefix("Network error: ") && server.requests.count == 2, "\(error.reason), \(server.requests.count) requests")
        }
        try expect(try leftovers().isEmpty, "and no file is left")
    }

    /// Several recordings on one engine, each losing its connection and
    /// renewing the session while the others start and send on it.
    private static func uploadsShareASessionSafely(_ server: StubServer) async throws {
        let long = [Float](repeating: 0.1, count: 16_000 * 300)
        for round in 1...4 {
            let drops = [StubServer.Step](repeating: .drop(afterBytes: 1_000), count: 8)
            server.script(drops + [StubServer.Step](repeating: .answer(200, #"{"text":"Done."}"#), count: 8))
            let engine = engine(server)
            let failures = await withTaskGroup(of: (any Error)?.self) { group in
                for _ in 1...8 {
                    group.addTask {
                        do { _ = try await engine.transcribe(samples: long); return nil } catch { return error }
                    }
                }
                return await group.reduce(into: []) { if let error = $1 { $0.append(error) } }
            }
            // One whose second connection was dropped as well has failed for
            // good; none may be cut off by another's new session.
            for failure in failures {
                let cause = (failure as? CloudTranscriptionError)?.cause
                try expect(cause == .transport(.networkConnectionLost), "round \(round): \(failure)")
            }
            // Eight drops, and an answer for everyone else.
            try expect(server.requests.count == 16 - failures.count,
                       "round \(round): \(server.requests.count) requests, \(failures.count) failures")
        }
        try expect(try leftovers().isEmpty, "and no file is left")
    }

    private static func cancellingStopsTheRequest(_ server: StubServer) async throws {
        server.script(.hang, .answer(200, #"{"text":"sent again"}"#))
        let engine = engine(server)
        let running = Task { try await engine.transcribe(samples: second) }
        while server.requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        running.cancel()
        let started = Date()
        do {
            let text = try await running.value
            throw ScribeEngineHarnessFailure(description: "cancelled, yet: \(text)")
        } catch is CancellationError {
            try expect(Date().timeIntervalSince(started) < 1, "at once")
        }
        for _ in 0..<200 where server.hangUps == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try expect(server.hangUps == 1 && server.requests.count == 1, "the connection is closed and nothing is sent again")
        try expect(try leftovers().isEmpty, "and no file is left")

        server.script(.answer(200, #"{"text":"Next."}"#))
        let next = try await engine.transcribe(samples: second)
        try expect(next == "Next.", "the engine still works: \(next)")

        server.script()
        let early = Task { try await engine.transcribe(samples: [Float](repeating: 0.1, count: 16_000 * 1_200)) }
        early.cancel()
        guard case .failure(let error) = await early.result, error is CancellationError else {
            throw ScribeEngineHarnessFailure(description: "cancelled before it was sent")
        }
        try expect(server.requests.isEmpty, "nothing is sent")
        try expect(try leftovers().isEmpty, "and the half-written file is gone")
    }
}

private nonisolated final class Parts: @unchecked Sendable {
    private let lock = NSLock()
    private var parts: [String] = []
    var seen: [String] { lock.withLock { parts } }
    func note(_ current: Int, _ total: Int) { lock.withLock { parts.append("\(current)/\(total)") } }
}
