import Foundation

/// The files a local Whisper model folder must hold for `WhisperKitEngine` to
/// load it straight from disk, without asking Hugging Face first.
///
/// Taken from the vendored WhisperKit (0.17.0-3-gc71c5ed), not guessed:
/// `WhisperKit.loadModels` throws unless `MelSpectrogram`, `AudioEncoder` and
/// `TextDecoder` exist, each resolved by `ModelUtilities.detectModelURL` as a
/// compiled `.mlmodelc` bundle or, failing that, an `.mlpackage`'s
/// `Data/com.apple.CoreML/model.mlmodel`. `TextDecoderContextPrefill`, which
/// only Turbo has, is loaded if it is there at all, so a part of it is worse
/// than none. The folder's `config.json` and `generation_config.json` are never
/// read (a TODO in `Models.swift`).
///
/// A compiled bundle has to hold its weights, as `ParakeetModelFiles` asks of
/// Parakeet's. The Hub fetches one file after another and moves each into
/// place once it is complete, a bundle's weights last, so a download that
/// stopped in `TextDecoder`'s, or in the optional bundle after it, leaves all
/// three bundles there and no model.
///
/// The tokenizer isn't in this folder. `ModelUtilities.loadTokenizer` looks for
/// `tokenizer.json` (plus `tokenizer_config.json`) under the download base's
/// `models/openai/whisper-<size>` first and fetches it from the Hub only when
/// that's missing — which happens once, on the load right after the download —
/// so it can't be checked here without the model's size, which WhisperKit
/// only learns by loading it. A missing tokenizer offline makes that load
/// throw, and the engine falls back to the download path as before.
nonisolated enum WhisperKitModelFiles {
    static let requiredModelNames = ["MelSpectrogram", "AudioEncoder", "TextDecoder"]
    static let optionalModelNames = ["TextDecoderContextPrefill"]
    static let requiredBundleFiles = ["coremldata.bin", "weights/weight.bin"]

    private enum Presence { case missing, partial, whole }

    static func hasRequiredModels(in folder: URL, fileManager: FileManager = .default) -> Bool {
        /// How much there is of what WhisperKit would load for `name`, which is
        /// the compiled bundle whenever its folder is there, empty or not.
        func presence(of name: String) -> Presence {
            let compiled = folder.appendingPathComponent("\(name).mlmodelc", isDirectory: true)
            if fileManager.fileExists(atPath: compiled.path) {
                let isWhole = requiredBundleFiles.allSatisfy { file in
                    fileManager.fileExists(atPath: compiled.appendingPathComponent(file, isDirectory: false).path)
                }
                return isWhole ? .whole : .partial
            }
            let package = folder.appendingPathComponent(
                "\(name).mlpackage/Data/com.apple.CoreML/model.mlmodel",
                isDirectory: false
            )
            return fileManager.fileExists(atPath: package.path) ? .whole : .missing
        }
        return requiredModelNames.allSatisfy { presence(of: $0) == .whole }
            && optionalModelNames.allSatisfy { presence(of: $0) != .partial }
    }
}

