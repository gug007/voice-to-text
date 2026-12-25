import AVFoundation
import Foundation
import OSLog

/// Streaming Speech-to-Text engine backed by OpenAI's Realtime API transcription
/// session (`wss://api.openai.com/v1/realtime?intent=transcription`). Audio is
/// streamed in live and the server returns `…input_audio_transcription.delta`
/// (partial preview) and `.completed` (finalized utterance) events.
///
/// OpenAI's realtime input path requires 24 kHz mono PCM16 and does NOT resample,
/// but the app records at 16 kHz — so this engine resamples each chunk to 24 kHz
/// via `AVAudioConverter` before sending. Reuses the OpenAI API key from
/// `OpenAIAPIKey` (no separate credential).
///
/// Two commit modes, keyed off the model (`usesManualCommit`):
/// - Server-VAD models (`gpt-4o-transcribe`, `gpt-live-transcribe`) get a
///   `server_vad` `turn_detection` block; the server auto-commits each utterance
///   as the user speaks, so at finish at most the trailing utterance is still
///   pending.
/// - `gpt-realtime-whisper` does NOT support VAD turn detection: the config must
///   omit `turn_detection`, and audio is only transcribed after an explicit
///   `input_audio_buffer.commit`. Nothing auto-commits, so at finish the engine
///   always commits and waits for the final `completed` event.
///
/// Turn detection is model-dependent, not session-dependent: the realtime-VAD
/// guide states that models supporting VAD default to `server_vad` "while
/// `gpt-realtime-whisper` requires turn detection to be omitted or set to
/// `null`" — it names no other model. `gpt-live-transcribe` is therefore a
/// server-VAD model. That is an inference from a rule stated in the negative, so
/// `sendSessionConfig` also carries a fallback ladder that flips this session to
/// manual commit if the server rejects the VAD config.
///
/// Also implements buffered `transcribe(samples:)` as a one-shot session for the
/// retry path and non-streaming callers (always a manual commit at finish).
///
/// A live session that loses text on the way — a dropped socket, a failed
/// send, a server error, transcripts still owed when the finish window runs
/// out — never hands back what it managed to collect: `finishStream` re-sends
/// the whole take through the buffered path, and throws if that fails too, so
/// the caller keeps the audio for Retry instead of pasting half a sentence.
actor OpenAIRealtimeEngine: StreamingTranscriptionEngine {
    let modelId: String
    private let session: URLSession

    /// Which fields this model accepts (and which it rejects outright).
    private let capabilities: OpenAIModelCapabilities

    /// Seeded per session from `capabilities`, but mutable: if the server
    /// rejects the VAD config the fallback ladder drops to `turn_detection: null`
    /// mid-session, and `finishStream` must then take the always-commit-and-wait
    /// branch or the only utterance never arrives.
    private var usesManualCommit: Bool

    /// Set when the fallback ladder gave up on VAD *mid-session*. Distinct from
    /// `usesManualCommit`: a model that is manual-commit by nature has its whole
    /// take flushed by a caller that knows to wait (`isBufferedSession`), whereas a
    /// downgraded session streamed live with nothing auto-committing, so the
    /// single commit at finish covers the entire recording. That needs the
    /// buffered drain, not the trailing-utterance grace window.
    private var downgradedToManualCommit = false

    /// Config attempts, in the order `downgradeSessionConfig` walks them. Each
    /// rung removes whatever the previous one might have been rejected for.
    private enum SessionConfigStage {
        /// `server_vad` + `prompt` / `keywords` / `languages`.
        case full
        /// `server_vad`, no context fields.
        case minimal
        /// Explicit `turn_detection: null`, no context fields.
        case manualCommit
    }

    private var configStage: SessionConfigStage = .full
    /// Set when the server acknowledges our `session.update`. Until then the
    /// session transcribes nothing, so audio waits (buffered) rather than being
    /// poured into a session that will never answer.
    private var sessionConfigured = false
    /// Clamped `prompt` for this session, combined in `startStream` from the
    /// caller's context and `decoder.initialPrompt`.
    private var sessionPrompt: String?

    // 16 kHz mono Float32 (recorder) → 24 kHz mono Int16 (OpenAI requirement).
    private let inputFormat: AVAudioFormat
    private let outputFormat: AVAudioFormat
    private var converter: AVAudioConverter?

    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    /// Single consumer that resamples + sends buffered audio chunks in order.
    private var senderTask: Task<Void, Never>?
    /// Set in `startStream` before audio begins; read by the `nonisolated`
    /// `feedAudio` on the audio thread (order-preserving `yield`).
    private nonisolated(unsafe) var audioContinuation: AsyncStream<[Float]>.Continuation?

    /// Every item's transcript (or its partial), in the order the items were
    /// committed — not the order their transcripts happened to complete.
    private var transcripts = RealtimeTranscriptOrder()
    private var onLiveText: (@Sendable (String) -> Void)?

    /// What this session still owes — committed buffers whose transcripts
    /// haven't arrived, speech not yet committed, the finishing commit's reply
    /// — and whether any of it was lost.
    private var finish = OpenAIRealtimeFinishTracker()
    /// Set by the buffered `transcribe` so `finishStream` always commits the
    /// trailing buffer and waits for every transcript, rather than returning
    /// immediately (and empty) when no partial has shown up yet: one-shot
    /// sessions feed audio faster than realtime, so the server may still owe
    /// all of them.
    private var isBufferedSession = false
    /// Every sample of a live take, in the order it was sent, so a degraded
    /// session can re-send the whole take. The controller holds the same audio
    /// but `finishStream` has no way to ask for it. Buffered sessions already
    /// have their samples in hand and don't keep a second copy.
    private var takeAudio: [Float] = []
    private var retainsTakeAudio = false
    private var sessionSampleCount = 0
    /// Samples sent since the last `input_audio_buffer.committed` — what the
    /// finish may still be owed, which sizes its wait.
    private var samplesSinceCommit = 0
    private var sessionContextPrompt: String?
    /// Set on the buffered session that re-sends a degraded live take: the
    /// whole re-send, connection included, must end by then.
    private var sessionDeadline: ContinuousClock.Instant?
    /// Set when the receive loop exits — no more events can arrive, so the
    /// config wait should stop instead of running out its cap.
    private var streamClosed = false

    /// Bumped by every `startStream` and `cancelStream`. A torn-down session's
    /// receive loop can still be parked in `task.receive()`; it resumes on the
    /// actor only at the next suspension point, which — because `startStream`
    /// tears down, resets, and *then* awaits the socket handshake — falls
    /// inside the next session's window. Without this fence the dead session's
    /// `streamClosed = true` lands on a healthy socket and silently disables
    /// both the config gate and the finish waits. It also stops a finish wait,
    /// or the re-send behind it, once the caller has cancelled.
    private var sessionGeneration = 0

    /// What a refusal for a missing model says, without "Transcription failed: ".
    private let modelUnavailableReason: String

    /// `closedReason` as for `OpenAITranscriptionEngine`.
    init(modelId: String, closedReason: String? = nil, inputSampleRate: Double = AudioConfig.targetSampleRate) {
        self.modelId = modelId
        self.modelUnavailableReason = closedReason ?? OpenAICompatibleService.openAI.modelUnavailableReason
        let capabilities = OpenAIModelCapabilities.forModel(modelId)
        self.capabilities = capabilities
        self.usesManualCommit = capabilities.realtimeUsesManualCommit
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        self.session = URLSession(configuration: config)
        // These fixed, valid formats never fail to construct.
        self.inputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: inputSampleRate, channels: 1, interleaved: false
        )!
        self.outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true
        )!
    }

    nonisolated var isReady: Bool {
        get async { OpenAIAPIKey.read() != nil }
    }

    func prepare(progress: PrepareProgress?) async throws {
        progress?(0.5, "Checking API key…")
        guard OpenAIAPIKey.read() != nil else {
            throw TranscriptionEngineError.modelLoadFailed(
                "OpenAI API key not configured. Add one in Settings → Models."
            )
        }
        progress?(1.0, "Ready")
    }

    // MARK: - Streaming

    func startStream(
        contextPrompt: String?,
        onLiveText: @escaping @Sendable (String) -> Void
    ) async throws {
        try await openSession(contextPrompt: contextPrompt, onLiveText: onLiveText, deadline: nil)
    }

    /// `deadline` bounds the automatic re-send of a degraded take: once it
    /// passes, the socket is cut (see `enforceDeadline`), which ends a stalled
    /// handshake, a stalled send and the finish wait alike.
    private func openSession(
        contextPrompt: String?,
        onLiveText: @escaping @Sendable (String) -> Void,
        deadline: ContinuousClock.Instant?
    ) async throws {
        guard let apiKey = OpenAIAPIKey.read() else {
            throw TranscriptionEngineError.notReady
        }
        // Before the socket opens: a live take then falls back to buffered
        // recording, as on a real refused handshake, and Finish meets the
        // refusal again in `transcribeBuffered`.
        #if DEBUG
        try CloudQuotaSimulation.throwIfEnabled(for: .openAI)
        #endif

        // Tear down any prior session first so a reused actor never orphans its
        // old socket / receive + sender tasks.
        teardown()

        transcripts = RealtimeTranscriptOrder()
        finish = OpenAIRealtimeFinishTracker()
        isBufferedSession = false
        takeAudio = []
        retainsTakeAudio = true
        sessionSampleCount = 0
        samplesSinceCommit = 0
        sessionContextPrompt = contextPrompt
        sessionDeadline = deadline
        streamClosed = false
        converter = nil
        self.onLiveText = onLiveText
        // Fence the previous session's receive loop out of everything reset here.
        sessionGeneration &+= 1
        let generation = sessionGeneration
        if let deadline { enforceDeadline(deadline, generation: generation) }

        // Reset the config ladder — a previous session may have downgraded it,
        // and the next one deserves a fresh attempt at the best config.
        configStage = .full
        sessionConfigured = false
        usesManualCommit = capabilities.realtimeUsesManualCommit
        downgradedToManualCommit = false
        sessionPrompt = OpenAIModelCapabilities.combinedPrompt(
            initial: TranscriptionDecoderOptions.current.initialPrompt,
            context: contextPrompt
        )

        guard let url = URL(string: "wss://api.openai.com/v1/realtime?intent=transcription") else {
            throw TranscriptionEngineError.transcriptionFailed("Invalid OpenAI Realtime URL")
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let task = session.webSocketTask(with: request)
        self.task = task
        task.resume()
        startReceiveLoop(generation: generation)

        // Configure the transcription session before any audio is sent.
        await sendSessionConfig()
        // The handshake is a suspension point: a cancel, or a newer session,
        // may have torn this one down meanwhile, and must not get it back.
        guard generation == sessionGeneration else { throw Self.supersededError }

        let (audioStream, continuation) = AsyncStream<[Float]>.makeStream(
            bufferingPolicy: .unbounded
        )
        audioContinuation = continuation
        senderTask = Task { [weak self] in
            // Hold audio until the session is confirmed. The stream is unbounded,
            // so waiting buffers rather than drops — and audio sent before the
            // update lands (or after it was rejected) is transcribed by nothing.
            await self?.awaitSessionConfigured()
            for await chunk in audioStream {
                await self?.sendChunkOverSocket(chunk)
            }
        }
        AppLog.dictation.info("OpenAI realtime session opened (model \(self.modelId))")
    }

    nonisolated func feedAudio(_ samples: [Float]) {
        audioContinuation?.yield(samples)
    }

    func finishStream() async throws -> String {
        let session: RealtimeFinishPolicy.Session = isBufferedSession ? .buffered : .live
        let generation = sessionGeneration
        // Throws only when a newer session or a cancel replaced this one
        // mid-wait — the socket is no longer this call's to tear down.
        let settled = try await settleSession()
        guard generation == sessionGeneration else { throw Self.supersededError }
        let take = takeAudio
        let contextPrompt = sessionContextPrompt
        let transport = finish.transport
        teardown()

        switch RealtimeFinishPolicy.action(
            for: settled.degradation,
            session: session,
            hasRetainedTake: !take.isEmpty
        ) {
        case .deliver:
            return settled.text
        case .rerunBuffered:
            let seconds = Double(take.count) / inputFormat.sampleRate
            AppLog.dictation.warning("OpenAI live session incomplete (\(settled.degradation?.summary ?? "", privacy: .public)); re-sending the \(seconds, format: .fixed(precision: 1))s take")
            let deadline = ContinuousClock.now + .milliseconds(RealtimeFinishPolicy.resendBudgetMs)
            return try await transcribeBuffered(samples: take, contextPrompt: contextPrompt, deadline: deadline)
        case .fail(let degradation):
            AppLog.dictation.error("OpenAI realtime session incomplete: \(degradation.summary, privacy: .public)")
            throw RealtimeFinishPolicy.failureError(
                provider: "OpenAI",
                degradation,
                transport: transport,
                modelUnavailableReason: modelUnavailableReason
            )
        }
    }

    /// Drains the audio, commits whatever is still uncommitted, and waits for
    /// every transcript the server owes. Returns what arrived and why it can't
    /// be trusted, if it can't.
    private func settleSession() async throws -> (text: String, degradation: RealtimeDegradation?) {
        let generation = sessionGeneration

        // Stop accepting audio and drain everything captured before flushing.
        audioContinuation?.finish()
        await senderTask?.value
        finish.beginFinish()

        // A buffered session — or a live one the fallback ladder dropped to
        // no-VAD — has the whole take uncommitted, so every transcript may be
        // in flight even with no partial in sight, and there may be several.
        // A live server-VAD session has been committing as the user spoke:
        // only speech the VAD is still inside (or a partial on screen) needs
        // the commit, and a committed-but-untranscribed tail is waited for
        // below either way.
        let wholeTakeOwed = isBufferedSession || downgradedToManualCommit
        if wholeTakeOwed || finish.needsFinishCommit(manualCommit: usesManualCommit, hasPartial: transcripts.hasPartial) {
            finish.finishCommitSent()
            await sendCommit()
        }

        // The wait scales with what is still owed: the whole take for a
        // buffered session, the audio since the last commit for a live one
        // (the whole take again on a manual-commit model, which transcribes
        // only now). The settle window gives a bulk commit's own `committed`
        // time to land before an empty pending count is believed.
        var capMs = isBufferedSession
            ? RealtimeFinishPolicy.bufferedFinishCapMs(sampleCount: sessionSampleCount, sampleRate: inputFormat.sampleRate)
            : RealtimeFinishPolicy.liveFinishCapMs(owedSampleCount: samplesSinceCommit, sampleRate: inputFormat.sampleRate)
        if let sessionDeadline {
            capMs = min(capMs, RealtimeFinishPolicy.milliseconds(until: sessionDeadline))
        }
        let settleMs = wholeTakeOwed ? Self.bulkCommitSettleMs : 0
        var waitedMs = 0
        // A failed utterance doesn't end a live wait: the ones still owed
        // decide between a re-send and "nothing transcribed" — until one has
        // come back, which settles it as a re-send (`resendIsCertain`). A
        // buffered session fails on any degradation, so it has nothing left
        // to wait for.
        func isDone() -> Bool {
            finish.interrupted
                || (isBufferedSession && finish.degradation != nil)
                || finish.resendIsCertain
                || (finish.isSettled && waitedMs >= settleMs)
        }
        while true {
            guard generation == sessionGeneration else { throw Self.supersededError }
            if finish.needsFollowUpCommit {
                finish.finishCommitSent()
                await sendCommit()
                continue
            }
            if isDone() || waitedMs >= capMs { break }
            try? await Task.sleep(for: .milliseconds(Self.finishPollMs))
            waitedMs += Self.finishPollMs
        }
        if !isDone() { finish.finishWindowExpired() }

        let text = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, finish.outcome)
    }

    /// Also stops a finish wait, or the re-send behind it, that is still
    /// running for this engine: the generation bump makes it throw.
    func cancelStream() async {
        sessionGeneration &+= 1
        teardown()
        transcripts = RealtimeTranscriptOrder()
    }

    // MARK: - Buffered fallback (retry / non-streaming callers)

    func transcribe(
        samples: [Float],
        contextPrompt: String?,
        progress: TranscribeProgress?
    ) async throws -> String {
        try await transcribeBuffered(samples: samples, contextPrompt: contextPrompt, deadline: nil)
    }

    private func transcribeBuffered(
        samples: [Float],
        contextPrompt: String?,
        deadline: ContinuousClock.Instant?
    ) async throws -> String {
        try await openSession(contextPrompt: contextPrompt, onLiveText: { _ in }, deadline: deadline)
        // Before any audio is fed: the sender only runs once chunks arrive.
        isBufferedSession = true
        retainsTakeAudio = false
        // ~200 ms per chunk at the input rate.
        let chunkSize = max(1, Int(inputFormat.sampleRate) / 5)
        var index = 0
        while index < samples.count {
            let end = min(index + chunkSize, samples.count)
            feedAudio(Array(samples[index..<end]))
            index = end
        }
        return try await finishStream()
    }

    // MARK: - Send

    private func sendSessionConfig() async {
        guard let task else {
            finish.sendFailed("no open connection")
            return
        }
        let generation = sessionGeneration

        var transcription: [String: Any] = ["model": modelId]
        // Context fields only on the first rung: they are the most likely reason
        // for a rejection (an over-long prompt, a `<`/`>`/CR/LF in a keyword, or
        // a language code the server doesn't accept all reject the whole update),
        // so the first downgrade drops them wholesale.
        if configStage == .full {
            // Only the models wired up with `prompt` support opt in — see
            // `sendsRealtimePrompt`. The realtime models that shipped earlier
            // keep the exact `session.update` payload they always sent.
            if capabilities.sendsRealtimePrompt, let sessionPrompt {
                transcription["prompt"] = sessionPrompt
            }
            let opts = TranscriptionDecoderOptions.current
            // The vocabulary goes only in `keywords`: every model sent a
            // realtime `prompt` takes them too, so the prompt stays as it was.
            let keywords = capabilities.keywords(from: opts.keywords, vocabulary: opts.vocabulary)
            if !keywords.isEmpty { transcription["keywords"] = keywords }
            if capabilities.usesPluralLanguages,
               let code = OpenAIModelCapabilities.validatedLanguageCode(opts.language) {
                transcription["languages"] = [code]
            }
        }
        // `delay` is deliberately never sent: the guide shows it on a
        // transcription session while the API reference scopes it to
        // `gpt-realtime-whisper` in GA sessions, and an unsupported field rejects
        // the entire update.

        var input: [String: Any] = [
            "format": ["type": "audio/pcm", "rate": 24_000],
            "transcription": transcription,
        ]
        switch configStage {
        case .full, .minimal:
            // Manual-commit models reject a `turn_detection` block — omit the key
            // entirely so the server transcribes only on explicit commits.
            if !usesManualCommit {
                input["turn_detection"] = [
                    "type": "server_vad",
                    "threshold": 0.5,
                    "prefix_padding_ms": 300,
                    "silence_duration_ms": 500,
                ]
            }
        case .manualCommit:
            // Last rung: say `null` explicitly rather than omitting the key, so a
            // server that distinguishes "absent" from "null" still lands on no-VAD.
            input["turn_detection"] = NSNull()
        }

        let payload: [String: Any] = [
            "type": "session.update",
            "session": [
                "type": "transcription",
                "audio": ["input": input],
            ],
        ]
        guard let json = Self.encode(payload) else { return }
        do {
            try await task.send(.string(json))
        } catch {
            guard generation == sessionGeneration else { return }
            recordSendFailure(error, on: task)
        }
    }

    /// Blocks the sender task until the server confirms the session config, the
    /// socket dies, or the wait cap expires. Bounded on purpose: a server that
    /// never answers must cost one short stall, not the whole take.
    private func awaitSessionConfigured() async {
        var waitedMs = 0
        while !sessionConfigured, !streamClosed, !Task.isCancelled,
              waitedMs < Self.sessionConfigWaitMs {
            try? await Task.sleep(for: .milliseconds(Self.sessionConfigPollMs))
            waitedMs += Self.sessionConfigPollMs
        }
        if !sessionConfigured, !streamClosed, !Task.isCancelled {
            AppLog.dictation.warning(
                "OpenAI realtime session not confirmed within \(Self.sessionConfigWaitMs) ms; streaming audio anyway"
            )
        }
    }

    /// The server rejected a `session.update` that was never acknowledged, so the
    /// session as configured transcribes nothing. Step one rung down the ladder
    /// and resend; after the last rung, record the server's own message so the
    /// finish fails with it instead of an empty transcript. Until a rung is
    /// accepted, a drop or a failed send also fails with that message.
    private func downgradeSessionConfig(rejection message: String) {
        finish.configRejected(message)
        let next: SessionConfigStage?
        switch configStage {
        case .full: next = .minimal
        case .minimal: next = .manualCommit
        case .manualCommit: next = nil
        }
        guard let next else {
            AppLog.dictation.error("OpenAI realtime session config rejected at every fallback; giving up")
            finish.serverError(message)
            return
        }
        configStage = next
        if next == .manualCommit {
            // Nothing will auto-commit from here on, so `finishStream` has to
            // flush and wait even when no partial ever surfaced — and because
            // this session has been streaming live all along, that one commit
            // covers the whole recording rather than a trailing utterance.
            usesManualCommit = true
            downgradedToManualCommit = true
        }
        AppLog.dictation.warning("Retrying OpenAI realtime session config on a reduced fallback")
        Task { [weak self] in
            await self?.sendSessionConfig()
        }
    }

    private func sendChunkOverSocket(_ samples: [Float]) async {
        guard !samples.isEmpty else { return }
        // Kept before the send, so a take whose socket died is still whole.
        if retainsTakeAudio { takeAudio.append(contentsOf: samples) }
        sessionSampleCount += samples.count
        samplesSinceCommit += samples.count
        guard let task else { return }
        // A buffered session fails on any degradation — its input already is
        // the whole take — so once one is recorded, the rest of the audio
        // would only be sent to a server that has refused it or lost it.
        if isBufferedSession, finish.degradation != nil { return }
        guard let base64 = resampleToPCM16Base64(samples) else {
            finish.sendFailed("audio couldn't be resampled to 24 kHz")
            return
        }
        let payload: [String: Any] = [
            "type": "input_audio_buffer.append",
            "audio": base64,
        ]
        guard let json = Self.encode(payload) else { return }
        do {
            try await task.send(.string(json))
        } catch {
            recordSendFailure(error, on: task)
        }
    }

    private func sendCommit() async {
        guard let task else {
            finish.sendFailed("no open connection")
            return
        }
        guard let json = Self.encode(["type": "input_audio_buffer.commit"]) else { return }
        do {
            try await task.send(.string(json))
        } catch {
            recordSendFailure(error, on: task)
        }
    }

    // MARK: - Receive

    private func startReceiveLoop(generation: Int) {
        receiveTask = Task { [weak self] in
            await self?.receiveLoop(generation: generation)
        }
    }

    /// `generation` is the session this loop belongs to. Every write below is
    /// fenced on it still being the live one: `task.receive()` resumes whenever
    /// the actor next yields, which for a torn-down socket is typically already
    /// inside the *next* session (see `sessionGeneration`).
    private func receiveLoop(generation: Int) async {
        guard let task, generation == sessionGeneration else { return }
        var failure: Error?
        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                guard generation == sessionGeneration else { return }
                switch message {
                case .string(let text): handleMessage(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) { handleMessage(text) }
                @unknown default: break
                }
            } catch {
                AppLog.dictation.error("OpenAI realtime receive loop ended: \(error.localizedDescription)")
                failure = error
                break
            }
        }
        guard generation == sessionGeneration else { return }
        streamClosed = true
        // A handshake the server refused (a bad key, a rate limit, an empty
        // balance) surfaces here as a failed receive; its HTTP status says which.
        noteHandshakeRefusal(of: task)
        finish.connectionClosed(transport: (failure as? URLError)?.code)
    }

    /// A send that failed because the server refused the handshake is that
    /// refusal, not a network problem worth a re-send.
    private func recordSendFailure(_ error: Error, on task: URLSessionWebSocketTask) {
        if noteHandshakeRefusal(of: task) { return }
        finish.sendFailed(error.localizedDescription, transport: (error as? URLError)?.code)
    }

    @discardableResult
    private func noteHandshakeRefusal(of task: URLSessionWebSocketTask) -> Bool {
        guard let response = task.response as? HTTPURLResponse,
              let refusal = RealtimeRefusal.handshake(response: response) else { return false }
        finish.refused(refusal, "HTTP \(response.statusCode)")
        return true
    }

    private func handleMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }

        switch type {
        case "session.created", "session.updated",
             "transcription_session.created", "transcription_session.updated":
            // Only `.updated` confirms our config landed — `.created` is the
            // server's greeting and arrives before the update is even read. Any
            // error seen before this point was a config rejection the ladder
            // answered, so none of them counts against the take.
            if type.hasSuffix(".updated") {
                sessionConfigured = true
                finish.configAccepted()
            }
            AppLog.dictation.info("OpenAI realtime session ready (\(type))")
        case "input_audio_buffer.speech_started":
            finish.speechStarted()
        case "conversation.item.input_audio_transcription.delta":
            if let delta = obj["delta"] as? String {
                transcripts.delta(itemID: Self.itemID(in: obj), delta)
                emitLiveText()
            }
        case "input_audio_buffer.committed":
            transcripts.committed(
                itemID: Self.itemID(in: obj),
                previousItemID: obj["previous_item_id"] as? String
            )
            samplesSinceCommit = 0
            finish.bufferCommitted()
        case "conversation.item.input_audio_transcription.completed":
            transcripts.completed(
                itemID: Self.itemID(in: obj, fallback: UUID().uuidString),
                transcript: obj["transcript"] as? String ?? ""
            )
            finish.transcriptCompleted()
            emitLiveText()
        case "error", "conversation.item.input_audio_transcription.failed":
            let error = obj["error"] as? [String: Any]
            let message = error?["message"] as? String
            let err = message ?? type
            let code = error?["code"] as? String
            let errorType = error?["type"] as? String
            // Verbatim: for a rejected `session.update` this is the only
            // diagnostic there is — the server never says which field it disliked
            // anywhere else.
            AppLog.dictation.error("OpenAI realtime error (\(errorType ?? "-", privacy: .public)/\(code ?? "-", privacy: .public)): \(err)")
            if type == "conversation.item.input_audio_transcription.failed" {
                // One utterance's failure can still name a refusal — an empty
                // balance is reported per item when the socket was let in.
                transcripts.failed(itemID: Self.itemID(in: obj, fallback: UUID().uuidString))
                finish.transcriptFailed(
                    err,
                    refusal: RealtimeRefusal.openAI(type: errorType, code: code, message: message)
                )
            } else if code == "input_audio_buffer_commit_empty" {
                // The finishing commit found nothing left — an answer, not a loss.
                finish.commitFoundEmptyBuffer()
            } else if let refusal = sessionConfigured
                ? RealtimeRefusal.openAI(type: errorType, code: code, message: message)
                : RealtimeRefusal.openAIBeforeConfig(
                    type: errorType, code: code, message: message, param: error?["param"] as? String
                ) {
                // Not a config problem the ladder could fix, and not one a
                // re-send could either.
                finish.refused(refusal, err)
            } else if !sessionConfigured {
                // An error before the session was ever confirmed is a rejected
                // config, not a failed utterance: retry on a reduced one instead
                // of streaming into a session that will never transcribe.
                downgradeSessionConfig(rejection: err)
            } else {
                finish.serverError(err)
            }
        default:
            break // speech_stopped, item.created, etc.
        }
    }

    private func emitLiveText() {
        onLiveText?(liveText)
    }

    private var liveText: String {
        transcripts.text
    }

    private func enforceDeadline(_ deadline: ContinuousClock.Instant, generation: Int) {
        Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            await self?.deadlinePassed(generation: generation)
        }
    }

    /// Marks the session timed out and cuts the socket, so every wait on it —
    /// the handshake, the sender's drain, the finish — ends now.
    private func deadlinePassed(generation: Int) {
        guard generation == sessionGeneration, task != nil else { return }
        AppLog.dictation.warning("OpenAI re-send ran out of time; giving up on it")
        finish.finishWindowExpired()
        task?.cancel(with: .goingAway, reason: nil)
    }

    /// The event's `item_id`. Every transcription event carries one; the
    /// fallback only keeps a malformed event from landing in another item.
    private nonisolated static func itemID(in event: [String: Any], fallback: String = "unidentified") -> String {
        event["item_id"] as? String ?? fallback
    }


    private func teardown() {
        audioContinuation?.finish()
        audioContinuation = nil
        senderTask?.cancel()
        senderTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        onLiveText = nil
        takeAudio = []
        retainsTakeAudio = false
    }

    // MARK: - Resampling + encoding

    /// 16 kHz mono Float32 → 24 kHz mono Int16 (little-endian) → base64.
    /// One stateful `AVAudioConverter` per session preserves SRC filter state
    /// across chunks (mirrors `AudioRecorder`'s capture-side conversion).
    private func resampleToPCM16Base64(_ samples: [Float]) -> String? {
        guard !samples.isEmpty else { return nil }
        if converter == nil {
            converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        }
        guard let converter,
              let inBuffer = AVAudioPCMBuffer(
                  pcmFormat: inputFormat, frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let channel = inBuffer.floatChannelData else { return nil }
        inBuffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            channel[0].update(from: src.baseAddress!, count: samples.count)
        }

        let ratio = outputFormat.sampleRate / inputFormat.sampleRate
        let outCapacity = AVAudioFrameCount(Double(samples.count) * ratio) + 64
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outCapacity) else {
            return nil
        }

        var error: NSError?
        var consumed = false
        let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return inBuffer
        }
        guard status != .error, let int16 = outBuffer.int16ChannelData else { return nil }
        let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
        return Data(bytes: int16[0], count: byteCount).base64EncodedString()
    }

    private nonisolated static func encode(_ payload: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private nonisolated static let finishPollMs = 50
    /// Cap on holding audio while waiting for `session.updated`, sized to cover
    /// the whole fallback ladder (each rung is one round trip) without letting a
    /// silent server turn into a visible recording stall.
    private nonisolated static let sessionConfigWaitMs = 2_000
    private nonisolated static let sessionConfigPollMs = 25
    /// Buffered sessions: minimum wait so the manual commit's `committed`
    /// event can arrive before an empty pending count is trusted.
    private nonisolated static let bulkCommitSettleMs = 1_000

    private nonisolated static var supersededError: TranscriptionEngineError {
        .transcriptionFailed("The OpenAI realtime session was cancelled or replaced before it finished.")
    }
}
