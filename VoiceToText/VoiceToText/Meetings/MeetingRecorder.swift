import AVFoundation
import CoreAudio
import CoreMedia
import Foundation
import OSLog
import ScreenCaptureKit

/// Records a long meeting by capturing **system audio + microphone** through
/// ScreenCaptureKit, converting both to 16 kHz mono Float, mixing them, and
/// streaming the result to a WAV on disk (so an hour-long session never sits in
/// RAM). Runs entirely in the background — capture is independent of which app
/// is frontmost.
///
/// `@unchecked Sendable` (like `AudioRecorder`): all audio buffers are handled
/// on a single serial queue, and the cross-actor callbacks hop to the main
/// actor explicitly. Requires Screen Recording permission.
final class MeetingRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    /// Perceptual mic+system level (0…1) for the live indicator, on the main actor.
    var onLevel: (@MainActor @Sendable (Double) -> Void)?
    /// Fired if the OS tears the stream down mid-recording (permission revoked,
    /// display reconfigured, …) or the WAV writer fails, so the controller can
    /// stop and save what was captured.
    var onStopWithError: (@MainActor @Sendable (Error) -> Void)?
    /// Fired when the microphone stops delivering audio while the other side
    /// still does, and with nil when it is back.
    var onMicrophoneLoss: (@MainActor @Sendable (MicrophoneLoss?) -> Void)?

    private let sampleRate = Int(AudioConfig.targetSampleRate)
    private let processingQueue = DispatchQueue(label: "MeetingRecorder.audio")
    private let targetFormat: AVAudioFormat

    private var stream: SCStream?
    private var writer: StreamingWAVWriter?

    // Per-source conversion state (touched only on processingQueue).
    private var systemConverter: AVAudioConverter?
    private var systemSourceFormat: AVAudioFormat?
    private var micConverter: AVAudioConverter?
    private var micSourceFormat: AVAudioFormat?

    // Mix FIFOs (touched only on processingQueue): paired by arrival order.
    private var micQueue: [Float] = []
    private var systemQueue: [Float] = []
    /// When the newest sample in each FIFO ended, on the clock screen video's
    /// frames are dated by (touched only on processingQueue).
    private var micEnd = CMTime.invalid
    private var systemEnd = CMTime.invalid
    /// Fills in for a microphone that stops, so the FIFOs stay in step
    /// (touched only on processingQueue).
    private var continuity = MicrophoneContinuity(sampleRate: AudioConfig.targetSampleRate)
    /// The microphone this recording started with (touched only on
    /// processingQueue).
    private var microphoneName: String?
    /// Takes the mix for a screen video's soundtrack (touched only on
    /// processingQueue). Nil for an audio-only conversation.
    private var video: ScreenVideoRecorder?
    /// Latches the writer's failure so it's reported once, not per buffer
    /// (touched only on processingQueue).
    private var reportedWriteFailure = false

    private var lastLevelEmitNs: UInt64 = 0
    private static let minLevelIntervalNs: UInt64 = 33_000_000  // ~30 Hz
    /// If one source stalls while the other backs up beyond this, flush the
    /// backed-up side alone so a dead stream can't grow a FIFO unbounded or
    /// stall the whole recording.
    private var starveThresholdSamples: Int { sampleRate * 3 }

    override init() {
        targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: AudioConfig.targetSampleRate,
            channels: 1,
            interleaved: false
        )!
        super.init()
    }

    // MARK: - Lifecycle

    /// Begins capture, writing the mixed audio to `outputURL`. Throws if Screen
    /// Recording permission is missing or no display is available. Returns the
    /// name of the microphone being recorded, if it has one.
    func start(outputURL: URL) async throws -> String? {
        // Started first so the HAL lookup overlaps the shareable-content one.
        async let microphoneLookup = Self.resolveMicrophone()
        let content = try await SCShareableContent.current
        guard let display = content.displays.first else {
            throw MeetingRecorderError.noDisplayAvailable
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.sampleRate = sampleRate
        config.channelCount = 1
        // Don't capture our own output (e.g. History playback) — avoids feedback.
        config.excludesCurrentProcessAudio = true
        // We only consume audio (no screen output is registered), but the
        // configuration still carries video settings — keep them tiny and slow
        // so the unused video path costs almost nothing.
        config.width = 128
        config.height = 128
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let microphone = await microphoneLookup
        if #available(macOS 15.0, *) {
            config.captureMicrophone = true
            // `nil` is ScreenCaptureKit's own default: the system default input.
            config.microphoneCaptureDeviceID = microphone.pinnedUID
        }

        let writer = try StreamingWAVWriter(url: outputURL, sampleRate: sampleRate)
        processingQueue.sync {
            self.writer = writer
            self.micQueue.removeAll(keepingCapacity: true)
            self.systemQueue.removeAll(keepingCapacity: true)
            self.micEnd = .invalid
            self.systemEnd = .invalid
            self.continuity = MicrophoneContinuity(sampleRate: AudioConfig.targetSampleRate)
            self.microphoneName = microphone.name
            self.video = nil
            self.reportedWriteFailure = false
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: processingQueue)
        if #available(macOS 15.0, *) {
            try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: processingQueue)
        }
        do {
            try await stream.startCapture()
        } catch {
            processingQueue.sync { self.writer?.discard(); self.writer = nil }
            throw error
        }
        // self.stream is only ever read/written on processingQueue so stop()/
        // cancel() can't race it off the main actor.
        processingQueue.sync { self.stream = stream }
        AppLog.audio.info("Meeting recording started → \(outputURL.lastPathComponent, privacy: .public)")
        return microphone.name
    }

    /// Feeds the mix to `video` from here on, as its soundtrack.
    func attach(video: ScreenVideoRecorder) {
        processingQueue.async { self.video = video }
    }

    /// Stops capture, flushes the mix, and finalizes the WAV. Returns the
    /// playable file URL plus its duration in seconds, or nil if nothing was
    /// captured or the file couldn't be finalized (it's left in place then).
    /// Also the salvage path after the stream stopped on its own or the writer
    /// failed — whatever reached the disk is kept.
    func stop() async -> (url: URL, duration: Double)? {
        defer { LiveAudioHub.shared.endSession() }
        guard let stream = takeStream() else { return nil }
        // Throws when the stream already stopped with an error — there's nothing
        // left to stop then, and the flush + finalize below must still run.
        try? await stream.stopCapture()
        // stopCapture has returned → no more sample callbacks can arrive, so the
        // final flush + finalize on the (now idle) processing queue is race-free.
        return processingQueue.sync {
            flushRemaining()
            video = nil
            guard let writer else { return nil }
            self.writer = nil
            let duration = writer.durationSeconds
            if let url = writer.finalize() { return (url, duration) }
            // finalize() couldn't patch the header (the disk failing again), yet
            // the whole samples are on disk. Size the header from the file, as
            // launch-time recovery does, rather than lose the conversation.
            guard writer.totalSamples > 0,
                  StreamingWAVWriter.repairHeaderInPlace(at: writer.url) else { return nil }
            return (writer.url, duration)
        }
    }

    /// The microphone picked in Settings, as the UID ScreenCaptureKit takes —
    /// the same CoreAudio device UID the dictation recorder binds — when it is
    /// connected; `nil` to follow the system default, including when the
    /// pinned mic is unplugged, so a conversation never fails to start over it.
    /// With it, the name of whichever of the two that is.
    ///
    /// Detached: the lookup is a HAL read, which can block for seconds, and
    /// this async method otherwise runs on its caller's executor — the main
    /// actor.
    private static func resolveMicrophone() async -> (pinnedUID: String?, name: String?) {
        await Task.detached(priority: .userInitiated) {
            let pinned = InputDeviceCatalog.resolvePinnedInput(logMissingFor: "the conversation").pinned
            if let pinned {
                AppLog.audio.notice("Conversation microphone: pinned uid=\(pinned.uid, privacy: .public)")
            }
            let device = pinned?.device ?? InputDeviceCatalog.defaultInputDevice()
            let name = device.flatMap { InputDeviceCatalog.stringProperty($0, kAudioObjectPropertyName) }
            return (pinned?.uid, MicrophonePreference.normalized(name))
        }.value
    }

    /// Atomically reads and clears the active stream on the serial queue, so
    /// stop()/cancel() can't race it off the main actor.
    private func takeStream() -> SCStream? {
        processingQueue.sync {
            let current = stream
            stream = nil
            return current
        }
    }

    /// Stops capture and deletes the partial file (cancelled recording).
    func cancel() async {
        defer { LiveAudioHub.shared.endSession() }
        guard let stream = takeStream() else {
            processingQueue.sync { writer?.discard(); writer = nil; video = nil }
            return
        }
        try? await stream.stopCapture()
        processingQueue.sync {
            writer?.discard()
            writer = nil
            video = nil
            micQueue.removeAll(keepingCapacity: false)
            systemQueue.removeAll(keepingCapacity: false)
        }
    }

    // MARK: - SCStreamOutput (processingQueue)

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        let wasLost = continuity.isLost
        switch type {
        case .audio:
            if let samples = convertToTarget(sampleBuffer, isMic: false) {
                systemQueue.append(contentsOf: samples)
                systemEnd = Self.endTime(of: sampleBuffer)
                let silence = continuity.systemArrived(
                    count: samples.count,
                    from: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
                )
                micQueue.append(contentsOf: repeatElement(0, count: silence))
                drainMix()
            }
        case .microphone:
            if let samples = convertToTarget(sampleBuffer, isMic: true) {
                micEnd = Self.endTime(of: sampleBuffer)
                let adjustment = continuity.microphoneArrived(
                    count: samples.count,
                    from: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds,
                    to: micEnd.seconds
                )
                micQueue.append(contentsOf: repeatElement(0, count: adjustment.silence))
                micQueue.append(contentsOf: samples.dropFirst(adjustment.dropped))
                drainMix()
            }
        default:
            break
        }
        if continuity.isLost != wasLost { reportMicrophoneLoss() }
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        AppLog.audio.error("Meeting stream stopped with error: \(error.localizedDescription, privacy: .public)")
        LiveAudioHub.shared.endSession()
        let callback = onStopWithError
        Task { @MainActor in callback?(error) }
    }

    // MARK: - Mixing (processingQueue)

    private func drainMix() {
        let paired = min(micQueue.count, systemQueue.count)
        if paired > 0 {
            var mixed = [Float](repeating: 0, count: paired)
            for index in 0..<paired {
                mixed[index] = max(-1.0, min(1.0, micQueue[index] + systemQueue[index]))
            }
            // Dated by the system audio alone: the two sources start a moment
            // apart, and switching between their clocks would show up in a
            // screen video as sound that keeps jumping.
            let time = startTime(of: systemQueue, endingAt: systemEnd)
            micQueue.removeFirst(paired)
            systemQueue.removeFirst(paired)
            emit(mixed, at: time)
        }
        // One source fell behind: don't let the other back up forever. System
        // audio still waiting for a stalled microphone isn't backed up: silence
        // comes for it, and writing it here too would put the microphone late.
        let backlog = systemQueue.count - continuity.unfilled
        if micQueue.isEmpty, backlog > starveThresholdSamples {
            emit(Array(systemQueue.prefix(backlog)), at: startTime(of: systemQueue, endingAt: systemEnd))
            systemQueue.removeFirst(backlog)
        } else if systemQueue.isEmpty, micQueue.count > starveThresholdSamples {
            emit(micQueue, at: startTime(of: micQueue, endingAt: micEnd))
            micQueue.removeAll(keepingCapacity: true)
        }
    }

    /// Final flush on stop: pair what's left, then append the unpaired tail of
    /// whichever side ran longer so no captured audio is dropped.
    private func flushRemaining() {
        drainMix()
        if !micQueue.isEmpty {
            emit(micQueue, at: startTime(of: micQueue, endingAt: micEnd))
            micQueue.removeAll(keepingCapacity: false)
        }
        if !systemQueue.isEmpty {
            emit(systemQueue, at: startTime(of: systemQueue, endingAt: systemEnd))
            systemQueue.removeAll(keepingCapacity: false)
        }
    }

    /// `time` is when the first of `samples` was captured.
    private func emit(_ samples: [Float], at time: CMTime) {
        guard !samples.isEmpty else { return }
        writer?.append(samples)
        video?.append(samples: samples, at: time)
        reportWriteFailureIfNeeded()
        emitLevelIfNeeded(samples)
        LiveAudioHub.shared.submit(samples)
    }

    /// When the oldest sample waiting in a FIFO was captured, given when its
    /// newest one ended.
    private func startTime(of queue: [Float], endingAt end: CMTime) -> CMTime {
        end - CMTime(value: CMTimeValue(queue.count), timescale: CMTimeScale(sampleRate))
    }

    private static func endTime(of sampleBuffer: CMSampleBuffer) -> CMTime {
        CMSampleBufferGetPresentationTimeStamp(sampleBuffer) + CMSampleBufferGetDuration(sampleBuffer)
    }

    /// The writer drops every buffer after its first failed write, so a
    /// recording that kept running would show a live clock over audio that's
    /// being thrown away. Stop through the same path as a stream error instead.
    private func reportWriteFailureIfNeeded() {
        guard !reportedWriteFailure, let failure = writer?.failure else { return }
        reportedWriteFailure = true
        AppLog.audio.error("Meeting WAV write failed: \(failure.localizedDescription, privacy: .public)")
        let callback = onStopWithError
        let error: MeetingRecorderError = failure is WAVLengthLimitError ? .lengthLimitReached : .diskWriteFailed(failure)
        Task { @MainActor in callback?(error) }
    }

    private func reportMicrophoneLoss() {
        let name = microphoneName ?? "unnamed"
        var loss: MicrophoneLoss?
        if continuity.isLost {
            let stoppedAt = Date(timeIntervalSinceNow: -continuity.missingSeconds)
            loss = MicrophoneLoss(
                microphoneName: microphoneName,
                stoppedAt: continuity.hasHeardMicrophone ? stoppedAt : nil
            )
            AppLog.audio.error("Conversation microphone \(name, privacy: .public) stopped delivering audio; recording the other side alone")
        } else {
            AppLog.audio.notice("Conversation microphone \(name, privacy: .public) is delivering audio again")
        }
        let callback = onMicrophoneLoss
        Task { @MainActor [loss] in callback?(loss) }
    }

    private func emitLevelIfNeeded(_ samples: [Float]) {
        guard let onLevel else { return }
        let nowNs = DispatchTime.now().uptimeNanoseconds
        guard nowNs &- lastLevelEmitNs >= Self.minLevelIntervalNs else { return }
        lastLevelEmitNs = nowNs
        let level = AudioLevel.perceptual(samples)
        Task { @MainActor in onLevel(level) }
    }

    // MARK: - Conversion (processingQueue)

    private func convertToTarget(_ sampleBuffer: CMSampleBuffer, isMic: Bool) -> [Float]? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer) else { return nil }
        let sourceFormat = AVAudioFormat(cmAudioFormatDescription: formatDesc)
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0,
              let sourceBuffer = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                frameCapacity: AVAudioFrameCount(frames)
              ) else { return nil }
        sourceBuffer.frameLength = AVAudioFrameCount(frames)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(frames),
            into: sourceBuffer.mutableAudioBufferList
        )
        guard status == noErr else { return nil }

        let converter = converter(for: sourceFormat, isMic: isMic)
        guard let converter else { return nil }

        let ratio = targetFormat.sampleRate / sourceFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(frames) * ratio) + 64
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return nil }

        var error: NSError?
        var consumed = false
        converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return sourceBuffer
        }
        guard error == nil, let channelData = outBuffer.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: channelData, count: Int(outBuffer.frameLength)))
    }

    /// Reuses a converter while the source format is stable; rebuilds it if the
    /// device's native format changes (rare, but possible across route changes).
    private func converter(for sourceFormat: AVAudioFormat, isMic: Bool) -> AVAudioConverter? {
        if isMic {
            if micConverter == nil || micSourceFormat != sourceFormat {
                micConverter = AVAudioConverter(from: sourceFormat, to: targetFormat)
                micSourceFormat = sourceFormat
            }
            return micConverter
        } else {
            if systemConverter == nil || systemSourceFormat != sourceFormat {
                systemConverter = AVAudioConverter(from: sourceFormat, to: targetFormat)
                systemSourceFormat = sourceFormat
            }
            return systemConverter
        }
    }

}