/// What `WhisperKitEngine` does with each decoded window of audio — each
/// ≤30 s chunk of a long buffer, or a short buffer whole.
///
/// WhisperKit's own `chunkingStrategy: .vad` path logs a chunk that threw at
/// debug level and drops it, so the transcript just comes back shorter. And at
/// this revision a decode with prompt tokens can end the moment the model
/// samples end-of-text during the prompt prefill (fixed upstream in
/// argmax-oss-swift 1.1.0), returning nothing for audio that has speech in it.
/// Neither may pass silently: a failed chunk gets one more pass on its own, and
/// an empty one that carried a prompt gets one more pass without it — but only
/// over speech energy, since an unprompted Whisper decode of silence is where
/// "Thank you." hallucinations come from. `PromptEndFilter` stops the decode
/// from ending there in the first place; this is for a prompt that still comes
/// back with nothing, and for transcribe.cpp on Intel.
nonisolated enum WhisperChunkCheck {
    enum Action: Equatable, Sendable {
        case accept(String)
        case retryWithoutPrompt
    }

    /// `hasSpeech` is asked only for an empty prompted result.
    static func action(
        for text: String,
        prompted: Bool,
        hasSpeech: () -> Bool
    ) -> Action {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty, prompted, hasSpeech() { return .retryWithoutPrompt }
        return .accept(trimmed)
    }

    /// Fewer tokens than this for a second of speech, and Whisper may have
    /// skipped some of it. Rarely, and only under a prompt, it starts at the
    /// last sentence of a window and is sure of it: 17 words, 2.7 tokens a
    /// second, for half a minute of Hindi. Eight languages read at an ordinary
    /// pace took 3.8 to 6.4 and more.
    static let thinTokensPerSecond = 3.5

    /// Whether a prompted decode wrote too little for the speech it was given.
    /// Slow speech looks the same, so the answer is to hear it once more
    /// without the prompt and compare (`fuller`). A few seconds say too little
    /// about a rate.
    static func isThin(tokens: Int, voicedSeconds: Double) -> Bool {
        voicedSeconds >= 10 && Double(tokens) < thinTokensPerSecond * voicedSeconds
    }

    /// The text under the prompt, unless the one without it has a good deal
    /// more: the prompt is there for the spelling of names, which a few more
    /// letters aren't worth.
    static func fuller(prompted: String, unprompted: String) -> String {
        unprompted.count * 3 > prompted.count * 4 ? unprompted : prompted
    }

    /// Whether a chunk of a long buffer is worth decoding. Whisper writes
    /// something for any audio it is handed, and a chunk that is only the
    /// pause before Stop came back as "Продолжение следует..." So a chunk is
    /// skipped only when Silero gave none of it even `threshold` — one 256 ms
    /// hit keeps it, so a lone short word still gets decoded. Energy can't
    /// judge this: the AGC lifts a pause's room noise to about -30 dBFS, well
    /// above `EnergyVAD`'s -45. Without Silero, every chunk is decoded.
    static func shouldDecode(speechProbabilities: [Float]?, threshold: Float) -> Bool {
        guard let speechProbabilities else { return true }
        return speechProbabilities.contains { $0 >= threshold }
    }

    /// Chunk ranges that cover all `sampleCount` samples. `VADAudioChunker`
    /// stops once less than a second is left after its last cut (padding it
    /// keeps against end-of-clip hallucinations), so a word said in that last
    /// second never reached the decoder. The remainder joins the last chunk
    /// when that still fits one window; otherwise the two are split in half,
    /// since a chunk under a second would never be decoded at all.
    static func coveringRemainder(_ ranges: [Range<Int>], sampleCount: Int, maxLength: Int) -> [Range<Int>] {
        guard sampleCount > 0, maxLength > 0 else { return ranges }
        guard let last = ranges.last else { return evenSplit(0..<sampleCount, maxLength: maxLength) }
        guard last.upperBound < sampleCount else { return ranges }
        return ranges.dropLast() + evenSplit(last.lowerBound..<sampleCount, maxLength: maxLength)
    }

    private static func evenSplit(_ range: Range<Int>, maxLength: Int) -> [Range<Int>] {
        let parts = max(1, (range.count + maxLength - 1) / maxLength)
        return (0..<parts).map { part in
            let start = range.lowerBound + range.count * part / parts
            let end = range.lowerBound + range.count * (part + 1) / parts
            return start..<end
        }
    }
}

