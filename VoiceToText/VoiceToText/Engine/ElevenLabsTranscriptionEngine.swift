import Foundation
import OSLog

/// Transcribes a finished recording with ElevenLabs' Scribe v3.
///
/// A recording goes up whole, in one request, however long it is: speaker
/// numbers start over in every request, so parts couldn't be put together. The
/// body is streamed from a temporary file, as an hour of audio is 115 MB.
///
/// Only `transcribeTimed`, which conversations and files use, labels who said
/// what. `transcribe` never does: its text is typed into the user's document.
actor ElevenLabsTranscriptionEngine: TranscriptionEngine {
    let modelId: String
    private let endpoint: URL
    private let uploadsFolder: URL

    /// Replaced when its pooled connections may have died: after a request
    /// lost its connection, and after `staleSessionIdleThreshold` without one.
    private var session = makeSession()
    private var lastRequestFinishedAt: Date?

    /// See `OpenAITranscriptionEngine`: past this gap a new handshake costs
    /// less than finding out that a silent connection is gone.
    private nonisolated static let staleSessionIdleThreshold: TimeInterval = 30

    init(
        modelId: String,
        endpoint: URL = URL(string: "https://api.elevenlabs.io/v1/speech-to-text")!,
        uploadsFolder: URL = ElevenLabsTranscriptionEngine.uploadsFolder
    ) {
        self.modelId = modelId
        self.endpoint = endpoint
        self.uploadsFolder = uploadsFolder
    }

    /// Holds a recording while it is sent. Every app of the user's shares the
    /// temporary folder, and the Dev app runs beside the released one, so it
    /// carries this app's own identifier: `removeUploads` must never take a
    /// file the other is still sending.
    nonisolated static let uploadsFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(Bundle.main.bundleIdentifier ?? "VoiceToText").uploads", isDirectory: true)

    /// Deletes the recordings that a quit or a crash in mid-upload left behind.
    /// For launch, before anything is sent, and for quitting.
    nonisolated static func removeUploads(in folder: URL = uploadsFolder) {
        try? FileManager.default.removeItem(at: folder)
    }

    private nonisolated static func makeSession() -> URLSession {
        let config = CloudSession.configuration
        // The whole request, upload included: a ten-hour file is 1.2 GB, which
        // takes hours on a slow line. A request that has stalled ends much
        // sooner (`ScribeRequest.timeout`).
        config.timeoutIntervalForResource = 24 * 60 * 60
        return URLSession(configuration: config)
    }

    nonisolated var isReady: Bool {
        get async { ElevenLabsAPIKey.read() != nil }
    }

    nonisolated var chunksInternally: Bool { true }

    /// The API takes no prompt.
    nonisolated var usesContextPrompt: Bool { false }

    func prepare(progress: PrepareProgress?) async throws {
        progress?(0.5, "Checking API key…")
        guard ElevenLabsAPIKey.read() != nil else {
            throw TranscriptionEngineError.modelLoadFailed(
                "ElevenLabs API key not configured. Add one in Settings → Models."
            )
        }
        progress?(1.0, "Ready")
    }

    func transcribe(
        samples: [Float],
        contextPrompt _: String?,
        progress: TranscribeProgress?
    ) async throws -> String {
        guard let answer = try await transcript(of: samples, labelsSpeakers: false) else { return "" }
        progress?(1, 1)
        return answer.text
    }

    func transcribeTimed(
        samples: [Float],
        contextPrompt _: String?,
        progress: TranscribeProgress?
    ) async throws -> TimedTranscript {
        guard let answer = try await transcript(of: samples, labelsSpeakers: true) else { return TimedTranscript(text: "") }
        progress?(1, 1)
        return answer.conversation
    }

    /// Nil for audio too short to send.
    private func transcript(of samples: [Float], labelsSpeakers: Bool) async throws -> ScribeTranscript? {
        guard let apiKey = ElevenLabsAPIKey.read() else {
            throw TranscriptionEngineError.notReady
        }
        #if DEBUG
        try CloudQuotaSimulation.throwIfEnabled(for: .elevenLabs)
        #endif
        guard samples.count >= ScribeRequest.minimumSamples else { return nil }

        let scribe = ScribeRequest(
            modelId: modelId,
            languageCode: ScribeLanguage.code(TranscriptionDecoderOptions.current.language),
            labelsSpeakers: labelsSpeakers
        )
        let folder = uploadsFolder
        let body = folder.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: body) }
        do {
            try await Self.offActor {
                // Only the user can open it.
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
                )
                try scribe.writeBody(samples: samples, to: body)
            }
        } catch {
            try Task.checkCancellation()
            throw TranscriptionEngineError.transcriptionFailed(
                "Couldn't prepare the audio to send. \(error.localizedDescription)"
            )
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = ScribeRequest.timeout(sampleCount: samples.count)
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue(scribe.contentType, forHTTPHeaderField: "Content-Type")

        let (data, response) = try await upload(request, from: body, size: scribe.bodySize(sampleCount: samples.count))
        guard let http = response as? HTTPURLResponse else {
            throw TranscriptionEngineError.transcriptionFailed("Invalid ElevenLabs response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CloudTranscriptionError.elevenLabs(http, body: data, apiKey: apiKey)
        }
        return try await Self.offActor { try ScribeTranscript.parse(data) }
    }

    /// One retry, on a new session, and only when the connection died with part
    /// of the body still to send: usually a pooled one that had gone stale.
    /// Once the whole body is up it may have been transcribed and billed, so
    /// sending it again is for the user to decide.
    private func upload(_ request: URLRequest, from file: URL, size: Int64) async throws -> (Data, URLResponse) {
        if let last = lastRequestFinishedAt, Date().timeIntervalSince(last) > Self.staleSessionIdleThreshold {
            renewSession()
        }
        defer { lastRequestFinishedAt = Date() }
        let first = Upload()
        do {
            do {
                return try await send(request, from: file, as: first)
            } catch let error as URLError
                where (error.code == .networkConnectionLost || error.code == .timedOut) && first.stoppedShort(of: size) {
                AppLog.engine.warning("ElevenLabs upload broke off (URLError \(error.code.rawValue)); retrying on a new connection")
                renewSession()
                return try await send(request, from: file, as: Upload())
            }
        } catch {
            try Task.checkCancellation()
            let reason = "Network error: \(error.localizedDescription)"
            guard let error = error as? URLError else { throw TranscriptionEngineError.transcriptionFailed(reason) }
            throw CloudTranscriptionError(cause: .transport(error.code), reason: reason)
        }
    }

    /// Creates the task here, on the actor. The async `upload(for:fromFile:)`
    /// leaves the actor first, so another recording's `renewSession` could
    /// come in between, and a task created on a closed session is a crash.
    private func send(_ request: URLRequest, from file: URL, as upload: Upload) async throws -> (Data, URLResponse) {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                upload.start(session.uploadTask(with: request, fromFile: file) { data, response, error in
                    if let data, let response {
                        continuation.resume(returning: (data, response))
                    } else {
                        continuation.resume(throwing: error ?? URLError(.unknown))
                    }
                })
            }
        } onCancel: {
            upload.cancel()
        }
    }

    /// Lets the old session finish what it is sending: another recording's
    /// request may be on it.
    private func renewSession() {
        session.finishTasksAndInvalidate()
        session = Self.makeSession()
    }

    /// Runs `work`, which reads or writes a whole recording, off this actor.
    private nonisolated static func offActor<T: Sendable>(
        _ work: @escaping @Sendable () throws -> T
    ) async throws -> T {
        let task = Task.detached(priority: .userInitiated, operation: work)
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}

/// One request under way.
private nonisolated final class Upload: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var isCancelled = false
    private var bytesSent: Int64?

    func start(_ task: URLSessionTask) {
        task.delegate = self
        let isCancelled = lock.withLock {
            self.task = task
            return self.isCancelled
        }
        task.resume()
        if isCancelled { task.cancel() }
    }

    func cancel() {
        lock.withLock {
            isCancelled = true
            return task
        }?.cancel()
    }

    /// Whether it is certain that not all of the body's `size` bytes went out.
    /// Known once the request has ended.
    func stoppedShort(of size: Int64) -> Bool {
        lock.withLock { bytesSent.map { $0 < size } ?? false }
    }

    /// The one count to trust: a task's own `countOfBytesSent` can stay at 0
    /// for a body the server got whole and then hung up on.
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let sent = metrics.transactionMetrics.map(\.countOfRequestBodyBytesSent).max()
        lock.withLock { bytesSent = sent }
    }
}
