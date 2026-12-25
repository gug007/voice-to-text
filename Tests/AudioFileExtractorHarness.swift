import AVFoundation
import Foundation

// Self-contained runtime harness for `AudioFileExtractor`. Synthesizes a stereo
// 44.1 kHz WAV in code (no ffmpeg / external media), extracts it, and asserts the
// output is 16 kHz mono 16-bit PCM with the right duration and real (non-silent)
// signal — exercising the reader's resample + downmix + the WAV writer. Also
// checks the failure paths (missing file, garbage bytes) throw rather than crash,
// and which tracks of a multi-track movie reach the output, by the tone each
// one carries.
//
// Run via Tests/run-hotkey-harnesses.sh.

/// `@unchecked Sendable` box so the `@Sendable` progress closure can record into
/// it without a capture-mutation warning.
private final class ProgressBox: @unchecked Sendable {
    var value = -1.0
}

@main
struct AudioFileExtractorHarness {
    static func main() async {
        var failures = 0
        func check(_ condition: Bool, _ message: String) {
            if condition { print("  ok: \(message)") }
            else { print("  FAIL: \(message)"); failures += 1 }
        }

        let tmp = FileManager.default.temporaryDirectory
        let src = tmp.appendingPathComponent("vtt-extract-src-\(UUID().uuidString).wav")
        let dst = tmp.appendingPathComponent("vtt-extract-dst-\(UUID().uuidString).wav")
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }

        // 2 s, 44.1 kHz, stereo, 440 Hz sine.
        writeStereoSineWAV(to: src, sampleRate: 44_100, seconds: 2, frequency: 440)

        print("extract stereo 44.1k -> mono 16k:")
        do {
            let progress = ProgressBox()
            try await AudioFileExtractor.extractToWAV(source: src, destination: dst,
                                                      onProgress: { progress.value = $0 })
            let header = readHeader(dst)
            check(header.sampleRate == 16_000, "output sampleRate is 16000 (got \(header.sampleRate))")
            check(header.channels == 1, "output is mono (got \(header.channels) ch)")
            check(header.bits == 16, "output is 16-bit (got \(header.bits))")
            let duration = Double(header.dataBytes / 2) / 16_000.0
            check(abs(duration - 2.0) < 0.3, "duration ~2s (got \(String(format: "%.2f", duration)))")
            check(rms(dst) > 0.01, "output has real signal (not silence)")
            check(progress.value >= 0.0, "progress was reported")
        } catch {
            check(false, "extraction threw: \(error)")
        }

        print("missing file throws (no crash):")
        do {
            let missing = tmp.appendingPathComponent("vtt-missing-\(UUID().uuidString).mov")
            try await AudioFileExtractor.extractToWAV(source: missing, destination: dst)
            check(false, "expected a throw for a missing file")
        } catch {
            check(true, "threw \(type(of: error))")
        }

        print("garbage file throws (no crash):")
        let junk = tmp.appendingPathComponent("vtt-junk-\(UUID().uuidString).mp4")
        let junkBytes = Data(repeating: 0x7A, count: 8_192)
        try? junkBytes.write(to: junk)
        defer { try? FileManager.default.removeItem(at: junk) }
        do {
            try await AudioFileExtractor.extractToWAV(source: junk, destination: dst)
            check(false, "expected a throw for a non-media file")
        } catch {
            check(true, "threw \(type(of: error))")
        }

        // Long enough that decoding it all takes far longer than the cancel.
        print("cancelling stops the decode:")
        let long = tmp.appendingPathComponent("vtt-long-\(UUID().uuidString).wav")
        let cut = tmp.appendingPathComponent("vtt-cut-\(UUID().uuidString).wav")
        writeStereoSineWAV(to: long, sampleRate: 44_100, seconds: 600, frequency: 440)
        defer {
            try? FileManager.default.removeItem(at: long)
            try? FileManager.default.removeItem(at: cut)
        }
        let progress = ProgressBox()
        let started = AsyncStream.makeStream(of: Void.self)
        let extraction = Task {
            try await AudioFileExtractor.extractToWAV(source: long, destination: cut) { fraction in
                progress.value = fraction
                started.continuation.yield()
            }
        }
        for await _ in started.stream { break }
        extraction.cancel()
        switch await extraction.result {
        case .success:
            check(false, "expected a cancelled extraction to throw")
        case .failure(let error):
            check(error is CancellationError, "threw CancellationError (got \(type(of: error)))")
        }
        check(progress.value < 1, "stopped before the end (at \(progress.value))")
        check(!FileManager.default.fileExists(atPath: cut.path), "left no partial file")
        await checkTracks(in: tmp, check: check)

