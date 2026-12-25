import Foundation

struct HistoryIndexCodecHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw HistoryIndexCodecHarnessFailure(description: message)
    }
}

private func makeEntry(id: UUID = UUID(), offset: TimeInterval, source: RecordingHistoryEntry.Source? = nil) -> RecordingHistoryEntry {
    RecordingHistoryEntry(
        id: id,
        createdAt: Date(timeIntervalSinceReferenceDate: offset),
        transcript: "hello",
        audioFileName: "\(id.uuidString).wav",
        durationSeconds: 1.5,
        sampleRate: 16_000,
        modelId: "parakeet",
        modelName: "Parakeet",
        source: source,
        isFavorite: true
    )
}

/// A row as a newer build might write it: a `source` this build has no case
/// for, plus a field it has never heard of.
private let futureRow = """
{
  "id": "6B0F4C1E-7A4D-4F7E-9D55-2B1C8E3A9F10",
  "createdAt": "2026-09-01T10:00:00Z",
  "transcript": "from the future",
  "audioFileName": "future.wav",
  "durationSeconds": 12.25,
  "sampleRate": 16000,
  "source": "phoneCall",
  "isFavorite": false,
  "chapters": [{"title": "Intro", "start": 0}, {"title": "Wrap-up", "start": 9.5}],
  "note": null
}
"""

/// Parses JSON with Foundation's own parser, independent of the codec, so
/// equivalence checks don't just compare the codec against itself.
private func parsed(_ data: Data) throws -> NSObject {
    guard let object = try JSONSerialization.jsonObject(with: data) as? NSObject else {
        throw HistoryIndexCodecHarnessFailure(description: "JSONSerialization returned a non-object")
    }
    return object
}

private func encodedIndex(_ entries: [RecordingHistoryEntry]) throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return try encoder.encode(entries)
}

/// Splices raw JSON rows into an index array alongside encoded entries.
private func index(entries: [RecordingHistoryEntry], rawRows: [String]) throws -> Data {
    let encoded = String(decoding: try encodedIndex(entries), as: UTF8.self)
    let inner = encoded.dropFirst().dropLast()
    let parts = (inner.isEmpty ? [] : [String(inner)]) + rawRows
    return Data("[\(parts.joined(separator: ","))]".utf8)
}

@main
struct HistoryIndexCodecHarness {
    static func main() throws {
        try validIndexRoundTrips()
        try unknownSourceRowIsPassedThroughAndWrittenBack()
        try rowMissingRequiredKeyIsPassedThrough()
        try passthroughKeepsJSONTypes()
        try nonArrayOrGarbageIsUnclean()
        try referencedAudioIncludesPassthroughRows()
        try keptOriginalsRoundTripAndStayReferenced()
        try screenVideosRoundTripAndStayReferenced()
        try theAppPastedIntoIsOptional()
        try indexWithoutOriginalsDecodesWithNone()
        try emptyArrayIsClean()
        try quarantineBlocksReaping()
        try onlyWAVsOlderThanTheIndexAreReaped()
        try aCrashBeforeTheFilesGoLeavesOrphans()
        try everyRecordingTheIndexListsIsKnown()
        print("History index codec harness passed")
    }

    private static func validIndexRoundTrips() throws {
        let entries = [makeEntry(offset: 300, source: .meeting), makeEntry(offset: 200), makeEntry(offset: 100, source: .dictation)]
        let decoded = try HistoryIndexCodec.decode(encodedIndex(entries))
        try expect(decoded.entries == entries, "every valid row decodes, in order")
        try expect(decoded.passthrough.isEmpty, "a valid index has no passthrough rows")

        let written = try HistoryIndexCodec.encode(entries: decoded.entries, passthrough: decoded.passthrough)
        try expect(try HistoryIndexCodec.decode(written) == decoded, "encode → decode round-trips")
        let text = String(decoding: written, as: UTF8.self)
        try expect(text.contains("\n  "), "written index is pretty-printed")
        try expect(
            text.range(of: "\"audioFileName\"")!.lowerBound < text.range(of: "\"createdAt\"")!.lowerBound,
            "written index has sorted keys"
        )
    }

