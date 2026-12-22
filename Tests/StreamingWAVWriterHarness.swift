import Foundation

struct StreamingWAVWriterHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw StreamingWAVWriterHarnessFailure(description: message)
    }
}

private func tempURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("vtt-wav-\(UUID().uuidString).wav")
}

private func readUInt32LE(_ data: Data, _ offset: Int) -> UInt32 {
    UInt32(data[offset])
        | (UInt32(data[offset + 1]) << 8)
        | (UInt32(data[offset + 2]) << 16)
        | (UInt32(data[offset + 3]) << 24)
}

@main
struct StreamingWAVWriterHarness {
    static func main() throws {
        try writesValidHeaderAndData()
        try repairsZeroedHeader()
        try repairRejectsHeaderOnlyFile()
        try repairsFileLongerThanAHeaderCanDescribe()
        try stopsAtTheLengthLimit()
        try writeFailureStopsAppendingAndKeepsAlignedAudio()
        print("Streaming WAV writer harness passed")
    }

    private static func writesValidHeaderAndData() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let writer = try StreamingWAVWriter(url: url, sampleRate: 16_000)
        let count = 16_000  // 1 second
        writer.append([Float](repeating: 0.5, count: count))
        try expect(writer.finalize() != nil, "finalize returns a url when audio was written")

        let data = try Data(contentsOf: url)
        try expect(data.count == 44 + count * 2, "file size == header + data bytes")
        try expect(Array(data[0..<4]) == Array("RIFF".utf8), "RIFF magic present")
        try expect(Array(data[8..<12]) == Array("WAVE".utf8), "WAVE magic present")
        try expect(Array(data[36..<40]) == Array("data".utf8), "data magic present")
        try expect(readUInt32LE(data, 40) == UInt32(count * 2), "data-chunk size patched")
        try expect(readUInt32LE(data, 4) == UInt32(36 + count * 2), "RIFF size patched")
    }

    private static func repairsZeroedHeader() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let writer = try StreamingWAVWriter(url: url, sampleRate: 16_000)
        let count = 8_000
        writer.append([Float](repeating: 0.1, count: count))
        _ = writer.finalize()

        // Simulate a crash before finalize: zero the size fields on disk.
        let handle = try FileHandle(forUpdating: url)
        try handle.seek(toOffset: 4); try handle.write(contentsOf: Data([0, 0, 0, 0]))
        try handle.seek(toOffset: 40); try handle.write(contentsOf: Data([0, 0, 0, 0]))
        try handle.close()
        try expect(readUInt32LE(try Data(contentsOf: url), 40) == 0, "header is zeroed (broken)")

        try expect(StreamingWAVWriter.repairHeaderInPlace(at: url), "repair reports success")
        let data = try Data(contentsOf: url)
        try expect(readUInt32LE(data, 40) == UInt32(count * 2), "data size recovered from file length")
        try expect(readUInt32LE(data, 4) == UInt32(data.count - 8), "RIFF size recovered")
    }

    private static func repairRejectsHeaderOnlyFile() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try StreamingWAVWriter(url: url, sampleRate: 16_000)
        _ = writer.finalize()  // header only, no samples
        try expect(!StreamingWAVWriter.repairHeaderInPlace(at: url), "header-only file isn't a recoverable recording")
    }

    /// A 37-hour recording outgrew the 32-bit size fields; repairing it at
    /// launch trapped, so the app crashed every time it was opened.
    private static func repairsFileLongerThanAHeaderCanDescribe() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try StreamingWAVWriter(url: url, sampleRate: 16_000)
        writer.append([Float](repeating: 0.1, count: 100))
        _ = writer.finalize()

        // Sparse, so this takes no real disk space.
        let size: UInt64 = 4_295_113_644
        let handle = try FileHandle(forUpdating: url)
        try handle.truncate(atOffset: size)
        try handle.close()

        try expect(StreamingWAVWriter.repairHeaderInPlace(at: url), "an oversized file is still recoverable")
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        let header = try reader.read(upToCount: 44) ?? Data()
        try expect(readUInt32LE(header, 40) == UInt32(StreamingWAVWriter.maxDataSize), "data size clamped")
        try expect(readUInt32LE(header, 4) == UInt32(StreamingWAVWriter.maxDataSize + 36), "RIFF size clamped")
        try expect(try reader.seekToEnd() == size, "no audio is cut from the disk")
    }

    private static func stopsAtTheLengthLimit() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try StreamingWAVWriter(url: url, sampleRate: 16_000, dataSizeLimit: 2_000)
        writer.append([Float](repeating: 0.1, count: 1_000))
        try expect(!writer.didFail, "filling the limit exactly is fine")
        writer.append([Float](repeating: 0.1, count: 1))
        try expect(writer.failure is WAVLengthLimitError, "going past the limit ends the recording")
        try expect(writer.finalize() != nil, "what fit is kept")
        try expect(try Data(contentsOf: url).count == 44 + 2_000, "the file holds exactly what fit")
    }

    /// Caps this process's file size (RLIMIT_FSIZE) so a write fails part-way
    /// through a buffer — the same shape as a disk filling up mid-conversation,
    /// without needing a full volume.
    private static func writeFailureStopsAppendingAndKeepsAlignedAudio() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let writer = try StreamingWAVWriter(url: url, sampleRate: 16_000)
        let count = 16_000  // 1 second fits under the cap
        writer.append([Float](repeating: 0.25, count: count))
        try expect(!writer.didFail, "writes under the cap succeed")

        // Past the cap the kernel signals SIGXFSZ (which would kill us) and
        // then fails the write with EFBIG; ignore the signal to get the error.
        signal(SIGXFSZ, SIG_IGN)
        var original = rlimit()
        getrlimit(RLIMIT_FSIZE, &original)
        var capped = original
        capped.rlim_cur = rlim_t(44 + count * 2 + 1_001)  // odd: forces a partial, misaligned write
        setrlimit(RLIMIT_FSIZE, &capped)
        writer.append([Float](repeating: 0.25, count: count))
        setrlimit(RLIMIT_FSIZE, &original)
        signal(SIGXFSZ, SIG_DFL)

        try expect(writer.didFail, "a write past the cap sets the failure")
        try expect(writer.totalSamples == count, "failed buffer isn't counted")
        writer.append([Float](repeating: 0.25, count: 100))
        try expect(writer.totalSamples == count, "appends after a failure are dropped")

        try expect(writer.finalize() != nil, "finalize still returns the aligned audio")
        let data = try Data(contentsOf: url)
        try expect(data.count == 44 + count * 2, "partial tail trimmed back to whole samples")
        try expect(readUInt32LE(data, 40) == UInt32(count * 2), "data size matches the aligned audio")
    }
}
