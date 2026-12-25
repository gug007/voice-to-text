import CoreMedia
import Foundation
import OSLog
import ScreenCaptureKit

/// Films a display, or one window, for a conversation that records screen video.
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
    /// The window being filmed, when it isn't a display.
    private let window: PickedWindow?

    /// What to film.
    enum Subject: Sendable {
        /// The first display there is when it's nil or gone.
        case display(CGDirectDisplayID?)
        case window(PickedWindow)
    }

    private init(writer: ScreenVideoWriter, window: PickedWindow?) {
        self.writer = writer
        self.window = window
    }

    /// Starts filming `subject` to `url`. `onEndedEarly` is called if the
    /// video stops on its own; nothing is being filmed any longer by then.
    /// `onWindowHidden` is called with true when the chosen window has given
    /// no picture since the start, and with false once it does.
    static func start(
        url: URL,
        subject: Subject,
        audioSampleRate: Int,
        onEndedEarly: @escaping @MainActor @Sendable (Error) -> Void,
        onWindowHidden: @escaping @MainActor @Sendable (Bool) -> Void
    ) async throws -> ScreenVideoRecorder {
        let filter: SCContentFilter
        var window: PickedWindow?
        switch subject {
        case .display(let id):
            filter = try await displayFilter(id)
        case .window(let picked):
            guard picked.isOpen else { throw ScreenVideoError.windowClosed }
            filter = picked.filter
            window = picked
        }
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
        if window != nil {
            // The video keeps the size it starts at; a window resized under it
            // is scaled to fit, never cropped or stretched.
            config.scalesToFit = true
            config.preservesAspectRatio = true
            config.ignoreShadowsSingleWindow = true
            config.ignoreGlobalClipSingleWindow = true
            config.shouldBeOpaque = true
        }
        // The writer holds on to the last frame, and a busy encoder to more.
        config.queueDepth = 6

        let recorder = ScreenVideoRecorder(
            writer: try ScreenVideoWriter(url: url, format: format, audioSampleRate: audioSampleRate),
            window: window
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
        recorder.watchWindow(onHidden: onWindowHidden)
        AppLog.audio.info("Screen video started at \(format.width)×\(format.height)")
        return recorder
    }

    /// VoiceToText's own windows stay out of the picture: the floating card
    /// would sit over every minute of it.
    private static func displayFilter(_ displayID: CGDirectDisplayID?) async throws -> SCContentFilter {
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
        return SCContentFilter(display: display, excludingOwnWindowsIn: content)
    }

    /// A closed window needn't end its capture, which would leave the last
    /// frame standing for the rest of the conversation. So it is looked for.
    /// One minimized or hidden all along gives no picture until it is back,
    /// which has to be said while there is still something to do about it.
    private func watchWindow(onHidden: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard let window else { return }
        Task.detached { [weak self] in
            var isHidden = false
            for look in 1... {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !self.lock.withLock({ self.hasStopped }) else { return }
                guard window.isOpen else { return self.writer.captureStopped(.windowClosed) }
                // The first picture can take a moment.
                guard look > 1, self.writer.hasPicture == isHidden else { continue }
                isHidden.toggle()
                await onHidden(isHidden)
            }
        }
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
        writer.captureStopped(window?.isOpen == false ? .windowClosed : .captureStopped)
    }
}