    private static func unknownSourceRowIsPassedThroughAndWrittenBack() throws {
        let entries = [makeEntry(offset: 2), makeEntry(offset: 1)]
        let decoded = try HistoryIndexCodec.decode(index(entries: entries, rawRows: [futureRow]))
        try expect(decoded.entries == entries, "the other rows still load")
        try expect(decoded.passthrough.count == 1, "the unknown-source row is kept, not dropped")
        try expect(decoded.passthrough[0].audioFileName == "future.wav", "passthrough row exposes its audio file")

        let written = try HistoryIndexCodec.encode(entries: decoded.entries, passthrough: decoded.passthrough)
        guard let rows = try parsed(written) as? [NSObject], rows.count == 3 else {
            throw HistoryIndexCodecHarnessFailure(description: "written index keeps all three rows")
        }
        try expect(rows[2] == (try parsed(Data(futureRow.utf8))), "passthrough row is written back equivalent")
        try expect(try HistoryIndexCodec.decode(written) == decoded, "a second load sees the same split")
    }

    private static func rowMissingRequiredKeyIsPassedThrough() throws {
        // No `transcript`: a required key, so the row can't be an entry.
        let partial = """
        {"id": "\(UUID().uuidString)", "createdAt": "2026-01-01T00:00:00Z", "audioFileName": "partial.wav", "durationSeconds": 1, "sampleRate": 16000}
        """
        let entry = makeEntry(offset: 5)
        let decoded = try HistoryIndexCodec.decode(index(entries: [entry], rawRows: [partial, "42"]))
        try expect(decoded.entries == [entry], "the valid row still loads")
        try expect(decoded.passthrough.count == 2, "the partial row and a stray scalar are both kept")
        try expect(decoded.passthrough[0].audioFileName == "partial.wav", "partial row's audio file is read")
        try expect(decoded.passthrough[1].audioFileName == nil, "a non-object row names no audio file")
    }

