import CoreMedia
import Foundation
import OSLog
import ScreenCaptureKit

/// Films a display for a conversation that records screen video.
///
/// A capture of its own beside `MeetingRecorder`'s, rather than a second output
/// on that one: what ends a picture — an unplugged display, the user stopping
/// the screen recording, an encoder that won't start — then can't end the
/// audio, and an audio-only conversation runs exactly as it always has.
/// `MeetingRecorder` hands over its mix for the soundtrack; both captures are
/// dated by the same clock.
///
/// `@unchecked Sendable`: `stream` and `hasStopped` are touched only under
/// `lock`, and the writer looks after itself.
nonisolated final class ScreenVideoRecorder: NSObject, SCStreamDelegate, @unchecked Sendable {
    private let writer: ScreenVideoWriter
    private let lock = NSLock()
    private var stream: SCStream?
    private var hasStopped = false

    private init(writer: ScreenVideoWriter) {
        self.writer = writer
    }

    /// Starts filming to `url`. `displayID` is the display to film; the first
    /// one there is when it's nil or gone. `onEndedEarly` is called if the
    /// video stops on its own; the screen is no longer being filmed by then.
    static func start(
        url: URL,
        displayID: CGDirectDisplayID?,
        audioSampleRate: Int,
        onEndedEarly: @escaping @MainActor @Sendable (Error) -> Void
    ) async throws -> ScreenVideoRecorder {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            AppLog.audio.error("Screen video found nothing to film: \(error.localizedDescription, privacy: .public)")
            throw ScreenVideoError.captureUnavailable
        }
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw ScreenVideoError.captureUnavailable
        }
        // VoiceToText's own windows stay out of the picture: the floating card
        // would sit over every minute of it.
        let ownApp = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])
        let format = ScreenVideoFormat(
            pointSize: filter.contentRect.size,
            scale: CGFloat(filter.pointPixelScale)
        )

        let config = SCStreamConfiguration()
        config.width = format.width
        config.height = format.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: ScreenVideoFormat.framesPerSecond)
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        config.showsCursor = true
        // The writer holds on to the last frame, and a busy encoder to more.
        config.queueDepth = 6

        let recorder = ScreenVideoRecorder(
            writer: try ScreenVideoWriter(url: url, format: format, audioSampleRate: audioSampleRate)
        )
        recorder.writer.onEndedEarly = { [weak recorder] error in
            guard let recorder else { return }
            Task {
                // First, so that whoever hears it is right to say the screen
                // isn't being recorded.
                await recorder.stopCapture()
                await onEndedEarly(error)
            }
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: recorder)
        do {
            try stream.addStreamOutput(recorder.writer, type: .screen, sampleHandlerQueue: recorder.writer.queue)
            try await stream.startCapture()
        } catch {
            AppLog.audio.error("Screen video couldn't start: \(error.localizedDescription, privacy: .public)")
            recorder.writer.onEndedEarly = nil
            await recorder.writer.discard()
            throw ScreenVideoError.captureUnavailable
        }
        // Over already, before there was a stream for that to stop.
        guard recorder.adopt(stream) else {
            try? await stream.stopCapture()
            await recorder.writer.discard()
            throw ScreenVideoError.captureStopped
        }
        AppLog.audio.info("Screen video started at \(format.width)×\(format.height)")
        return recorder
    }

    /// A piece of the conversation's audio, for the soundtrack. From any thread.
    func append(samples: [Float], at time: CMTime) {
        writer.append(samples: samples, at: time)
    }

    /// Stops filming and closes the file. Returns it, or nil when there is no
    /// video worth keeping. Called after the audio has stopped, so its last
    /// words are in.
    func stop() async -> URL? {
        await stopCapture()
        return await writer.finish()
    }

    /// Stops filming and deletes the file.
    func discard() async {
        await stopCapture()
        await writer.discard()
    }

    /// False when filming has already been stopped, and `stream` with it.
    private func adopt(_ stream: SCStream) -> Bool {
        lock.withLock {
            guard !hasStopped else { return false }
            self.stream = stream
            return true
        }
    }

    private func stopCapture() async {
        let current = lock.withLock {
            let current = stream
            stream = nil
            hasStopped = true
            return current
        }
        // Throws when the capture already stopped on its own.
        try? await current?.stopCapture()
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        AppLog.audio.error("Screen video capture stopped with error: \(error.localizedDescription, privacy: .public)")
        writer.captureStopped()
    }
}
