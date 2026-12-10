import AVFoundation
import Foundation

/// Waveform peaks for History's player strip: read once per recording off the
/// main actor, then kept in memory for the session and in Caches across
/// launches, so reopening a row draws at once. A port of the iPhone's
/// `WaveformStore`; the bucketing itself is `WaveformLevels`.
enum HistoryWaveformStore {
    private static var memory: [String: [Float]] = [:]
    /// Reads under way, so reopening a row (or switching to the original and
    /// back) before the first read finishes waits for it rather than
    /// decoding a long file a second time.
    private static var reading: [String: Task<[Float]?, Never>] = [:]

    /// The peaks already read for `url` this session, if any.
    static func cached(_ url: URL) -> [Float]? {
        key(for: url).flatMap { memory[$0] }
    }

    /// The peaks for `url`, read from disk or decoded from the audio; nil when
    /// the file is missing or unreadable (the strip then draws flat bars).
    static func peaks(for url: URL) async -> [Float]? {
        guard let key = key(for: url) else { return nil }
        if let hit = memory[key] { return hit }
        if let running = reading[key] { return await running.value }
        let read = Task.detached(priority: .utility) {
            await HistoryWaveformReader.peaks(url: url, key: key, count: WaveformLevels.peakCount)
        }
        reading[key] = read
        let result = await read.value
        reading[key] = nil
        if let result { memory[key] = result }
        return result
    }

    /// File name and size: a trimmed recording and its kept original differ in
    /// both, and a file rewritten in place changes size.
    private static func key(for url: URL) -> String? {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 else { return nil }
        return "\(url.deletingPathExtension().lastPathComponent)-\(size)"
    }
}

nonisolated enum HistoryWaveformReader {
    private static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("VoiceToText/Waveforms", isDirectory: true)
    }

    static func peaks(url: URL, key: String, count: Int) async -> [Float]? {
        let file = directory.appendingPathComponent("\(key).peaks")
        if let data = try? Data(contentsOf: file), data.count == count * MemoryLayout<Float>.size {
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        guard let peaks = await read(url: url, count: count), !Task.isCancelled else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? peaks.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: file, options: .atomic)
        return peaks
    }

    /// Decodes the file as mono Float32 and folds it into `count` buckets.
    private static func read(url: URL, count: Int) async -> [Float]? {
        let asset = AVURLAsset(url: url)
        guard
            let track = try? await asset.loadTracks(withMediaType: .audio).first,
            let duration = try? await asset.load(.duration).seconds,
            duration.isFinite, duration > 0,
            let reader = try? AVAssetReader(asset: asset)
        else { return nil }
        let formats = (try? await track.load(.formatDescriptions)) ?? []
        let sampleRate = formats.first
            .flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mSampleRate } ?? 16_000

        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        var accumulator = WaveformLevels.Accumulator(
            count: count,
            expectedFrames: Int((duration * sampleRate).rounded(.up))
        )
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                return nil
            }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let available = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
            guard available > 0 else { continue }
            if samples.count < available { samples = [Float](repeating: 0, count: available) }
            let copied = samples.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(
                    block,
                    atOffset: 0,
                    dataLength: available * MemoryLayout<Float>.size,
                    destination: $0.baseAddress!
                )
            }
            guard copied == noErr else { continue }
            samples.withUnsafeBufferPointer {
                accumulator.add(UnsafeBufferPointer(rebasing: $0[..<available]))
            }
        }
        guard reader.status == .completed else { return nil }
        return accumulator.levels()
    }
}