    private static func passthroughKeepsJSONTypes() throws {
        let decoded = try HistoryIndexCodec.decode(Data(#"[{"flag": true, "count": 1, "ratio": 1.5, "big": 9007199254740993}]"#.utf8))
        guard case .object(let fields)? = decoded.passthrough.first?.json else {
            throw HistoryIndexCodecHarnessFailure(description: "an unrecognized object is passed through as an object")
        }
        try expect(fields["flag"] == .bool(true), "a bool stays a bool, not the number 1")
        try expect(fields["count"] == .int(1), "an integer stays an integer")
        try expect(fields["ratio"] == .double(1.5), "a fraction stays a double")
        try expect(fields["big"] == .int(9_007_199_254_740_993), "a large integer keeps full precision")
    }

    private static func nonArrayOrGarbageIsUnclean() throws {
        let unreadable = [
            #"{"id": "not-an-array"}"#,
            "not json at all",
            "[{\"id\": ",
            "",
        ]
        for text in unreadable {
            var threw = false
            do { _ = try HistoryIndexCodec.decode(Data(text.utf8)) } catch { threw = true }
            try expect(threw, "unreadable index reports unclean: \(text.debugDescription)")
        }
    }

    private static func referencedAudioIncludesPassthroughRows() throws {
        let entry = makeEntry(offset: 1)
        let decoded = try HistoryIndexCodec.decode(index(entries: [entry], rawRows: [futureRow, "null"]))
        let referenced = HistoryIndexCodec.referencedAudio(entries: decoded.entries, passthrough: decoded.passthrough)
        try expect(referenced == [entry.audioFileName, "future.wav"], "entries' and passthrough rows' WAVs are referenced")
    }

    private static func keptOriginalsRoundTripAndStayReferenced() throws {
        let id = UUID()
        let trimmed = RecordingHistoryEntry(
            id: id,
            createdAt: Date(timeIntervalSinceReferenceDate: 5),
            transcript: "trimmed",
            audioFileName: "\(id.uuidString).wav",
            durationSeconds: 750,
            sampleRate: 16_000,
            modelId: nil,
            modelName: nil,
            source: .meeting,
            originalAudio: .init(fileName: "\(id.uuidString)-original.wav", durationSeconds: 3_730)
        )
        let plain = makeEntry(offset: 1)
        let written = try HistoryIndexCodec.encode(entries: [trimmed, plain], passthrough: [])
        let decoded = try HistoryIndexCodec.decode(written)
        try expect(decoded.entries == [trimmed, plain], "a kept original round-trips")
        try expect(decoded.entries[0].originalAudio?.durationSeconds == 3_730, "with its duration")
        try expect(decoded.entries[1].originalAudio == nil, "and a row without one stays without")

        // A newer build's row (unknown source) that kept an original: both files stay referenced.
        let futureWithOriginal = futureRow.replacingOccurrences(
            of: "\"note\": null",
            with: "\"note\": null, \"originalAudio\": {\"fileName\": \"future-original.wav\", \"durationSeconds\": 99}"
        )
        let mixed = try HistoryIndexCodec.decode(index(entries: [trimmed], rawRows: [futureWithOriginal]))
        try expect(mixed.passthrough.count == 1, "the future row passes through")
        try expect(mixed.passthrough[0].audioFileNames == ["future.wav", "future-original.wav"], "naming both its files")
        let referenced = HistoryIndexCodec.referencedAudio(entries: mixed.entries, passthrough: mixed.passthrough)
        try expect(
            referenced == [trimmed.audioFileName, "\(id.uuidString)-original.wav", "future.wav", "future-original.wav"],
            "every kept original is referenced, so the launch sweep never reaps one (\(referenced))"
        )
    }

    private static func screenVideosRoundTripAndStayReferenced() throws {
        let id = UUID()
        let filmed = RecordingHistoryEntry(
            id: id,
            createdAt: Date(timeIntervalSinceReferenceDate: 5),
            transcript: "filmed",
            audioFileName: "\(id.uuidString).wav",
            durationSeconds: 750,
            sampleRate: 16_000,
            modelId: nil,
            modelName: nil,
            source: .meeting,
            videoFileName: "\(id.uuidString).mp4"
        )
        let decoded = try HistoryIndexCodec.decode(HistoryIndexCodec.encode(entries: [filmed], passthrough: []))
        try expect(decoded.entries == [filmed], "a screen video round-trips")

        let futureWithVideo = futureRow.replacingOccurrences(
            of: "\"note\": null",
            with: "\"note\": null, \"videoFileName\": \"future.mp4\""
        )
        let mixed = try HistoryIndexCodec.decode(index(entries: [filmed], rawRows: [futureWithVideo]))
        let referenced = HistoryIndexCodec.referencedAudio(entries: mixed.entries, passthrough: mixed.passthrough)
        try expect(
            referenced == [filmed.audioFileName, "\(id.uuidString).mp4", "future.wav", "future.mp4"],
            "every screen video is referenced, so the launch sweep never reaps one (\(referenced))"
        )
    }

    private static func theAppPastedIntoIsOptional() throws {
        let app = RecordingHistoryEntry.PasteDestination(bundleID: "com.apple.Notes", name: "Notes")
        let pasted = makeEntry(offset: 1).updatingPastedInto(app)
        let plain = makeEntry(offset: 2)
        let decoded = try HistoryIndexCodec.decode(encodedIndex([pasted, plain]))
        try expect(decoded.entries.count == 2 && decoded.passthrough.isEmpty, "both rows decode")
        try expect(decoded.entries.map(\.pastedInto) == [app, nil], "the app is kept, and absent where nothing was pasted")
    }

    private static func indexWithoutOriginalsDecodesWithNone() throws {
        let legacy = #"[{"id":"0D9C8B7A-6F5E-4D3C-8B2A-190817161514","createdAt":"2026-01-01T00:00:00Z","transcript":"t","audioFileName":"a.wav","durationSeconds":1,"sampleRate":16000,"source":"meeting"}]"#
        let decoded = try HistoryIndexCodec.decode(Data(legacy.utf8))
        try expect(decoded.entries.count == 1 && decoded.passthrough.isEmpty, "an index from before kept originals decodes")
        try expect(decoded.entries[0].originalAudio == nil, "with no original")
        try expect(decoded.entries[0].audioFileNames == ["a.wav"], "and owns only its audio")
        let rewritten = String(decoding: try HistoryIndexCodec.encode(entries: decoded.entries, passthrough: []), as: UTF8.self)
        try expect(!rewritten.contains("originalAudio"), "writing it back adds no originalAudio key")
        try expect(!rewritten.contains("videoFileName"), "and an audio-only row no videoFileName key")
    }

    private static func emptyArrayIsClean() throws {
        let decoded = try HistoryIndexCodec.decode(Data("[]".utf8))
        try expect(decoded.entries.isEmpty && decoded.passthrough.isEmpty, "an empty array decodes to nothing")
        let written = try HistoryIndexCodec.encode(entries: [], passthrough: [])
        try expect(try HistoryIndexCodec.decode(written) == decoded, "an empty index round-trips")
    }

    private static func quarantineBlocksReaping() throws {
        let name = HistoryIndexCodec.quarantineFileName(at: Date(timeIntervalSince1970: 0))
        try expect(name == "index.corrupt-19700101T000000Z.json", "quarantine name is a UTC timestamp: \(name)")

        let clean = ["index.json", "a.wav"]
        try expect(HistoryIndexCodec.mayReapOrphans(loadWasClean: true, directoryFileNames: clean), "clean load reaps")
        try expect(HistoryIndexCodec.mayReapOrphans(loadWasClean: true, directoryFileNames: []), "fresh install reaps")
        try expect(!HistoryIndexCodec.mayReapOrphans(loadWasClean: false, directoryFileNames: clean), "unclean load never reaps")
        try expect(
            !HistoryIndexCodec.mayReapOrphans(loadWasClean: true, directoryFileNames: clean + [name]),
            "a quarantined index blocks reaping on later launches"
        )
    }

    /// The index is written before the files it lets go of are deleted. A crash
    /// in between must leave files the next launch reaps, and only those.
    private static func aCrashBeforeTheFilesGoLeavesOrphans() throws {
        let landed = Date(timeIntervalSinceReferenceDate: 1_000)
        let indexWritten = landed.addingTimeInterval(60)
        func reaped(_ name: String, listing entries: [RecordingHistoryEntry]) throws -> Bool {
            let decoded = try HistoryIndexCodec.decode(HistoryIndexCodec.encode(entries: entries, passthrough: []))
            let referenced = HistoryIndexCodec.referencedAudio(entries: decoded.entries, passthrough: decoded.passthrough)
            return !referenced.contains(name)
                && HistoryIndexCodec.mayReapOrphanWAV(modified: landed, indexModified: indexWritten)
        }
        let deleted = makeEntry(offset: 1)
        let expired = makeEntry(offset: 2)
        let kept = makeEntry(offset: 3)
        let index = [kept, expired.removingAudio()]
        try expect(try reaped(deleted.audioFileName, listing: index), "a deleted recording's audio goes, and its row is already gone")
        try expect(try reaped(expired.audioFileName, listing: index), "so does the audio of a row that keeps its text only")
        try expect(try !reaped(kept.audioFileName, listing: index), "a listed row's audio stays")

        let decoded = try HistoryIndexCodec.decode(HistoryIndexCodec.encode(entries: index, passthrough: []))
        try expect(decoded.entries.map(\.isTextOnly) == [false, true], "text-only rows are told apart after a relaunch")
        let plain = String(decoding: try HistoryIndexCodec.encode(entries: [kept], passthrough: []), as: UTF8.self)
        try expect(!plain.contains("audioRemoved"), "a row with its audio writes no key")
    }

    private static func everyRecordingTheIndexListsIsKnown() throws {
        let entry = makeEntry(offset: 1)
        let decoded = try HistoryIndexCodec.decode(index(entries: [entry], rawRows: [futureRow, "42"]))
        try expect(
            HistoryIndexCodec.listedIDs(entries: decoded.entries, passthrough: decoded.passthrough)
                == [entry.id, UUID(uuidString: "6B0F4C1E-7A4D-4F7E-9D55-2B1C8E3A9F10")!],
            "a newer build's row counts too, so its iPhone copy isn't taken for a leftover"
        )
    }

    private static func onlyWAVsOlderThanTheIndexAreReaped() throws {
        let index = Date(timeIntervalSinceReferenceDate: 1_000)
        let reap = HistoryIndexCodec.mayReapOrphanWAV
        try expect(reap(index.addingTimeInterval(-1), index), "a WAV older than the index is a true orphan")
        try expect(!reap(index, index), "a WAV dated the same as the index is kept")
        try expect(!reap(index.addingTimeInterval(1), index), "a WAV newer than the index (its row's write failed) is kept")
        try expect(!reap(index.addingTimeInterval(-1), nil), "with no index date nothing is reaped")
        try expect(!reap(nil, index), "a WAV with no date is kept")
    }
}
