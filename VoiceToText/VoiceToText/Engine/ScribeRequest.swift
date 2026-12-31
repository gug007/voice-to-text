import Foundation

/// What is sent to ElevenLabs' Scribe models: the upload that transcribes a
/// finished recording, and the parameters a live session opens with.
///
/// Foundation-only, so `Tests/ScribeRequestHarness.swift` can pin every field
/// and byte.
nonisolated struct ScribeRequest: Sendable {
    let modelId: String
    /// A code from `ScribeLanguage`, or nil for Scribe to detect it.
    var languageCode: String?
    /// Asks who said each word, and when: for a conversation or a file. A
    /// dictation has one speaker and needs neither.
    let labelsSpeakers: Bool
    var boundary = "Boundary-\(UUID().uuidString)"

    /// Raw samples (`pcm_s16le_16`): ElevenLabs starts on them sooner than on
    /// a WAV, and takes them at this rate only.
    static let sampleRate = 16_000
    /// ElevenLabs refuses audio under 100 ms.
    static let minimumSamples = sampleRate / 10
    /// How many samples are converted at a time, so an hour of audio is never
    /// in memory twice.
    static let blockSamples = 1 << 18

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    var fields: [(name: String, value: String)] {
        var fields: [(name: String, value: String)] = [
            ("model_id", modelId),
            ("file_format", "pcm_s16le_16"),
            // On by default, which writes "(laughter)" into the text.
            ("tag_audio_events", "false"),
            ("diarize", labelsSpeakers ? "true" : "false"),
            ("timestamps_granularity", labelsSpeakers ? "word" : "none"),
        ]
        if let languageCode { fields.append(("language_code", languageCode)) }
        return fields
    }

    /// The body up to the samples.
    var head: Data {
        var text = ""
        for (name, value) in fields {
            text += "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
        }
        text += "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.pcm\"\r\n"
        text += "Content-Type: application/octet-stream\r\n\r\n"
        return Data(text.utf8)
    }

    /// The body after the samples.
    var tail: Data { Data("\r\n--\(boundary)--\r\n".utf8) }

    func bodySize(sampleCount: Int) -> Int64 {
        Int64(head.count + sampleCount * MemoryLayout<Int16>.size + tail.count)
    }

    /// Writes the whole body to a new file at `url` that only the user can
    /// read. Stops when the task is cancelled; the caller deletes the file.
    func writeBody(samples: [Float], to url: URL) throws {
        guard FileManager.default.createFile(
            atPath: url.path, contents: head, attributes: [.posixPermissions: 0o600]
        ) else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path]) }
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.seekToEnd()
        for start in stride(from: 0, to: samples.count, by: Self.blockSamples) {
            try Task.checkCancellation()
            let block = samples[start..<min(start + Self.blockSamples, samples.count)]
            try autoreleasepool { try file.write(contentsOf: WAVEncoder.int16LEData(from: Array(block))) }
        }
        try file.write(contentsOf: tail)
    }

    /// Seconds without a byte either way before the request is given up on.
    /// The server says nothing while it works, at 27 to 107 times real time,
    /// so this allows for ten times: a minute of audio gets 66 s, ten hours
    /// get 61 minutes.
    static func timeout(sampleCount: Int) -> TimeInterval {
        60 + Double(sampleCount) / Double(sampleRate) / 10
    }

    // MARK: - Live

    /// Whether a live session is opened with the Language setting. Scribe v2
    /// Realtime keeps the exact session it shipped with.
    static func takesLanguage(liveModelId: String) -> Bool {
        liveModelId == "scribe_v3_live"
    }

    /// `language` is the raw setting.
    static func liveQueryItems(modelId: String, audioFormat: String, language: String?) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "model_id", value: modelId),
            URLQueryItem(name: "audio_format", value: audioFormat),
            // VAD auto-commits on natural pauses, which keeps long dictation
            // within the server buffer and yields incremental committed text.
            URLQueryItem(name: "commit_strategy", value: "vad"),
        ]
        if takesLanguage(liveModelId: modelId), let code = ScribeLanguage.code(language) {
            items.append(URLQueryItem(name: "language_code", value: code))
        }
        return items
    }
}
