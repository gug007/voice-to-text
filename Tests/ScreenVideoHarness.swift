import AVFoundation
import CoreMedia
import Foundation

struct ScreenVideoHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ScreenVideoHarnessFailure(description: message)
    }
}

/// How much the test may say is free on disk, changed while a writer runs.
private final class Disk: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64 = 100_000_000_000
    var free: Int64 {
        get { lock.withLock { bytes } }
        set { lock.withLock { bytes = newValue } }
    }
}

/// Whether the encoder has stopped taking sound.
private final class Stall: @unchecked Sendable {
    private let lock = NSLock()
    private var stalled = false
    var isOn: Bool {
        get { lock.withLock { stalled } }
        set { lock.withLock { stalled = newValue } }
    }
}

private final class Ending: @unchecked Sendable {
    private let lock = NSLock()
    private var errors: [Error] = []
    func note(_ error: Error) { lock.withLock { errors.append(error) } }
    var reported: [Error] { lock.withLock { errors } }
}

@main
struct ScreenVideoHarness {
    private static let sampleRate = 16_000
    private static let format = ScreenVideoFormat(pointSize: CGSize(width: 640, height: 360), scale: 1)
    /// A capture clock that doesn't start at zero, as the real one never does.
    private static let epoch = CMTime(value: 5_000, timescale: 1)

    static func main() async throws {
        try videoIsOffUntilAskedFor()
        try sizesKeepTheDisplaysShape()
        try sliversOfWindowsCanBeEncoded()
        try captureSaysWhatItIs()
        try savedConfirmationsMentionTheVideo()

        try await movingScreenMakesAWholeVideo()
        try await stillScreenLastsAsLongAsTheSound()
        try await soundStaysWithThePicture()
        try await eitherMayStartFirst()
        try await unfinishedFilePlays()
        try await nothingCapturedLeavesNoFile()
        try await fillingDiskEndsTheVideoOnce()
        try await fullDiskNeverStarts()
        try await pictureCanComeLater()
        try await stoppedCaptureKeepsWhatArrived()
        try await stalledEncoderEndsTheVideoOnce()
        try await discardingDeletesTheFile()
        print("Screen video harness passed")
    }

    // MARK: - Rules

    private static func videoIsOffUntilAskedFor() throws {
        let key = ConversationVideoSetting.defaultsKey
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        try expect(!ConversationVideoSetting.isOn, "a conversation is audio only by default")
        ConversationVideoSetting.set(true)
        try expect(ConversationVideoSetting.isOn, "until turned on")
        try expect(ConversationCapture.upcoming == .screenAndAudio, "which the next recording then is")
        ConversationVideoSetting.set(false)
        try expect(!ConversationVideoSetting.isOn && ConversationCapture.upcoming == .audioOnly, "and off again")
    }

    private static func sizesKeepTheDisplaysShape() throws {
        func size(_ width: CGFloat, _ height: CGFloat, _ scale: CGFloat) -> [Int] {
            let format = ScreenVideoFormat(pointSize: CGSize(width: width, height: height), scale: scale)
            return [format.width, format.height]
        }
        try expect(size(1920, 1080, 1) == [1920, 1080], "a 1080p display as it is")
        try expect(size(1280, 720, 1) == [1280, 720], "a small one is never blown up")
        try expect(size(1512, 982, 2) == [1920, 1246], "a Retina laptop sharper than its points")
        try expect(size(2560, 1440, 2) == [2560, 1440], "a 5K display at its points")
        try expect(size(3840, 2160, 1) == [2560, 1440], "a 4K one scaled down")
        try expect(size(1080, 1920, 1) == [1080, 1920], "a turned one stays turned")
        try expect(size(1366, 767, 1) == [1366, 768], "both sides even")
        try expect(size(0, 0, 1) == [1920, 1080], "and something sane from nothing")
    }

