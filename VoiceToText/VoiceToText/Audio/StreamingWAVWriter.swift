import Foundation

/// The recording reached the most audio a WAV header can describe.
nonisolated struct WAVLengthLimitError: Error {}

/// Incrementally writes mono Float32 PCM samples (range -1…1) to a 16-bit
/// little-endian WAV file on disk, so an hour-long meeting streams to storage
/// instead of being held in RAM. The 44-byte header is written up front with
/// placeholder sizes and patched with the real lengths on `finalize()`.
///
/// Not thread-safe: drive it from a single serial queue (the recorder's audio
/// processing queue). `nonisolated` so it runs off the main actor.
nonisolated final class StreamingWAVWriter {
    let url: URL
    private let sampleRate: Int
    private let handle: FileHandle
    private(set) var totalSamples: Int = 0
    private var finalized = false
    /// The first write error (e.g. disk full). FileHandle.write isn't
    /// guaranteed all-or-nothing, so a partial write could byte-misalign the
    /// rest of the file — stop appending entirely and keep what's aligned.
    /// Exposed so the recorder can end the recording instead of letting the
    /// clock run on over audio that's silently being dropped.
    private(set) var failure: Error?
    var didFail: Bool { failure != nil }
    private var samplesSinceHeaderSync = 0

    private static let headerSize = WAVEncoder.headerSize
    private static let bytesPerSample = 2
    /// WAV sizes are 32-bit, and the RIFF one also counts the header after it:
    /// the largest whole-sample data chunk is just under 4 GiB, about 37 hours
    /// at 16 kHz.
    static let maxDataSize = (Int(UInt32.max) - (headerSize - 8)) / bytesPerSample * bytesPerSample
    private let dataSizeLimit: Int

    /// `dataSizeLimit` is lowered only by tests.
    init(url: URL, sampleRate: Int, dataSizeLimit: Int = StreamingWAVWriter.maxDataSize) throws {
        self.url = url
        self.sampleRate = sampleRate
        self.dataSizeLimit = min(dataSizeLimit, Self.maxDataSize)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        self.handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: WAVEncoder.header(sampleRate: sampleRate, dataSize: 0))
    }

    /// Appends one buffer of samples, converting Float32 → Int16 LE.
    func append(_ samples: [Float]) {
        guard !finalized, !didFail, !samples.isEmpty else { return }
        guard (totalSamples + samples.count) * Self.bytesPerSample <= dataSizeLimit else {
            failure = WAVLengthLimitError()
            return
        }
        do {
            try handle.write(contentsOf: WAVEncoder.int16LEData(from: samples))
            totalSamples += samples.count
            // Periodically patch the header so a crash / force-quit / power loss
            // during a long meeting loses at most a few seconds — without this
            // the data-chunk size stays 0 until finalize() and the whole file
            // reads as empty. Seek back to the end afterwards so the next append
            // doesn't clobber the header.
            samplesSinceHeaderSync += samples.count
            if samplesSinceHeaderSync >= sampleRate * 5 {
                samplesSinceHeaderSync = 0
                try patchSizes()
                try handle.seek(toOffset: UInt64(Self.headerSize + totalSamples * Self.bytesPerSample))
                // Patching the header only makes the file *describe* the audio;
                // until the pages reach the disk a panic or power cut can still
                // take back minutes of a long conversation. Flush on the same
                // tick so the header and the samples it accounts for become
                // durable together — a few hundred KB every five seconds.
                try handle.synchronize()
            }
        } catch {
            failure = error
        }
    }

    /// Patches the RIFF + data chunk sizes to match what was written and closes
    /// the file. Returns the playable WAV's URL, or nil if nothing was written.
    @discardableResult
    func finalize() -> URL? {
        guard !finalized else { return totalSamples > 0 ? url : nil }
        finalized = true
        if didFail {
            // A failed write can leave part of a buffer past the last whole
            // sample. Trim back to what `totalSamples` accounts for so the
            // header, the bytes on disk and `durationSeconds` all agree.
            try? handle.truncate(atOffset: UInt64(Self.headerSize + totalSamples * Self.bytesPerSample))
        }
        do {
            try patchSizes()
            try handle.close()
        } catch {
            try? handle.close()
            return nil
        }
        return totalSamples > 0 ? url : nil
    }

    private func patchSizes() throws {
        let dataSize = totalSamples * Self.bytesPerSample
        try handle.seek(toOffset: 4)
        try handle.write(contentsOf: WAVEncoder.uint32LE(UInt32(Self.headerSize - 8 + dataSize)))
        try handle.seek(toOffset: 40)
        try handle.write(contentsOf: WAVEncoder.uint32LE(UInt32(dataSize)))
    }

    /// Recovers a WAV left with a placeholder (0-length) data chunk by an
    /// interrupted recording: rewrites the RIFF + data sizes from the file's
    /// actual byte count so the audio becomes playable/decodable. Returns true
    /// when the repaired file holds real audio. Used by launch-time recovery.
    /// A file longer than a WAV can describe gets the largest size that fits:
    /// all but its last moments play, and nothing is cut from the disk.
    @discardableResult
    static func repairHeaderInPlace(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forUpdating: url) else { return false }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > UInt64(headerSize) else { return false }
        let dataSize = min(Int(size) - headerSize, maxDataSize)
        do {
            try handle.seek(toOffset: 4)
            try handle.write(contentsOf: WAVEncoder.uint32LE(UInt32(headerSize - 8 + dataSize)))
            try handle.seek(toOffset: 40)
            try handle.write(contentsOf: WAVEncoder.uint32LE(UInt32(dataSize)))
        } catch {
            return false
        }
        return dataSize > 0
    }

    /// Closes and deletes the file without finalizing — for cancelled recordings.
    func discard() {
        finalized = true
        try? handle.close()
        try? FileManager.default.removeItem(at: url)
    }

    var durationSeconds: Double {
        sampleRate > 0 ? Double(totalSamples) / Double(sampleRate) : 0
    }
}
