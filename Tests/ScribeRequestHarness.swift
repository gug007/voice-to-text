import Foundation

struct ScribeRequestHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw ScribeRequestHarnessFailure(description: message) }
}

@main
struct ScribeRequestHarness {
    static func main() async throws {
        try everyFieldIsPinned()
        try theBodyIsBytePerfect()
        try theFileIsPrivate()
        try await cancellingStopsTheWriting()
        try theTimeoutGrowsWithTheAudio()
        try onlyListedLanguagesAreSent()
        try theMenuOffersWhatEveryModelTakes()
        try liveSessionsArePinned()
        try oneSpeakerIsPlainText()
        try severalSpeakersGetALineEach()
        try wordsWithoutASpeakerStayWithTheTurn()
        try aMarkOnItsOwnStaysWithTheTurn()
        try spacingIsNeitherLostNorDoubled()
        try languagesWithoutSpacesGainNone()
        try soundsAreNotWords()
        try anOddAnswerStillGivesTheText()
        try pausesLineUpWithTheWords()
        try sentencesWithoutSpacesAreLaidOutUntimed()
        print("Scribe request harness passed")
    }

    // MARK: - Request

    private static func request(labels: Bool, language: String? = nil) -> ScribeRequest {
        ScribeRequest(modelId: "scribe_v3", languageCode: language, labelsSpeakers: labels, boundary: "B")
    }

    private static func everyFieldIsPinned() throws {
        func sent(_ request: ScribeRequest) -> [String] { request.fields.map { "\($0.name)=\($0.value)" } }
        let always = ["model_id=scribe_v3", "file_format=pcm_s16le_16", "tag_audio_events=false"]
        try expect(sent(request(labels: false)) == always + ["diarize=false", "timestamps_granularity=none"],
                   "a dictation: \(sent(request(labels: false)))")
        try expect(sent(request(labels: true)) == always + ["diarize=true", "timestamps_granularity=word"],
                   "a conversation: \(sent(request(labels: true)))")
        try expect(sent(request(labels: true, language: "deu")).last == "language_code=deu", "the language when there is one")
        // ElevenLabs charges extra for a request that has any.
        try expect(!sent(request(labels: true, language: "deu")).contains { $0.contains("keyterms") }, "never keyterms")
        try expect(ScribeRequest(modelId: "m", labelsSpeakers: true).boundary != ScribeRequest(modelId: "m", labelsSpeakers: true).boundary,
                   "each request has a boundary of its own")
    }