    /// Any window can be chosen, a tooltip-sized one included.
    private static func sliversOfWindowsCanBeEncoded() throws {
        for (width, height) in [(1.0, 1.0), (33, 2000), (3000, 4), (301, 77)] {
            let format = ScreenVideoFormat(pointSize: CGSize(width: width, height: height), scale: 2)
            try expect(format.width.isMultiple(of: 2) && format.height.isMultiple(of: 2), "\(width)×\(height) is even: \(format)")
            try expect(min(format.width, format.height) >= ScreenVideoFormat.sideFloor, "\(width)×\(height) has room: \(format)")
            try expect(max(format.width, format.height) <= 2560, "\(width)×\(height) isn't huge: \(format)")
        }
    }

    private static func captureSaysWhatItIs() throws {
        try expect(ConversationCapture.audioOnly.title == "Audio Only", "audio only")
        try expect(ConversationCapture.screenAndAudio.title == "Screen + Audio", "screen and audio")
        try expect(ConversationCapture.screenAndAudio.recordsScreen, "which is the one that films")
        let failed = ConversationCapture.screenFailed(reason: ScreenVideoError.reason(for: ScreenVideoError.lowDiskSpace))
        try expect(!ConversationCapture.audioOnly.recordsScreen && !failed.recordsScreen, "the others don't")
        try expect(failed.title == "Audio Only" && failed.phrase == "audio only", "a failed one says what is left")
        try expect(
            failed.warning == "Screen video isn't recording: your Mac is low on disk space. The audio still is.",
            "a video that stopped says why"
        )
        try expect(failed.failureTitle == "No video", "and in two words that it did")
        try expect(ConversationCapture.audioOnly.warning == nil, "and nothing else warns")
        try expect(
            ConversationCapture.audioOnly.failureTitle == nil && ConversationCapture.screenAndAudio.failureTitle == nil,
            "in words either"
        )
        try expect(
            ScreenVideoError.reason(for: CocoaError(.fileWriteUnknown)) == "the video couldn't be written to disk",
            "any other error reads as a failed write"
        )
    }

    private static func savedConfirmationsMentionTheVideo() throws {
        func note(_ capture: ConversationCapture, _ hasVideo: Bool) -> String? {
            ScreenVideoOutcome(capture: capture, hasVideo: hasVideo).note
        }
        let failed = ConversationCapture.screenFailed(reason: "your Mac is low on disk space")
        try expect(note(.audioOnly, false) == nil, "audio only says nothing new")
        try expect(note(.screenAndAudio, true) == "Screen video included.", "a saved video")
        try expect(note(.screenAndAudio, false) == "Its screen video couldn't be saved.", "a lost one")
        try expect(note(failed, true) == "Its screen video ends early: your Mac is low on disk space.", "a short one")
        try expect(note(failed, false) == "There is no screen video: your Mac is low on disk space.", "one that never was")
    }

    // MARK: - Files

    private static func movingScreenMakesAWholeVideo() async throws {
        let writer = try makeWriter()
        await record(into: writer, seconds: 4)
        let url = try unwrap(await writer.finish(), "a recording makes a video")
        let asset = AVURLAsset(url: url)
        let video = try unwrap(await asset.loadTracks(withMediaType: .video).first, "with a picture")
        let audio = try unwrap(await asset.loadTracks(withMediaType: .audio).first, "and sound")
        let size = try await video.load(.naturalSize)
        try expect(size == CGSize(width: format.width, height: format.height), "at the size asked for, not \(size)")
        for (name, track) in [("picture", video), ("sound", audio)] {
            let range = try await track.load(.timeRange)
            try expect(abs(range.duration.seconds - 4) < 0.15, "the \(name) runs 4 s, not \(range.duration.seconds)")
            try expect(abs(range.start.seconds) < 0.15, "from the start, not \(range.start.seconds)")
        }
        try expect(await writer.finish() == url, "asking again gives the same file")
        try? FileManager.default.removeItem(at: url)
    }

    private static func stillScreenLastsAsLongAsTheSound() async throws {
        let writer = try makeWriter()
        await record(into: writer, seconds: 12, movingFor: 1)
        let url = try unwrap(await writer.finish(), "a still screen makes a video")
        let asset = AVURLAsset(url: url)
        let video = try unwrap(await asset.loadTracks(withMediaType: .video).first, "with a picture")
        let range = try await video.load(.timeRange)
        try expect(abs(range.duration.seconds - 12) < 0.15, "to the end, not \(range.duration.seconds)")
        try? FileManager.default.removeItem(at: url)
    }

