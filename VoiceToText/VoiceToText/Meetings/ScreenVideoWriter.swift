import AVFoundation
import CoreMedia
import Foundation
import OSLog
import ScreenCaptureKit

/// Writes a conversation's screen video: the stream's frames as H.264 and the
/// recorder's own mix (mic + system audio) as AAC, into one MP4 that plays
/// anywhere.
///
/// Everything here is second to the WAV. It runs on a queue of its own, so an
/// encoder that stalls never holds up the audio; a failure or a filling disk
/// ends the video and says so (`onEndedEarly`), and the conversation goes on.
///
/// `ScreenVideoRecorder` owns the capture that feeds it.
///
/// The file is written in fragments, so a crash or power cut costs its last
/// few seconds, not the whole video.
///
/// `@unchecked Sendable`: all mutable state is touched only on `queue`.
nonisolated final class ScreenVideoWriter: NSObject, SCStreamOutput, @unchecked Sendable {
    let url: URL
    /// Where the stream delivers frames, and where everything else runs too.
    let queue = DispatchQueue(label: "MeetingRecorder.video", qos: .userInitiated)
    /// The video stopped before the recording did. Called at most once, on
    /// `queue`.
    var onEndedEarly: (@Sendable (Error) -> Void)?

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput
    private let audioFormat: CMAudioFormatDescription
    private let sampleRate: CMTimeScale
    private let freeBytes: @Sendable () -> Int64?
    private let isStalled: @Sendable () -> Bool

    /// The first frame's time, which is the video's zero; nil until it arrives.
    private var sessionStart: CMTime?
    /// The newest frame, shown again while the screen holds still.
    private var lastFrame: CMSampleBuffer?
    private var lastFrameTime = CMTime.invalid
    /// Where the next sample of audio goes.
    private var nextAudioTime = CMTime.invalid
    /// Audio the writer wasn't ready for yet, oldest first.
    private var pendingAudio: [CMSampleBuffer] = []
    private var lastSpaceCheck = CMTime.invalid

    private var isClosing = false
    /// Set once the file is closed: its URL, or nil when there is no video.
    private var result: URL??
    private var waiters: [CheckedContinuation<URL?, Never>] = []

    /// ScreenCaptureKit sends nothing while the screen holds still, and the
    /// writer can't interleave (or finish a fragment of) audio without video
    /// beside it. So the last frame is repeated this often.
    private static let idleFrameInterval = CMTime(value: 1, timescale: 1)
    /// How far before the audio that prompted it a repeated frame is dated,
    /// so a real frame already on its way never arrives dated before it.
    private static let idleFrameLead = CMTime(value: 1, timescale: 5)
    /// Audio is laid end to end, so that no seam clicks, until it is this far
    /// from the capture clock — a source that dropped out for a moment.
    private static let driftTolerance = CMTime(value: 1, timescale: 10)
    private static let fragmentInterval = CMTime(value: 5, timescale: 1)
    private static let spaceCheckInterval = CMTime(value: 10, timescale: 1)
    /// Silence is written this many seconds at a time.
    private static let silenceChunkSeconds = 10
    /// About a minute of the recorder's buffers. An encoder that far behind
    /// isn't coming back.
    private static let maxPendingAudio = 600

    /// Throws when the file can't be opened for writing. `freeBytes` and
    /// `isStalled` (the encoder takes no more sound) are for the harness.
    init(
        url: URL,
        format: ScreenVideoFormat,
        audioSampleRate: Int,
        freeBytes: (@Sendable () -> Int64?)? = nil,
        isStalled: @escaping @Sendable () -> Bool = { false }
    ) throws {
        self.url = url
        self.sampleRate = CMTimeScale(audioSampleRate)
        self.freeBytes = freeBytes ?? { ScreenVideoSpace.freeBytes(at: url) }
        self.isStalled = isStalled
        if let free = self.freeBytes(), free < ScreenVideoSpace.startFloorBytes {
            throw ScreenVideoError.lowDiskSpace
        }

        var description = AudioStreamBasicDescription(
            mSampleRate: Double(audioSampleRate),
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var audioFormat: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &description,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &audioFormat
        )
        guard let audioFormat else { throw ScreenVideoError.writeFailed("no audio format") }
        self.audioFormat = audioFormat

        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: format.width,
            AVVideoHeightKey: format.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: format.averageBitRate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: Int(ScreenVideoFormat.framesPerSecond),
                // Seeking lands on a key frame; frames are far apart in time
                // on a still screen, so bound them by the clock.
                AVVideoMaxKeyFrameIntervalDurationKey: 5,
                // Reordered frames and a fragmented file don't mix: once the
                // screen holds still the writer fails at the next fragment.
                AVVideoAllowFrameReorderingKey: false,
            ],
        ])
        videoInput.expectsMediaDataInRealTime = true
        // 48 kHz, whatever the mix runs at: the one rate every player handles.
        audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
        ])
        audioInput.expectsMediaDataInRealTime = true

        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.movieFragmentInterval = Self.fragmentInterval
        super.init()

        guard writer.canAdd(videoInput), writer.canAdd(audioInput) else {
            throw ScreenVideoError.writeFailed("inputs refused")
        }
        writer.add(videoInput)
        writer.add(audioInput)
        guard writer.startWriting() else {
            throw ScreenVideoError.writeFailed(writer.error?.localizedDescription)
        }
    }

    // MARK: - Frames

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer), Self.holdsNewFrame(sampleBuffer) else { return }
        append(frame: sampleBuffer)
    }

    /// ScreenCaptureKit also reports idle, blank and suspended frames; only a
    /// complete one carries a picture.
    private static func holdsNewFrame(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(
            sampleBuffer,
            createIfNecessary: false
        ) as? [[SCStreamFrameInfo: Any]],
            let status = attachments.first?[.status] as? Int else { return false }
        return SCFrameStatus(rawValue: status) == .complete
    }

    /// Must run on `queue`.
    func append(frame: CMSampleBuffer) {
        guard !isClosing, CMSampleBufferGetImageBuffer(frame) != nil else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(frame)
        guard time.isNumeric else { return }
        if sessionStart == nil {
            writer.startSession(atSourceTime: time)
            sessionStart = time
        }
        // Kept even when it can't be written now: the next repeat shows it.
        lastFrame = frame
        write(frame: frame, at: time)
    }

    private func write(frame: CMSampleBuffer, at time: CMTime) {
        if lastFrameTime.isNumeric, time <= lastFrameTime { return }
        guard videoInput.isReadyForMoreMediaData else { return }
        if videoInput.append(frame) {
            lastFrameTime = time
        } else {
            endEarly(ScreenVideoError.writeFailed(writer.error?.localizedDescription))
        }
    }

    private func repeatLastFrame(at time: CMTime) {
        guard let lastFrame else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: lastFrame,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleBufferOut: &copy
        )
        if let copy { write(frame: copy, at: time) }
    }

    // MARK: - Audio

    /// The recorder's mix, from any thread. `time` is when its first sample was
    /// captured, on the clock the frames are dated by.
    func append(samples: [Float], at time: CMTime) {
        queue.async { self.write(samples: samples, at: time) }
    }

    private func write(samples: [Float], at time: CMTime) {
        guard !isClosing, let sessionStart, time.isNumeric, !samples.isEmpty else { return }
        if time - lastFrameTime > Self.idleFrameInterval {
            repeatLastFrame(at: time - Self.idleFrameLead)
        }
        stopIfDiskIsFilling(at: time)
        // Either of those can have ended the video.
        guard !isClosing else { return }

        var samples = samples
        if !nextAudioTime.isNumeric {
            // The sound begins exactly where the picture does: what was said
            // before that has no picture to go with.
            let lead = CMTimeConvertScale(sessionStart - time, timescale: sampleRate, method: .roundHalfAwayFromZero)
            guard lead.value < samples.count else { return }
            if lead.value > 0 { samples.removeFirst(Int(lead.value)) }
            nextAudioTime = CMTimeConvertScale(sessionStart, timescale: sampleRate, method: .roundHalfAwayFromZero)
            fillWithSilence(until: max(time, sessionStart))
        } else if time - nextAudioTime > Self.driftTolerance {
            fillWithSilence(until: time)
        } else if nextAudioTime - time > Self.driftTolerance {
            // Ahead of the clock: wait for it, rather than run the sound away
            // from the picture.
            return
        }
        enqueue(samples)
        drainAudio()
        // Here rather than in `drainAudio`, which closing calls too: a stalled
        // encoder would have it end a video that is already ending.
        if pendingAudio.count > Self.maxPendingAudio {
            endEarly(ScreenVideoError.writeFailed("encoder stalled"))
        }
    }

    /// The encoder closes up any gap in the sound, which would pull everything
    /// after it out of step with the picture. So a gap is written out.
    private func fillWithSilence(until time: CMTime) {
        let gap = CMTimeConvertScale(time - nextAudioTime, timescale: sampleRate, method: .roundHalfAwayFromZero)
        var missing = Int(gap.value)
        while missing > 0 {
            let count = min(missing, Int(sampleRate) * Self.silenceChunkSeconds)
            enqueue([Float](repeating: 0, count: count))
            missing -= count
        }
    }

    private func enqueue(_ samples: [Float]) {
        guard !samples.isEmpty, let buffer = audioBuffer(samples, at: nextAudioTime) else { return }
        pendingAudio.append(buffer)
        nextAudioTime = nextAudioTime + CMTime(value: CMTimeValue(samples.count), timescale: sampleRate)
    }

    private func drainAudio() {
        while !pendingAudio.isEmpty, !isStalled(), audioInput.isReadyForMoreMediaData {
            guard audioInput.append(pendingAudio.removeFirst()) else {
                endEarly(ScreenVideoError.writeFailed(writer.error?.localizedDescription))
                return
            }
        }
    }

    private func audioBuffer(_ samples: [Float], at time: CMTime) -> CMSampleBuffer? {
        let length = samples.count * MemoryLayout<Float>.stride
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: length,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: length,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block
        ) == kCMBlockBufferNoErr, let block else { return nil }
        let copied = samples.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(
                with: bytes.baseAddress!,
                blockBuffer: block,
                offsetIntoDestination: 0,
                dataLength: length
            )
        }
        guard copied == kCMBlockBufferNoErr else { return nil }
        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: block,
            formatDescription: audioFormat,
            sampleCount: samples.count,
            presentationTimeStamp: time,
            packetDescriptions: nil,
            sampleBufferOut: &buffer
        )
        return buffer
    }

    private func stopIfDiskIsFilling(at time: CMTime) {
        if lastSpaceCheck.isNumeric, time - lastSpaceCheck < Self.spaceCheckInterval { return }
        lastSpaceCheck = time
        guard let free = freeBytes(), free < ScreenVideoSpace.runFloorBytes else { return }
        endEarly(ScreenVideoError.lowDiskSpace)
    }

    // MARK: - Ending

    /// Closes the video. Returns its file, or nil when there is none worth
    /// keeping (no frame ever arrived, or it won't play).
    func finish() async -> URL? {
        await withCheckedContinuation { continuation in
            queue.async {
                if let result = self.result {
                    continuation.resume(returning: result)
                } else {
                    self.waiters.append(continuation)
                    self.close()
                }
            }
        }
    }

    /// Throws the video away (a cancelled recording, or one that never started).
    func discard() async {
        if await finish() != nil { try? FileManager.default.removeItem(at: url) }
    }

    /// The capture feeding this stopped: close the video with what arrived.
    /// From any thread; nothing once the video is already closing.
    func captureStopped(_ reason: ScreenVideoError = .captureStopped) {
        queue.async { self.endEarly(reason) }
    }

    /// Whether anything has been filmed yet. Not to be asked on `queue`.
    var hasPicture: Bool { queue.sync { sessionStart != nil } }

    private func endEarly(_ error: Error) {
        guard !isClosing else { return }
        AppLog.audio.error("Screen video ended early: \(String(describing: error), privacy: .public)")
        close()
        onEndedEarly?(error)
        onEndedEarly = nil
    }

    private func close() {
        guard !isClosing else { return }
        guard sessionStart != nil else {
            isClosing = true
            if writer.status == .writing { writer.cancelWriting() }
            return settle(nil)
        }
        if writer.status == .writing {
            drainAudio()
            // Hold the last frame to the end of the sound: on a still screen
            // it can be a second old.
            let frameDuration = CMTime(value: 1, timescale: ScreenVideoFormat.framesPerSecond)
            var end = lastFrameTime + frameDuration
            if nextAudioTime.isNumeric, nextAudioTime > end {
                repeatLastFrame(at: nextAudioTime - frameDuration)
                end = nextAudioTime
            }
            // A failed append above closes by itself.
            guard !isClosing else { return }
            isClosing = true
            lastFrame = nil
            pendingAudio = []
            videoInput.markAsFinished()
            audioInput.markAsFinished()
            writer.endSession(atSourceTime: end)
            writer.finishWriting {
                self.queue.async { self.settleIfPlayable() }
            }
        } else {
            isClosing = true
            lastFrame = nil
            pendingAudio = []
            settleIfPlayable()
        }
    }

    /// A finished file plays. One whose writer failed may still, up to its
    /// last whole fragment.
    private func settleIfPlayable() {
        if writer.status == .completed { return settle(url) }
        AppLog.audio.error("Screen video didn't finish: \(self.writer.error?.localizedDescription ?? "unknown", privacy: .public)")
        Task {
            let playable = await Self.isPlayable(url)
            queue.async { self.settle(playable ? self.url : nil) }
        }
    }

    private func settle(_ finished: URL?) {
        if finished == nil { try? FileManager.default.removeItem(at: url) }
        result = .some(finished)
        let waiting = waiters
        waiters = []
        for waiter in waiting { waiter.resume(returning: finished) }
    }

    /// Whether the file at `url` is a video that plays: launch recovery asks
    /// about one left behind by a crash.
    static func isPlayable(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard (try? await asset.load(.isPlayable)) == true,
              let tracks = try? await asset.loadTracks(withMediaType: .video) else { return false }
        return !tracks.isEmpty
    }
}