/// Whisper's room for one part, and what to do about a part that ran out of it.
///
/// WhisperKit gives each decode 224 tokens in all: the prompt, the four
/// control tokens and the words. When they run out it stops as if the speech
/// had ended, and without timestamps it then skips to the next part, so the
/// rest of the words are gone and nothing says so. Languages Whisper spells
/// with many tokens (Hindi, Tamil) get there with no prompt at all.
nonisolated enum WhisperPartBudget {
    /// `Constants.maxTokenContext` in WhisperKit.
    static let tokens = 224

    /// The most of `tokens` a prompt may take: enough for a dozen or two
    /// names, and leaves about 155 for the words, where fast English speech
    /// uses about 130 in 30 s.
    static let promptTokens = 64

    /// Whether a decode stopped because its tokens ran out. `returnedTokens`
    /// is the part's tokens as WhisperKit returns them: the control tokens,
    /// the words and an end marker it adds even when the model wrote none.
    /// The prompt, and the marker in front of it, are left out of those.
    static func ranOut(promptTokens: Int, returnedTokens: Int) -> Bool {
        (promptTokens > 0 ? promptTokens + 1 : 0) + returnedTokens >= tokens
    }

    /// The prompt for one part, within `limit` tokens by the model's own
    /// `count`: the user's prompt, then as much of the vocabulary as fits
    /// (`VocabularyHint.list`), then the end of the text so far. The context
    /// is sure of half the limit, so a long list can't push it out nor it the
    /// list, and gets whatever the first two leave.
    static func prompt(
        initial: String?,
        vocabulary: [String],
        context: String?,
        limit: Int = promptTokens,
        count: (String) -> Int
    ) -> String? {
        func joined(_ parts: String...) -> String {
            parts.filter { !$0.isEmpty }.joined(separator: " ")
        }
        let context = context ?? ""
        let standingLimit = limit - (context.isEmpty ? 0 : min(count(context), limit / 2))
        let initial = ending(of: initial ?? "") { count($0) <= standingLimit }
        let list = VocabularyHint.list(of: vocabulary) { count(joined(initial, $0)) <= standingLimit } ?? ""
        let standing = joined(initial, list)
        let tail = ending(of: context) { count(joined(standing, $0)) <= limit }
        let prompt = joined(standing, tail)
        return prompt.isEmpty ? nil : prompt
    }

    /// The longest run of whole words at the end of `text` that `fits`.
    private static func ending(of text: String, fits: (String) -> Bool) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        var kept = ""
        for start in words.indices.reversed() {
            let longer = words[start...].joined(separator: " ")
            guard fits(longer) else { break }
            kept = longer
        }
        return kept
    }

    /// Where to cut a part in two: the middle of the quietest tenth of a
    /// second near its middle. Near, because each half has the same room and
    /// a lopsided cut would leave the longer one short of it again.
    static func cut(in samples: [Float], sampleRate: Int) -> Int {
        let middle = samples.count / 2
        let window = max(1, sampleRate / 10)
        let reach = samples.count / 25
        guard reach > window else { return middle }
        // Outwards from the middle, so the nearest of equals wins.
        var best = (energy: Float.infinity, cut: middle)
        for offset in stride(from: 0, through: reach, by: max(1, window / 4)) {
            for cut in [middle - offset, middle + offset] {
                let start = cut - window / 2
                let energy = samples[start..<(start + window)].reduce(0) { $0 + $1 * $1 }
                if energy < best.energy { best = (energy, cut) }
            }
        }
        return best.cut
    }
}

/// Whether a decode is Whisper repeating itself.
///
/// WhisperKit rejects a decode whose tokens compress too well, and tries again
/// at random temperatures. Hindi and Tamil compress that well when they are
/// right, since a few tokens spell every word, so good text was thrown away
/// for a worse guess. A decode the model was sure of is kept, unless it does
/// say the same thing over and over: Whisper is often sure of its loops too.
nonisolated enum WhisperRepetition {
    /// The average log probability a decode has to reach to be trusted. Right
    /// Hindi from Whisper Large v3 Turbo scores about -0.03, and the muddle
    /// Whisper Tiny makes of the same audio about -0.65.
    static let confidentLogProb: Float = -0.3

    static func isSuspect(tokens: [Int], compressionRatio: Float, threshold: Float?, avgLogProb: Float) -> Bool {
        guard let threshold, compressionRatio > threshold else { return false }
        return avgLogProb < confidentLogProb || loops(tokens)
    }

    /// Whether some run of tokens comes four times in a row.
    static func loops(_ tokens: [Int]) -> Bool {
        let copies = 4
        guard tokens.count >= copies else { return false }
        for period in 1...(tokens.count / copies) {
            var matched = 0
            for index in period..<tokens.count {
                matched = tokens[index] == tokens[index - period] ? matched + 1 : 0
                if matched == period * (copies - 1) { return true }
            }
        }
        return false
    }
}

/// Where `WhisperKitEngine` listens for the take's language.
///
/// Detecting in every window (`detectLanguage` in `DecodingOptions`) let a take
/// switch language between chunks, and inside a window's temperature
/// fallbacks, which re-detect with a random sampler. So a take is detected
/// once, at temperature 0, from one window that starts at its first speech —
/// or ends at the take's end, when speech starts less than a window before it.
nonisolated enum WhisperLanguageProbe {
    static func window(firstSpeechSample: Int?, sampleCount: Int, windowSamples: Int) -> Range<Int> {
        guard sampleCount > 0 else { return 0..<0 }
        let length = min(max(1, windowSamples), sampleCount)
        let start = min(max(0, firstSpeechSample ?? 0), sampleCount - length)
        return start..<(start + length)
    }
}