    /// Each second the screen flashes white and a tone starts; they must still
    /// be together at the end, and after the sound dropped out in between.
    private static func soundStaysWithThePicture() async throws {
        let writer = try makeWriter()
        await record(into: writer, seconds: 10, silentGap: 4..<6)
        let url = try unwrap(await writer.finish(), "a video")
        let flashes = try await flashTimes(in: url)
        let tones = try await toneTimes(in: url)
        for second in [2.0, 3, 7, 8, 9] {
            let flash = try unwrap(flashes.first { abs($0 - second) < 0.3 }, "a flash at \(second) s in \(flashes)")
            let tone = try unwrap(tones.first { abs($0 - second) < 0.3 }, "a tone at \(second) s in \(tones)")
            try expect(abs(flash - tone) < 0.06, "together at \(second) s: flash \(flash), tone \(tone)")
        }
        try? FileManager.default.removeItem(at: url)
    }

    /// The two captures never start on the same instant.
    private static func eitherMayStartFirst() async throws {
        for (name, pictureFrom, gap) in [("sound", 0.5, nil), ("picture", 0, 0..<0.5)] as [(String, Double, Range<Double>?)] {
            let writer = try makeWriter()
            await record(into: writer, seconds: 5, pictureFrom: pictureFrom, silentGap: gap)
            let url = try unwrap(await writer.finish(), "a video")
            let flashes = try await flashTimes(in: url)
            let tones = try await toneTimes(in: url)
            for second in [2.0, 3, 4] {
                let expected = second - pictureFrom
                let flash = try unwrap(flashes.first { abs($0 - expected) < 0.1 }, "\(name) first: a flash at \(expected) s in \(flashes)")
                let tone = try unwrap(tones.first { abs($0 - expected) < 0.1 }, "\(name) first: a tone at \(expected) s in \(tones)")
                try expect(abs(flash - tone) < 0.06, "\(name) first: together, flash \(flash), tone \(tone)")
            }
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func unfinishedFilePlays() async throws {
        let writer = try makeWriter()
        await record(into: writer, seconds: 24, movingFor: 1)
        try await Task.sleep(for: .milliseconds(500))
        // What a crash would leave: the file as it stands, never closed.
        let copy = writer.url.deletingLastPathComponent().appendingPathComponent("crashed-\(UUID().uuidString).mp4")
        try FileManager.default.copyItem(at: writer.url, to: copy)
        try expect(await ScreenVideoWriter.isPlayable(copy), "a video cut off by a crash plays")
        let seconds = try await AVURLAsset(url: copy).load(.duration).seconds
        try expect(seconds > 12, "most of it: \(seconds) of 24 s")
        try? FileManager.default.removeItem(at: copy)
        await writer.discard()

        let junk = copy.deletingLastPathComponent().appendingPathComponent("junk-\(UUID().uuidString).mp4")
        try Data(repeating: 7, count: 4_096).write(to: junk)
        try expect(!(await ScreenVideoWriter.isPlayable(junk)), "and one that isn't a video doesn't")
        try? FileManager.default.removeItem(at: junk)
    }

    private static func nothingCapturedLeavesNoFile() async throws {
        let writer = try makeWriter()
        writer.append(samples: [Float](repeating: 0, count: 1_600), at: epoch)
        try expect(await writer.finish() == nil, "sound without a picture isn't a video")
        try expect(!FileManager.default.fileExists(atPath: writer.url.path), "and leaves no file")
    }

    private static func fillingDiskEndsTheVideoOnce() async throws {
        let disk = Disk()
        let ending = Ending()
        let writer = try makeWriter(disk: disk)
        writer.onEndedEarly = { ending.note($0) }
        await record(into: writer, seconds: 6)
        disk.free = 10
        await record(into: writer, seconds: 30, from: 6)
        let url = try unwrap(await writer.finish(), "what was recorded by then is kept")
        try expect(ending.reported.count == 1, "it says so once, not \(ending.reported.count) times")
        try expect(ending.reported.first as? ScreenVideoError == .lowDiskSpace, "and why")
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        try expect(seconds > 5 && seconds < 20, "and it stops there: \(seconds)")
        try? FileManager.default.removeItem(at: url)
    }

    private static func fullDiskNeverStarts() async throws {
        let disk = Disk()
        disk.free = ScreenVideoSpace.startFloorBytes - 1
        do {
            let writer = try makeWriter(disk: disk)
            await writer.discard()
            try expect(false, "a nearly full disk refuses a video")
        } catch let error as ScreenVideoError {
            try expect(error == .lowDiskSpace, "saying why")
        }
    }

    /// A window that starts out hidden gives no picture until it is back.
    private static func pictureCanComeLater() async throws {
        let writer = try makeWriter()
        for second in 0..<3 {
            let time = epoch + CMTime(value: Int64(second), timescale: 1)
            writer.append(samples: [Float](repeating: 0, count: 16_000), at: time)
        }
        try expect(!writer.hasPicture, "sound alone is no picture")
        await record(into: writer, seconds: 2, from: 3)
        try expect(writer.hasPicture, "then there is one")
        let url = try unwrap(await writer.finish(), "and a video")
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        try expect(abs(seconds - 2) < 0.2, "from where the picture began: \(seconds)")
        try? FileManager.default.removeItem(at: url)
    }

    private static func stoppedCaptureKeepsWhatArrived() async throws {
        let ending = Ending()
        let writer = try makeWriter()
        writer.onEndedEarly = { ending.note($0) }
        await record(into: writer, seconds: 3)
        writer.captureStopped()
        await record(into: writer, seconds: 3, from: 3)
        let url = try unwrap(await writer.finish(), "a capture macOS stopped leaves its video")
        try expect(ending.reported.first as? ScreenVideoError == .captureStopped, "and says it stopped")
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        try expect(abs(seconds - 3) < 0.2, "with what came before: \(seconds)")
        try? FileManager.default.removeItem(at: url)
    }

    /// Closing the video drains the sound again, which a stalled encoder still
    /// won't take: that mustn't start the ending over, without end.
    private static func stalledEncoderEndsTheVideoOnce() async throws {
        let stall = Stall()
        let ending = Ending()
        let writer = try makeWriter(stall: stall)
        writer.onEndedEarly = { ending.note($0) }
        await record(into: writer, seconds: 3)
        stall.isOn = true
        // A buffer a frame: past the most the writer lets wait.
        await record(into: writer, seconds: 30, from: 3)
        let url = try unwrap(await writer.finish(), "a stalled encoder leaves what it wrote")
        try expect(ending.reported.count == 1, "it says so once, not \(ending.reported.count) times")
        try expect(
            ending.reported.first as? ScreenVideoError == .writeFailed("encoder stalled"),
            "and why: \(ending.reported)"
        )
        try expect(await ScreenVideoWriter.isPlayable(url), "and the video plays")
        try? FileManager.default.removeItem(at: url)
    }

    private static func discardingDeletesTheFile() async throws {
        let writer = try makeWriter()
        await record(into: writer, seconds: 2)
        await writer.discard()
        try expect(!FileManager.default.fileExists(atPath: writer.url.path), "a cancelled recording leaves no video")
    }

    // MARK: - Synthetic capture

    private static func makeWriter(disk: Disk = Disk(), stall: Stall = Stall()) throws -> ScreenVideoWriter {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("screen-video-\(UUID().uuidString)")
            .appendingPathExtension("mp4")
        return try ScreenVideoWriter(
            url: url,
            format: format,
            audioSampleRate: sampleRate,
            freeBytes: { disk.free },
            isStalled: { stall.isOn }
        )
    }

    /// Feeds `seconds` of a screen that flashes white for the first 0.2 s of
    /// each second, and a tone beside every flash, as the capture would but
    /// faster: a still screen sends no frames, and a source that drops out
    /// (`silentGap`) no sound.
    private static func record(
        into writer: ScreenVideoWriter,
        seconds: Int,
        from start: Int = 0,
        movingFor moving: Int? = nil,
        pictureFrom: Double = 0,
        silentGap: Range<Double>? = nil
    ) async {
        let rate = Int(ScreenVideoFormat.framesPerSecond)
        let moves = moving ?? seconds
        for tick in (start * rate)..<((start + seconds) * rate) {
            let offset = Double(tick) / Double(rate)
            let time = epoch + CMTime(value: CMTimeValue(tick), timescale: CMTimeScale(rate))
            if tick < (start + moves) * rate, offset >= pictureFrom {
                let frame = makeFrame(white: offset.truncatingRemainder(dividingBy: 1) < 0.2, at: time)
                writer.queue.sync { writer.append(frame: frame) }
            }
            let isSilent = silentGap.map { $0.contains(offset) } ?? false
            if !isSilent {
                let count = (tick + 1) * sampleRate / rate - tick * sampleRate / rate
                let first = tick * sampleRate / rate
                let samples = (0..<count).map { index -> Float in
                    let at = Double(first + index) / Double(sampleRate)
                    guard at.truncatingRemainder(dividingBy: 1) < 0.2 else { return 0 }
                    return Float(sin(at * 2 * .pi * 440) * 0.6)
                }
                writer.append(samples: samples, at: time)
            }
            // Twenty times faster than life, which the encoder still keeps up with.
            try? await Task.sleep(for: .milliseconds(2))
        }
        writer.queue.sync {}
    }

    private static func makeFrame(white: Bool, at time: CMTime) -> CMSampleBuffer {
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            format.width,
            format.height,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary,
            &pixels
        )
        let buffer = pixels!
        CVPixelBufferLockBaseAddress(buffer, [])
        for (plane, value) in [(0, white ? Int32(235) : 16), (1, 128)] {
            memset(
                CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!,
                value,
                CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane)
            )
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        var description: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: buffer,
            formatDescriptionOut: &description
        )
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: buffer,
            formatDescription: description!,
            sampleTiming: &timing,
            sampleBufferOut: &sample
        )
        return sample!
    }

    // MARK: - Reading back

    /// When the picture turns white.
    private static func flashTimes(in url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        let track = try unwrap(await asset.loadTracks(withMediaType: .video).first, "a picture")
        var times: [Double] = []
        var wasWhite = false
        try read(asset, track, settings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ]) { sample in
            guard let image = CMSampleBufferGetImageBuffer(sample) else { return }
            CVPixelBufferLockBaseAddress(image, .readOnly)
            let luma = CVPixelBufferGetBaseAddressOfPlane(image, 0)!.load(as: UInt8.self)
            CVPixelBufferUnlockBaseAddress(image, .readOnly)
            let isWhite = luma > 128
            if isWhite, !wasWhite { times.append(CMSampleBufferGetPresentationTimeStamp(sample).seconds) }
            wasWhite = isWhite
        }
        return times
    }

    /// When the tone starts after silence.
    private static func toneTimes(in url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        let track = try unwrap(await asset.loadTracks(withMediaType: .audio).first, "sound")
        var times: [Double] = []
        var quietSince = -1.0
        try read(asset, track, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
        ]) { sample in
            guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
            let start = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            var floats = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            _ = floats.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            for (index, value) in floats.enumerated() where abs(value) > 0.2 {
                let at = start + Double(index) / 16_000
                if at - quietSince > 0.3 { times.append(at) }
                quietSince = at
            }
        }
        return times
    }

    private static func read(
        _ asset: AVAsset,
        _ track: AVAssetTrack,
        settings: [String: Any],
        each: (CMSampleBuffer) -> Void
    ) throws {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        reader.add(output)
        reader.startReading()
        while let sample = output.copyNextSampleBuffer() { each(sample) }
        try expect(reader.status == .completed, "the file reads to its end")
    }

    private static func unwrap<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw ScreenVideoHarnessFailure(description: message) }
        return value
    }
}