    private static func write(_ samples: [Float], as request: ScribeRequest) throws -> (data: Data, mode: Int) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scribe-request-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        try request.writeBody(samples: samples, to: url)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        return (try Data(contentsOf: url), mode ?? 0)
    }

    private static func theBodyIsBytePerfect() throws {
        let request = request(labels: false, language: "eng")
        try expect(request.contentType == "multipart/form-data; boundary=B", request.contentType)
        let body = try write([0, 1, -1, 0.5, 2, -2], as: request).data
        var expected = Data("""
        --B\r
        Content-Disposition: form-data; name="model_id"\r
        \r
        scribe_v3\r
        --B\r
        Content-Disposition: form-data; name="file_format"\r
        \r
        pcm_s16le_16\r
        --B\r
        Content-Disposition: form-data; name="tag_audio_events"\r
        \r
        false\r
        --B\r
        Content-Disposition: form-data; name="diarize"\r
        \r
        false\r
        --B\r
        Content-Disposition: form-data; name="timestamps_granularity"\r
        \r
        none\r
        --B\r
        Content-Disposition: form-data; name="language_code"\r
        \r
        eng\r
        --B\r
        Content-Disposition: form-data; name="file"; filename="audio.pcm"\r
        Content-Type: application/octet-stream\r
        \r

        """.utf8)
        // Little-endian, with no WAV header, and clamped rather than wrapped.
        expected.append(contentsOf: [0, 0, 0xFF, 0x7F, 0x01, 0x80, 0x00, 0x40, 0xFF, 0x7F, 0x01, 0x80])
        expected.append(Data("\r\n--B--\r\n".utf8))
        try expect(body == expected, "the bytes on the wire:\n\(String(decoding: body, as: UTF8.self))")
        try expect(request.bodySize(sampleCount: 6) == Int64(expected.count), "and how many")

        for count in [0, 1, ScribeRequest.blockSamples - 1, ScribeRequest.blockSamples, ScribeRequest.blockSamples * 2 + 7] {
            let samples = (0..<count).map { Float($0 % 2_000 - 1_000) / 1_000 }
            let body = try write(samples, as: request).data
            try expect(body == request.head + WAVEncoder.int16LEData(from: samples) + request.tail, "\(count) samples, block by block")
            try expect(request.bodySize(sampleCount: count) == Int64(body.count), "\(count) samples take \(body.count) bytes")
        }
    }

    private static func theFileIsPrivate() throws {
        let mode = try write([0], as: request(labels: false)).mode
        try expect(mode == 0o600, "only the user can read the audio: \(String(mode, radix: 8))")
    }

    private static func cancellingStopsTheWriting() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scribe-request-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        let request = request(labels: false)
        let writing = Task.detached {
            while !Task.isCancelled { await Task.yield() }
            try request.writeBody(samples: [0, 0], to: url)
        }
        writing.cancel()
        guard case .failure(let error) = await writing.result, error is CancellationError else {
            throw ScribeRequestHarnessFailure(description: "a cancelled task writes no audio")
        }
    }

    private static func theTimeoutGrowsWithTheAudio() throws {
        func seconds(_ minutes: Int) -> TimeInterval { ScribeRequest.timeout(sampleCount: minutes * 60 * ScribeRequest.sampleRate) }
        try expect(seconds(0) == 60 && seconds(1) == 66, "a short take isn't left hanging: \(seconds(1))")
        for minutes in [1, 60, 600, 900] {
            try expect(seconds(minutes) > 2 * Double(minutes * 60) / 27, "\(minutes) min leaves room at the slowest speed: \(seconds(minutes))")
        }
    }

    // MARK: - Language

    private static func onlyListedLanguagesAreSent() throws {
        for (setting, code) in [
            ("en", "eng"), ("eng", "eng"), ("EN", "eng"), (" de ", "deu"), ("zh", "zho"), ("yue", "yue"),
            ("no", "nor"), ("he", "heb"), ("iw", "heb"), ("uk", "ukr"), ("hy", "hye"), ("fil", "fil"), ("ga", "gle"),
        ] {
            try expect(ScribeLanguage.code(setting) == code, "\(setting) is \(code): \(ScribeLanguage.code(setting) ?? "nil")")
        }
        for setting in [
            nil, "", " ", "en-US", "en_US", "pt-BR", "english", "e", "xx", "zzz", "12", "eu", "sq", "la", "haw", "en,de", "еn", "auto",
        ] {
            try expect(ScribeLanguage.code(setting) == nil, "\(setting ?? "nil") is left out: \(ScribeLanguage.code(setting) ?? "nil")")
        }
        try expect(ScribeLanguage.supported.count == 100, "ElevenLabs lists 100: \(ScribeLanguage.supported.count)")
        for code in ScribeLanguage.supported {
            try expect(ScribeLanguage.code(code) == code, "\(code) is sent as it is listed")
        }
    }

    private static func theMenuOffersWhatEveryModelTakes() throws {
        let menu = ScribeLanguage.menuCodes
        try expect(menu.isSubset(of: SpokenLanguages.whisperLanguageCodes), "the setting is the Whisper models' too")
        try expect(menu.isSuperset(of: ["en", "de", "ru", "hy", "ja", "zh", "ar", "hi", "no"]), "the usual ones: \(menu.sorted())")
        try expect(menu.isDisjoint(with: ["eu", "sq", "la", "yo"]), "none that Scribe would have to guess at")
        try expect(menu.count == 80, "80 of them: \(menu.count)")
    }

    // MARK: - Live

    private static func liveSessionsArePinned() throws {
        func query(_ model: String, _ language: String?) -> String {
            var components = URLComponents(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
            components.queryItems = ScribeRequest.liveQueryItems(modelId: model, audioFormat: "pcm_16000", language: language)
            return components.url!.absoluteString
        }
        let v2 = "wss://api.elevenlabs.io/v1/speech-to-text/realtime?model_id=scribe_v2_realtime&audio_format=pcm_16000&commit_strategy=vad"
        for language in [nil, "de", "en-US"] {
            try expect(query("scribe_v2_realtime", language) == v2, "Scribe v2 Realtime's session never changes: \(query("scribe_v2_realtime", language))")
        }
        let v3 = "wss://api.elevenlabs.io/v1/speech-to-text/realtime?model_id=scribe_v3_live&audio_format=pcm_16000&commit_strategy=vad"
        try expect(query("scribe_v3_live", nil) == v3, query("scribe_v3_live", nil))
        try expect(query("scribe_v3_live", "de") == v3 + "&language_code=deu", query("scribe_v3_live", "de"))
        try expect(query("scribe_v3_live", "en-US") == v3, "a code it might refuse is left out")
    }

    // MARK: - Answer

    private typealias Item = (text: String, type: String, start: Double?, end: Double?, speaker: String?)

    private static func parse(_ text: String, _ items: [Item]) throws -> ScribeTranscript {
        let words: [[String: Any]] = items.map {
            [
                "text": $0.text, "type": $0.type, "logprob": -0.1,
                "start": $0.start ?? NSNull(), "end": $0.end ?? NSNull(), "speaker_id": $0.speaker ?? NSNull(),
            ]
        }
        let body: [String: Any] = [
            "language_code": "eng", "language_probability": 0.98, "text": text, "words": words, "transcription_id": "x",
        ]
        return try ScribeTranscript.parse(JSONSerialization.data(withJSONObject: body))
    }

    /// "A:Hello there. B:Hi." as ElevenLabs answers it: a word at a time, half
    /// a second each, with a space item between two words that belongs to
    /// whoever spoke before it.
    private static func said(_ turns: [(speaker: String?, text: String)]) -> [Item] {
        var items: [Item] = []
        var time = 0.0
        for turn in turns {
            for word in turn.text.split(separator: " ") {
                if let last = items.last { items.append((" ", "spacing", time - 0.1, time, last.speaker)) }
                items.append((String(word), "word", time, time + 0.4, turn.speaker))
                time += 0.5
            }
        }
        return items
    }

    private static func oneSpeakerIsPlainText() throws {
        let text = "Hello there. How are you?"
        let transcript = try parse(" \(text)\n", said([("speaker_0", text)]))
        try expect(transcript.text == text, "a dictation is the text: \(transcript.text)")
        try expect(transcript.conversation.text == text, "and so is a talk by one person: \(transcript.conversation.text)")
        try expect(transcript.conversation.pauses?.count == 4, "with its pauses: \(transcript.conversation.pauses ?? [])")
        let unnamed = try parse(text, said([(nil, text)]))
        try expect(unnamed.conversation.text == text, "nobody named reads as one: \(unnamed.conversation.text)")
    }

    private static func severalSpeakersGetALineEach() throws {
        let transcript = try parse("Hi all. Hello! Shall we? Yes, let's.", said([
            ("speaker_3", "Hi all."), ("speaker_0", "Hello!"), ("speaker_3", "Shall we?"), ("speaker_1", "Yes, let's."),
        ])).conversation
        try expect(transcript.text == "Speaker 1: Hi all.\nSpeaker 2: Hello!\nSpeaker 1: Shall we?\nSpeaker 3: Yes, let's.",
                   "numbered as they first speak: \(transcript.text)")
        try expect(transcript.pauses == nil, "a labeled transcript is laid out by its turns")
        try expect(SpeakerRelabeler.speakerLabels(in: transcript.text) == ["Speaker 1", "Speaker 2", "Speaker 3"],
                   "History, exports and renaming read the labels")
        var corrections = TermCorrections.Prepared([])
        try expect(TranscriptParagraphs.process(transcript, corrections: &corrections) == transcript.text, "and the layout keeps the lines")
    }

    private static func wordsWithoutASpeakerStayWithTheTurn() throws {
        let transcript = try parse("", said([
            (nil, "So"), ("speaker_0", "we begin"), (nil, "now."), ("speaker_1", "Good."), (nil, "Very good."), ("speaker_0", "Right."),
        ])).conversation.text
        try expect(transcript == "Speaker 1: So we begin now.\nSpeaker 2: Good. Very good.\nSpeaker 1: Right.", transcript)
    }

    private static func aMarkOnItsOwnStaysWithTheTurn() throws {
        func cleaned(_ items: [Item]) throws -> String {
            var corrections = TermCorrections.Prepared([])
            return TranscriptParagraphs.process(try parse("", items).conversation, corrections: &corrections)
        }
        for mark in [".", ",", "?", "…", "。"] {
            let lines = try cleaned([
                ("Hello", "word", 0, 1, "a"), (mark, "word", 1, 1, "b"), (" ", "spacing", 1, 1, "b"), ("Yes", "word", 1, 2, "b"),
            ])
            try expect(lines == "Speaker 1: Hello\(mark)\nSpeaker 2: Yes", "\(mark) ends what was said: \(lines)")
        }
        for mark in ["「", "《", "¿", "$", "“", "("] {
            for speaker in ["a", "b", nil] {
                let lines = try cleaned([
                    ("Hello.", "word", 0, 1, "a"), (" ", "spacing", 1, 1, "a"), (mark, "word", 1, 1, speaker), ("Yes", "word", 1, 2, "b"),
                ])
                try expect(lines == "Speaker 1: Hello.\nSpeaker 2: \(mark)Yes", "\(mark) begins what is said next: \(lines)")
            }
        }
        for sign in ["€", "€.", "₽"] {
            let lines = try cleaned([
                ("Das", "word", 0, 1, "a"), (" ", "spacing", 1, 1, "a"), ("100", "word", 1, 2, "a"), (" ", "spacing", 2, 2, "a"),
                (sign, "word", 2, 2, "a"), (" ", "spacing", 2, 2, "a"), ("Gut", "word", 3, 4, "b"),
            ])
            try expect(lines == "Speaker 1: Das 100 \(sign)\nSpeaker 2: Gut", "\(sign) stays with its amount: \(lines)")
        }
        let quoted = try cleaned([
            ("“", "word", 0, 0, "b"), ("Hello", "word", 0, 1, "a"), ("”", "word", 1, 1, nil), (" ", "spacing", 1, 1, "a"),
            ("5", "word", 1, 2, "b"), ("%", "word", 2, 2, "b"),
        ])
        try expect(quoted == "Speaker 1: “Hello”\nSpeaker 2: 5%", "one before the first word isn't lost: \(quoted)")
        let alone = try parse("...", [("...", "word", 0, 1, "a")]).conversation.text
        try expect(alone == "...", "nor one with no words at all: \(alone)")
    }

    private static func spacingIsNeitherLostNorDoubled() throws {
        let transcript = try parse("", [
            (" ", "spacing", 0, 0, "a"), ("One", "word", 0, 1, "a"), (" ", "spacing", 1, 1, "b"), ("two,", "word", 1, 2, "a"),
            (" ", "spacing", 2, 2, "a"), ("  ", "spacing", 2, 2, nil), (" three", "word", 2, 3, "a"), ("\n", "spacing", 3, 3, "a"),
            ("four.", "word", 3, 4, "a"), (" ", "spacing", 4, 4, "a"), ("Five", "word", 4, 5, "b"), ("-six.", "word", 5, 6, "b"),
            (" ", "spacing", 6, 6, "b"),
        ]).conversation.text
        try expect(transcript == "Speaker 1: One two, three four.\nSpeaker 2: Five-six.", transcript)
    }

    private static func languagesWithoutSpacesGainNone() throws {
        let words: [Item] = [
            ("今日", "word", 0, 1, "a"), ("は", "word", 1, 2, "a"), ("元気", "word", 2, 3, "a"), ("です。", "word", 3, 4, nil),
            ("はい", "word", 4, 5, "b"), ("。", "word", 5, 5, "b"), ("よかった。", "word", 5, 6, "a"),
        ]
        let transcript = try parse("今日は元気です。はい。よかった。", words).conversation.text
        try expect(transcript == "Speaker 1: 今日は元気です。\nSpeaker 2: はい。\nSpeaker 1: よかった。", transcript)
        let alone = try parse("今日は元気です。", Array(words.prefix(4))).conversation.text
        try expect(alone == "今日は元気です。", "one speaker: \(alone)")
    }

    private static func soundsAreNotWords() throws {
        let transcript = try parse("", [
            ("Well.", "word", 0, 1, "a"), (" ", "spacing", 1, 1, "a"), ("(laughter)", "audio_event", 1, 2, "c"),
            (" ", "spacing", 2, 2, "a"), ("Yes.", "word", 2, 3, "b"),
        ]).conversation.text
        try expect(transcript == "Speaker 1: Well.\nSpeaker 2: Yes.", "a laugh is nobody's turn: \(transcript)")
    }

    private static func anOddAnswerStillGivesTheText() throws {
        for body in [
            #"{"text":"All of it."}"#,
            #"{"text":"All of it.","words":null}"#,
            #"{"text":"All of it.","words":[]}"#,
            #"{"text":"All of it.","words":"none"}"#,
            #"{"text":"All of it.","words":[{"type":"word"}]}"#,
            #"{"text":"All of it.","words":[{"text":"All"},{"text":" "},{"text":"of"},{"text":" "},{"text":"it."}]}"#,
        ] {
            let transcript = try ScribeTranscript.parse(Data(body.utf8))
            try expect(transcript.text == "All of it." && transcript.conversation.text == "All of it.", body)
            try expect(transcript.conversation.pauses == nil, "and no made-up pauses: \(body)")
        }
        for body in ["", "<html>", "{}", #"{"text":null}"#, #"{"detail":"Not Found"}"#] {
            do {
                _ = try ScribeTranscript.parse(Data(body.utf8))
                throw ScribeRequestHarnessFailure(description: "not a transcript: \(body)")
            } catch let error as TranscriptionEngineError {
                try expect(error.localizedDescription == "Transcription failed: Could not parse ElevenLabs response", error.localizedDescription)
            }
        }
        let silent = try ScribeTranscript.parse(Data(#"{"text":"","words":[]}"#.utf8))
        try expect(silent.text == "" && silent.conversation.text == "", "silence is an empty transcript")
    }

    private static func pausesLineUpWithTheWords() throws {
        let words: [Item] = [
            ("One", "word", 0, 1, "a"), (" ", "spacing", 1, 1.5, "a"), ("two.", "word", 1.5, 2, "a"),
            (" ", "spacing", 2, 4, "a"), ("Three", "word", 4, 5, "a"),
        ]
        let pauses = try parse("One two. Three", words).conversation.pauses
        try expect(pauses == [0.5, 2], "the silence after each word but the last: \(pauses ?? [])")
        try expect(try parse("One two. Three four", words).conversation.pauses == nil, "a text with other words has none")
        var untimed = words
        untimed[2].start = nil
        try expect(try parse("One two. Three", untimed).conversation.pauses == nil, "nor one with a word that isn't timed")
        var untimedSpace = words
        untimedSpace[1].start = nil
        try expect(try parse("One two. Three", untimedSpace).conversation.pauses == [0.5, 2], "a space needs no time")
    }

    /// One person talking: `sentences` a word at a time, with a second and a
    /// half of silence after each. `spaced` ones are English.
    private static func talk(_ sentences: [(text: String, spaced: Bool)]) -> (text: String, items: [Item]) {
        var text = ""
        var items: [Item] = []
        var time = 0.0
        for (sentence, spaced) in sentences {
            if spaced, !text.isEmpty { text += " " }
            text += sentence
            for word in spaced ? sentence.split(separator: " ").map(String.init) : sentence.map(String.init) {
                if spaced, !items.isEmpty { items.append((" ", "spacing", time, time, "a")) }
                items.append((word, "word", time, time + 0.2, "a"))
                time += 0.25
            }
            time += 1.5
        }
        return (text, items)
    }

    private static func sentencesWithoutSpacesAreLaidOutUntimed() throws {
        func laidOut(_ transcript: TimedTranscript) -> [String] {
            var corrections = TermCorrections.Prepared([])
            return TranscriptParagraphs.process(transcript, corrections: &corrections)
                .components(separatedBy: TranscriptParagraphs.separator)
        }
        let japanese = [
            "今日は新しいプロジェクトの進め方について話します。", "まず、先週の会議で決まったことを確認しましょう。",
            "デザインチームは来週の金曜日までに最初の案を出す予定です。", "次に、予算の話をします。",
            "今年は去年より二割ほど少ないので、外注の費用を見直す必要があります。", "この点については後で山田さんから説明があります。",
            "エンジニアを二人募集していますが、まだ決まっていません。", "面接は来週の月曜日と火曜日に行います。",
            "一番多かったのは、検索が遅いという声です。", "質問があれば、今のうちに聞いてください。",
        ]
        let chinese = [
            "今天我们来讨论一下新项目的安排。", "首先回顾一下上周会议的决定。", "设计团队会在下周五之前交出第一版方案。",
            "接下来说一下预算。", "今年的预算比去年少了两成，所以外包费用需要重新考虑。", "这一点稍后由王经理来说明。",
            "我们正在招两名工程师，但是还没有定下来。", "面试安排在下周一和周二。", "提得最多的是搜索太慢！", "有问题的话请现在提出来。",
        ]
        let english = [
            "We start with the new project.", "First let us look at what we decided last week.",
            "The design team shows a first draft on Friday.", "Next is the budget.",
            "It is smaller than last year so we have to look at outside costs.", "Maria will explain that later.",
            "We are looking for two engineers but have not decided.", "Interviews are on Monday and Tuesday.",
            "Most customers say search is slow.", "Please ask now if you have questions.",
        ]
        let mixed = chinese.prefix(5).map { ($0, false) } + english.prefix(3).map { ($0, true) } + chinese.dropFirst(5).map { ($0, false) }
        for (name, sentences) in [
            ("Japanese", japanese.map { ($0, false) }), ("Chinese", chinese.map { ($0, false) }), ("Chinese and English", mixed),
        ] {
            let (text, items) = talk(sentences)
            let transcript = try parse(text, items).conversation
            try expect(transcript.pauses == nil, "\(name) has no pauses to go by: \(transcript.pauses ?? [])")
            let paragraphs = laidOut(transcript)
            try expect(paragraphs.count > 1 && paragraphs == laidOut(TimedTranscript(text: text)),
                       "\(name) is laid out as it is from any other model: \(paragraphs)")
        }
        let (text, items) = talk(english.map { ($0, true) })
        let timed = try parse(text, items).conversation
        try expect(timed.pauses?.count == text.split(separator: " ").count - 1, "English keeps its pauses")
        try expect(laidOut(timed).count > 1, "and goes by them: \(laidOut(timed))")
        let last = talk([("Tokyo is large.", true), ("It is", true), ("東京。", true), ("Yes.", true)])
        try expect(try parse(last.text, last.items).conversation.pauses?.count == 6, "a full stop with a space after it has a pause")
    }
}