        if failures == 0 {
            print("AudioFileExtractorHarness: ALL PASSED")
        } else {
            print("AudioFileExtractorHarness: \(failures) FAILURE(S)")
            exit(1)
        }
    }

    // MARK: - Several tracks

    /// One audio track of a test movie: a steady tone, at its own rate and
    /// width, from `start` for `seconds`.
    private struct Tone {
        var frequency: Double
        var amplitude = 0.3
        var start = 0.0
        var seconds = 2.0
        var sampleRate = 48_000.0
        var channels = 1
        var language: String?
        var isAuxiliary = false
    }

    private static func checkTracks(in tmp: URL, check: (Bool, String) -> Void) async {
        func extract(_ tones: [Tone], alternates: Bool = false, breakingLast: Bool = false) async -> [Float] {
            let movie = tmp.appendingPathComponent("vtt-tracks-\(UUID().uuidString).mov")
            let wav = tmp.appendingPathComponent("vtt-tracks-\(UUID().uuidString).wav")
            defer {
                try? FileManager.default.removeItem(at: movie)
                try? FileManager.default.removeItem(at: wav)
            }
            do {
                try await writeMovie(tones, alternates: alternates, to: movie)
                if breakingLast {
                    // The last track's format, renamed to one nothing decodes.
                    var bytes = try Data(contentsOf: movie)
                    guard let format = bytes.range(of: Data("lpcm".utf8), options: .backwards) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    bytes.replaceSubrange(format, with: Data("zzzz".utf8))
                    try bytes.write(to: movie)
                }
                if alternates {
                    let tracks = try await AVURLAsset(url: movie).loadTracks(withMediaType: .audio)
                    let second = try await tracks[1].load(.isEnabled)
                    check(tracks.count == tones.count && !second, "the test movie's second track is switched off")
                }
                try await AudioFileExtractor.extractToWAV(source: movie, destination: wav)
                let file = try AVAudioFile(forReading: wav)
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
                try file.read(into: buffer)
                return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
            } catch {
                check(false, "movie with \(tones.count) tracks threw: \(error)")
                return []
            }
        }
        /// How loud `frequency` is in `samples` between two times, as the
        /// amplitude of the sine it came from. Measured a tenth of a second at
        /// a time: AVFoundation's resampler slips a sample now and then, which
        /// moves the phase but not the level.
        func level(_ frequency: Double, _ samples: [Float], from: Double = 0.5, to: Double = 1.5) -> Double {
            let window = 1_600
            let starts = Array(stride(from: Int(from * 16_000), to: Int(to * 16_000), by: window))
            guard samples.count >= Int(to * 16_000) else { return 0 }
            return starts.reduce(0.0) { total, start in
                var real = 0.0, imaginary = 0.0
                for index in start..<(start + window) {
                    let phase = 2 * Double.pi * frequency * Double(index) / 16_000
                    real += Double(samples[index]) * cos(phase)
                    imaginary += Double(samples[index]) * sin(phase)
                }
                return total + 2 * (real * real + imaginary * imaginary).squareRoot() / Double(window)
            } / Double(starts.count)
        }
        func isNear(_ value: Double, _ expected: Double) -> Bool { abs(value - expected) < expected * 0.05 }

        let microphone = Tone(frequency: 400)
        let computer = Tone(frequency: 1_000)

        print("one track:")
        let alone = await extract([microphone])
        let aloneLevel = level(400, alone)
        check(isNear(aloneLevel, 0.3), "its level is kept (got \(aloneLevel))")

        print("two tracks:")
        let both = await extract([microphone, computer])
        check(isNear(level(400, both), aloneLevel), "the first is as loud as alone (got \(level(400, both)))")
        check(isNear(level(1_000, both), aloneLevel), "the second too (got \(level(1_000, both)))")

        print("two tracks, alternatives of each other, the second off (OBS, ffmpeg):")
        let obs = await extract([microphone, computer], alternates: true)
        check(isNear(level(400, obs), aloneLevel) && isNear(level(1_000, obs), aloneLevel), "both are read")

        print("different rates, widths, lengths and starts:")
        let stereo = Tone(frequency: 1_000, start: 2, seconds: 2, sampleRate: 44_100, channels: 2)
        let stereoLevel = level(1_000, await extract([stereo]), from: 2.2, to: 2.8)
        let uneven = await extract([Tone(frequency: 400, seconds: 3), stereo])
        check(abs(Double(uneven.count) / 16_000 - 4) < 0.1, "runs to the end of the later one (got \(Double(uneven.count) / 16_000))")
        check(level(1_000, uneven, from: 0.5, to: 1.8) < 0.01, "the second is silent before its start")
        check(stereoLevel > 0.3 && isNear(level(1_000, uneven, from: 2.2, to: 2.8), stereoLevel), "it starts on time, as loud as alone")
        check(isNear(level(1_000, uneven, from: 3.2, to: 3.8), stereoLevel), "and goes on after it")
        check(level(400, uneven, from: 3.2, to: 3.8) < 0.01, "the first ends on time")

        print("two loud tracks:")
        let loud = await extract([Tone(frequency: 400, amplitude: 0.9), Tone(frequency: 1_000, amplitude: 0.9)])
        let clipped = loud.filter { abs($0) >= 0.9999 }.count
        check(clipped < loud.count / 20, "are turned down, not clipped (\(clipped) of \(loud.count) at full scale)")
        check(level(400, loud) > 0.4 && isNear(level(400, loud), level(1_000, loud)), "equally")

        print("a second track in a format nothing decodes:")
        let unreadable = await extract([microphone, computer], breakingLast: true)
        check(isNear(level(400, unreadable), aloneLevel) && level(1_000, unreadable) < 0.01, "the first is still read")

        print("languages:")
        let dubbed = await extract([
            Tone(frequency: 400, language: "eng"), Tone(frequency: 1_000, language: "spa"),
        ])
        check(isNear(level(400, dubbed), 0.3) && level(1_000, dubbed) < 0.01, "a dubbed film keeps its first language")
        let sameLanguage = await extract([
            Tone(frequency: 400, language: "eng"), Tone(frequency: 1_000, language: "eng"),
        ])
        check(isNear(level(1_000, sameLanguage), 0.3), "one language is mixed")

        print("commentary:")
        let commentary = await extract([microphone, Tone(frequency: 1_000, isAuxiliary: true)])
        check(isNear(level(400, commentary), 0.3) && level(1_000, commentary) < 0.01, "is left out")
    }

    private static func writeMovie(_ tones: [Tone], alternates: Bool, to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        var inputs: [AVAssetWriterInput] = []
        for tone in tones {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: tone.sampleRate,
                AVNumberOfChannelsKey: tone.channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            input.languageCode = tone.language
            if tone.isAuxiliary {
                let tag = AVMutableMetadataItem()
                tag.identifier = .quickTimeUserDataTaggedCharacteristic
                tag.value = AVMediaCharacteristic.isAuxiliaryContent.rawValue as NSString
                input.metadata = [tag]
            }
            writer.add(input)
            inputs.append(input)
        }
        if alternates { writer.add(AVAssetWriterInputGroup(inputs: inputs, defaultInput: inputs[0])) }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        // The writer interleaves the tracks, so an input takes more only once
        // the others have caught up.
        var written = inputs.map { _ in 0.0 }
        while let next = tones.indices.filter({ written[$0] < tones[$0].seconds })
            .min(by: { tones[$0].start + written[$0] < tones[$1].start + written[$1] }) {
            while !inputs[next].isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            let seconds = min(0.5, tones[next].seconds - written[next])
            guard inputs[next].append(try sampleBuffer(tones[next], from: written[next], seconds: seconds)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
            written[next] += seconds
            if written[next] >= tones[next].seconds { inputs[next].markAsFinished() }
        }
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    private static func sampleBuffer(_ tone: Tone, from: Double, seconds: Double) throws -> CMSampleBuffer {
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: tone.sampleRate,
            channels: AVAudioChannelCount(tone.channels), interleaved: false
        )!
        let frames = Int(seconds * tone.sampleRate)
        let first = Int(from * tone.sampleRate)
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        pcm.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<tone.channels {
            for frame in 0..<frames {
                let phase = 2 * Double.pi * tone.frequency * Double(first + frame) / tone.sampleRate
                pcm.floatChannelData![channel][frame] = Float(sin(phase) * tone.amplitude)
            }
        }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(tone.sampleRate)),
            presentationTimeStamp: CMTime(seconds: tone.start + from, preferredTimescale: CMTimeScale(tone.sampleRate)),
            decodeTimeStamp: .invalid
        )
        var buffer: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
            formatDescription: format.formatDescription, sampleCount: frames,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &buffer
        )
        guard let buffer else { throw CocoaError(.fileWriteUnknown) }
        let status = CMSampleBufferSetDataBufferFromAudioBufferList(
            buffer, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: 0, bufferList: pcm.audioBufferList
        )
        guard status == noErr else { throw CocoaError(.fileWriteUnknown) }
        return buffer
    }

    // MARK: - Helpers

    /// Writes a valid interleaved 16-bit PCM stereo WAV of a sine tone.
    private static func writeStereoSineWAV(to url: URL, sampleRate: Int, seconds: Int, frequency: Double) {
        let channels = 2
        let frames = sampleRate * seconds
        let dataBytes = frames * channels * 2

        var data = Data()
        func appendU32(_ v: UInt32) { var le = v.littleEndian; data.append(Swift.withUnsafeBytes(of: &le) { Data($0) }) }
        func appendU16(_ v: UInt16) { var le = v.littleEndian; data.append(Swift.withUnsafeBytes(of: &le) { Data($0) }) }

        data.append(contentsOf: Array("RIFF".utf8))
        appendU32(UInt32(36 + dataBytes))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendU32(16)
        appendU16(1) // PCM
        appendU16(UInt16(channels))
        appendU32(UInt32(sampleRate))
        appendU32(UInt32(sampleRate * channels * 2)) // byte rate
        appendU16(UInt16(channels * 2))              // block align
        appendU16(16)                                // bits
        data.append(contentsOf: Array("data".utf8))
        appendU32(UInt32(dataBytes))

        var samples = Data(count: dataBytes)
        samples.withUnsafeMutableBytes { raw in
            let buffer = raw.baseAddress!.assumingMemoryBound(to: Int16.self)
            for frame in 0..<frames {
                let t = Double(frame) / Double(sampleRate)
                let value = Int16(sin(2 * Double.pi * frequency * t) * 30_000)
                buffer[frame * channels] = value
                buffer[frame * channels + 1] = value
            }
        }
        data.append(samples)
        try? data.write(to: url)
    }

    private static func readHeader(_ url: URL) -> (sampleRate: Int, channels: Int, bits: Int, dataBytes: Int) {
        guard let data = try? Data(contentsOf: url), data.count >= 44 else { return (0, 0, 0, 0) }
        func u16(_ o: Int) -> Int { Int(data[o]) | (Int(data[o + 1]) << 8) }
        func u32(_ o: Int) -> Int { Int(data[o]) | (Int(data[o + 1]) << 8) | (Int(data[o + 2]) << 16) | (Int(data[o + 3]) << 24) }
        return (u32(24), u16(22), u16(34), u32(40))
    }

    private static func rms(_ url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        let format = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              (try? file.read(into: buffer)) != nil, let channel = buffer.floatChannelData else { return 0 }
        let count = Int(buffer.frameLength)
        var sum = 0.0
        for i in 0..<count { let s = Double(channel[0][i]); sum += s * s }
        return (sum / Double(max(1, count))).squareRoot()
    }
}
