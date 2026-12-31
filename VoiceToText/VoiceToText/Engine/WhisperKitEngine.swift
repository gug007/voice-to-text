import CoreML
import Foundation
import OSLog
import WhisperKit

actor WhisperKitEngine: TranscriptionEngine {
    let modelId: String
    private var pipe: WhisperKit?

    init(modelId: String) {
        self.modelId = modelId
    }

    var isReady: Bool {
        get async { pipe != nil }
    }

    func prepare(progress: PrepareProgress?) async throws {
        guard pipe == nil else { return }
        do {
            try FileManager.default.createDirectory(
                at: ModelStorage.whisperKitBaseURL,
                withIntermediateDirectories: true
            )

            // An installed model loads straight from disk. `WhisperKit.download`
            // lists the repo on Hugging Face before it looks at the disk, with no
            // offline fallback, so going through it made every cold load — each
            // launch, each LRU eviction — need the network. Only a folder that
            // is missing a model, or that fails to load, goes back to the
            // download path. That fetches the files that are missing; a file
            // that is on disk with its download record intact is kept as it is,
            // so a damaged one only goes away when the model is deleted and
            // downloaded again.
            // One that is on disk only as an older copy of the same weights loads
            // from there (`WhisperKitCopies`); if that fails, the download is
            // the whole of `modelId`, which never starts without a `progress`
            // to show it by: nobody could cancel it.
            let copies = ModelStorage.whisperKitCopies(variant: modelId)
            if let installed = copies.loadable {
                progress?(0.95, "Loading model into memory…")
                do {
                    pipe = try await load(from: installed.folder)
                    progress?(1.0, "Ready")
                    return
                } catch {
                    if progress == nil, installed != copies.current { throw error }
                    AppLog.engine.warning("Whisper \(installed.folder.lastPathComponent, privacy: .public) failed to load from disk (\(error.localizedDescription, privacy: .public)); downloading \(self.modelId, privacy: .public)")
                }
            }

            progress?(0.0, "Connecting to HuggingFace…")

            let modelFolder = try await WhisperKit.download(
                variant: modelId,
                downloadBase: ModelStorage.whisperKitBaseURL,
                progressCallback: { foundationProgress in
                    let fraction = foundationProgress.fractionCompleted
                    let done = foundationProgress.completedUnitCount
                    let total = max(foundationProgress.totalUnitCount, 1)
                    let message = "Downloading \(done)/\(total) files"
                    progress?(fraction, message)
                }
            )
            // The Hub's snapshot returns normally when its task is cancelled,
            // with the files it had so far.
            try Task.checkCancellation()

            progress?(0.95, "Loading model into memory…")

            let loaded = try await load(from: modelFolder)
            try Task.checkCancellation()
            pipe = loaded

            progress?(1.0, "Ready")
        } catch {
            throw TranscriptionEngineError.modelLoadFailed(error.localizedDescription, underlying: error)
        }
    }

    private func load(from modelFolder: URL) async throws -> WhisperKit {
        let pipe = try await WhisperKit(loadConfig(modelFolder: modelFolder))
        if let tokens = pipe.tokenizer?.specialTokens {
            pipe.textDecoder.logitsFilters = [PromptEndFilter(tokens)]
        }
        return pipe
    }

    /// Loads from `modelFolder` and never downloads. `downloadBase` still
    /// matters: it is where WhisperKit keeps (and first looks for) the
    /// tokenizer.
    private func loadConfig(modelFolder: URL) -> WhisperKitConfig {
        WhisperKitConfig(
            model: modelFolder.lastPathComponent,
            downloadBase: ModelStorage.whisperKitBaseURL,
            modelFolder: modelFolder.path,
            verbose: false,
            prewarm: true,
            download: false,
            useBackgroundDownloadSession: true
        )
    }

    // Long audio is cut into ≤30 s chunks here rather than by the external
    // chunker, so `progress` goes unused.
    func transcribe(
        samples: [Float],
        contextPrompt: String?,
        progress _: TranscribeProgress?
    ) async throws -> String {
        guard let pipe else {
            throw TranscriptionEngineError.notReady
        }
        do {
            let windowSamples = pipe.featureExtractor.windowSamples ?? Constants.defaultWindowSamples
            var options = buildDecodingOptions(pipe: pipe, contextPrompt: contextPrompt)
            if options.language == nil {
                options = await pinningDetectedLanguage(options, pipe: pipe, samples: samples, windowSamples: windowSamples)
            }
            let pieces = samples.count > windowSamples
                ? try await transcribeLongForm(pipe: pipe, samples: samples, options: options, windowSamples: windowSamples)
                : [try await transcribeWindow(pipe: pipe, audio: samples, options: options)]
            return pieces.filter { !$0.isEmpty }.joined(separator: " ")
        } catch let error as TranscriptionEngineError {
            throw error
        } catch {
            throw TranscriptionEngineError.transcriptionFailed(error.localizedDescription)
        }
    }

    /// Audio longer than one window. Left to itself WhisperKit walks it in
    /// back-to-back 30 s windows, so a word spoken across each 30 s mark was
    /// clipped or garbled. Instead cut where `chunkingStrategy: .vad` would —
    /// WhisperKit's own `VADAudioChunker`, at the middle of the longest
    /// silence in each window's second half — and decode the chunks in
    /// parallel, but through `transcribeWithOptions` so each chunk's outcome
    /// can be checked (see `WhisperChunkCheck`) instead of silently dropped.
    /// A chunk with no speech in it is not decoded at all.
    private func transcribeLongForm(
        pipe: WhisperKit,
        samples: [Float],
        options: DecodingOptions,
        windowSamples: Int
    ) async throws -> [String] {
        let chunker = VADAudioChunker(vad: pipe.voiceActivityDetector)
        let cuts = try await chunker.chunkAll(
            audioArray: samples,
            maxChunkLength: windowSamples,
            decodeOptions: options
        ).map { $0.seekOffsetIndex..<($0.seekOffsetIndex + $0.audioSamples.count) }
        let speechThreshold = VadTuning.current.sileroSpeechThreshold
        var chunks: [AudioChunk] = []
        for range in WhisperChunkCheck.coveringRemainder(cuts, sampleCount: samples.count, maxLength: windowSamples) {
            try Task.checkCancellation()
            let audio = Array(samples[range])
            let probabilities = await VoiceActivityGate.shared.speechProbabilities(audio)
            guard WhisperChunkCheck.shouldDecode(speechProbabilities: probabilities, threshold: speechThreshold) else {
                let rate = Double(WhisperKit.sampleRate)
                AppLog.engine.notice("Whisper part \(Double(range.lowerBound) / rate, format: .fixed(precision: 1))-\(Double(range.upperBound) / rate, format: .fixed(precision: 1))s has no speech; not decoding it")
                continue
            }
            chunks.append(AudioChunk(seekOffsetIndex: range.lowerBound, audioSamples: audio))
        }
        guard !chunks.isEmpty else { return [] }
        let outcomes = await pipe.transcribeWithOptions(
            audioArrays: chunks.map(\.audioSamples),
            decodeOptionsArray: Array(repeating: options.withoutRepetitionCheck, count: chunks.count),
            seekOffsets: chunks.map(\.seekOffsetIndex)
        )
        // A cancel comes back as failed parts, which must not be retried.
        try Task.checkCancellation()
        guard outcomes.count == chunks.count else {
            throw TranscriptionEngineError.transcriptionFailed(
                "Whisper returned \(outcomes.count) results for \(chunks.count) parts of the audio."
            )
        }

        var pieces: [String] = []
        for (index, outcome) in outcomes.enumerated() {
            let audio = chunks[index].audioSamples
            switch outcome {
            case .success(let results):
                pieces.append(try await checked(results, pipe: pipe, audio: audio, options: options))
            case .failure(let error):
                AppLog.engine.warning("Whisper part \(index + 1)/\(chunks.count) failed (\(error.localizedDescription, privacy: .public)); retrying it alone")
                pieces.append(try await transcribeWindow(pipe: pipe, audio: audio, options: options))
            }
        }
        return pieces
    }

    /// One window's worth of audio, with the same checks the chunked path
    /// applies. A failure here throws: there is no smaller piece left to retry.
    private func transcribeWindow(pipe: WhisperKit, audio: [Float], options: DecodingOptions) async throws -> String {
        let results = try await pipe.transcribe(audioArray: audio, decodeOptions: options.withoutRepetitionCheck)
        return try await checked(results, pipe: pipe, audio: audio, options: options)
    }

    /// The text of one decoded window, heard again where the first decode
    /// can't be right: it repeats itself (`WhisperRepetition`), it is empty or
    /// thin over speech under a prompt (`WhisperChunkCheck`), or it ran out of
    /// tokens before the audio ended (`WhisperPartBudget`). `results` come
    /// from `options.withoutRepetitionCheck`.
    private func checked(
        _ results: [TranscriptionResult],
        pipe: WhisperKit,
        audio: [Float],
        options: DecodingOptions
    ) async throws -> String {
        let results = try await repetitionChecked(results, pipe: pipe, audio: audio, options: options)
        let hasSpeech = { SpeechEnergy.voicedSpan(in: audio, sampleRate: WhisperKit.sampleRate) != nil }
        switch WhisperChunkCheck.action(for: results.joinedText, prompted: options.promptTokens != nil, hasSpeech: hasSpeech) {
        case .retryWithoutPrompt:
            return try await transcribeWindow(pipe: pipe, audio: audio, options: options.withoutPrompt)
        case .accept(let text):
            guard results.wereCutShort(options: options) else {
                return try await skipChecked(text, tokens: results.tokenCount, pipe: pipe, audio: audio, options: options)
            }
            return try await inHalves(pipe: pipe, audio: audio, options: options.withoutPrompt, cutShort: text)
        }
    }

    /// `text`, or what the same audio gives without the prompt when the prompt
    /// seems to have made Whisper skip part of it (`WhisperChunkCheck.isThin`).
    private func skipChecked(
        _ text: String,
        tokens: Int,
        pipe: WhisperKit,
        audio: [Float],
        options: DecodingOptions
    ) async throws -> String {
        guard options.promptTokens != nil, !text.isEmpty else { return text }
        let speech = SpeechEnergy.voicedSeconds(in: audio, sampleRate: WhisperKit.sampleRate)
        guard WhisperChunkCheck.isThin(tokens: tokens, voicedSeconds: speech) else { return text }
        let unprompted = try await transcribeWindow(pipe: pipe, audio: audio, options: options.withoutPrompt)
        AppLog.engine.notice("Whisper wrote \(tokens) tokens for \(speech, format: .fixed(precision: 0)) s of speech under a prompt; heard it again without: \(text.count) characters before, \(unprompted.count) after")
        return WhisperChunkCheck.fuller(prompted: text, unprompted: unprompted)
    }

    /// WhisperKit's own answer to a decode that repeats itself, asked for only
    /// when it does: the next temperatures up, this time with its check on.
    private func repetitionChecked(
        _ results: [TranscriptionResult],
        pipe: WhisperKit,
        audio: [Float],
        options: DecodingOptions
    ) async throws -> [TranscriptionResult] {
        guard options.temperatureFallbackCount > 0, results.repeatThemselves(options: options) else { return results }
        var warmer = options
        warmer.temperature += options.temperatureIncrementOnFallback
        warmer.temperatureFallbackCount -= 1
        return try await pipe.transcribe(audioArray: audio, decodeOptions: warmer)
    }

    /// A window that ran out of tokens, heard again as two, each with a whole
    /// budget and no prompt taking from it. One level only, so a part Whisper
    /// can't settle on costs two more decodes and no more.
    private func inHalves(
        pipe: WhisperKit,
        audio: [Float],
        options: DecodingOptions,
        cutShort: String
    ) async throws -> String {
        let cut = WhisperPartBudget.cut(in: audio, sampleRate: WhisperKit.sampleRate)
        var pieces: [String] = []
        var stillShort = 0
        for half in [Array(audio[..<cut]), Array(audio[cut...])] {
            let first = try await pipe.transcribe(audioArray: half, decodeOptions: options.withoutRepetitionCheck)
            let results = try await repetitionChecked(first, pipe: pipe, audio: half, options: options)
            if results.wereCutShort(options: options) { stillShort += 1 }
            pieces.append(results.joinedText)
        }
        let text = pieces.filter { !$0.isEmpty }.joined(separator: " ")
        let seconds = Double(audio.count) / Double(WhisperKit.sampleRate)
        AppLog.engine.notice("Whisper ran out of tokens on a \(seconds, format: .fixed(precision: 1)) s part; heard it again in two halves cut at \(Double(cut) / Double(WhisperKit.sampleRate), format: .fixed(precision: 1)) s: \(cutShort.count) characters before, \(text.count) after, \(stillShort) of the halves still cut short")
        return text.count > cutShort.count ? text : cutShort
    }

    /// Detects the take's language once and pins it for every chunk and every
    /// temperature fallback (see `WhisperLanguageProbe`). If detection fails,
    /// the options keep WhisperKit's per-window detection rather than fall
    /// back to forced English.
    private func pinningDetectedLanguage(
        _ options: DecodingOptions,
        pipe: WhisperKit,
        samples: [Float],
        windowSamples: Int
    ) async -> DecodingOptions {
        let firstSpeech = SpeechEnergy.voicedSpan(in: samples, sampleRate: WhisperKit.sampleRate)
            .map { Int($0.lowerBound * Double(WhisperKit.sampleRate)) }
        let window = WhisperLanguageProbe.window(
            firstSpeechSample: firstSpeech,
            sampleCount: samples.count,
            windowSamples: windowSamples
        )
        guard !window.isEmpty else { return options }
        do {
            let language = try await pipe.detectLangauge(audioArray: Array(samples[window])).language
            guard !language.isEmpty else { return options }
            var pinned = options
            pinned.language = language
            pinned.detectLanguage = false
            return pinned
        } catch {
            AppLog.engine.warning("Whisper language detection failed (\(error.localizedDescription, privacy: .public)); detecting per window")
            return options
        }
    }

    private func buildDecodingOptions(pipe: WhisperKit, contextPrompt: String?) -> DecodingOptions {
        let opts = TranscriptionDecoderOptions.current

        // User prompt first so proper-noun spellings stay authoritative, then
        // the vocabulary list, then the committed-tail context so Whisper
        // keeps punctuation / casing. A blank prompt still takes WhisperKit's
        // prompt path (an empty `<|startofprev|>` block, and no prefill
        // cache), so it is passed as none.
        let promptTokens = pipe.tokenizer.flatMap { tokenizer in
            // `encode` wraps the text in special tokens, which WhisperKit
            // drops from a prompt.
            let encode = { (text: String) in
                tokenizer.encode(text: text).filter { $0 < tokenizer.specialTokens.specialTokenBegin }
            }
            return WhisperPartBudget.prompt(
                initial: opts.initialPrompt,
                vocabulary: opts.vocabulary,
                context: contextPrompt,
                count: { encode($0).count }
            ).map(encode)
        }

        return DecodingOptions(
            language: opts.language,
            temperatureFallbackCount: opts.temperatureFallbackCount,
            // With no language set, detect it. WhisperKit's defaults
            // (`usePrefillPrompt` on, `detectLanguage` off) prefill `<|en|>`
            // instead, forcing English on every multilingual model. This
            // per-window detection is only the fallback: `transcribe` pins the
            // language it detects once for the whole take.
            detectLanguage: opts.language == nil,
            withoutTimestamps: opts.withoutTimestamps,
            promptTokens: promptTokens,
            suppressBlank: opts.suppressBlank,
            supressTokens: opts.suppressTokens.isEmpty ? nil : opts.suppressTokens,
            compressionRatioThreshold: opts.compressionRatioThreshold,
            logProbThreshold: opts.logProbThreshold,
            // WhisperKit judges the first token it predicts, which under a
            // prompt is a guess at the prompt's own first word: good decodes
            // were thrown away for it (upstream 1.2.0 has this off).
            firstTokenLogProbThreshold: promptTokens == nil ? DecodingOptions().firstTokenLogProbThreshold : nil,
            noSpeechThreshold: opts.noSpeechThreshold,
            concurrentWorkerCount: Self.parallelChunks
        )
    }

    /// Chunks of a long buffer decoded at once. WhisperKit's macOS default is
    /// 16, which with Turbo means sixteen decoder caches plus encoder
    /// activations in flight on an 8 GB Mac; two keeps peak memory near a
    /// single decode while still overlapping the encoder and decoder work.
    private nonisolated static let parallelChunks = 2
}

private nonisolated extension DecodingOptions {
    var withoutPrompt: DecodingOptions {
        var options = self
        options.promptTokens = nil
        options.firstTokenLogProbThreshold = DecodingOptions().firstTokenLogProbThreshold
        return options
    }

    /// For a first decode, which `WhisperRepetition` judges instead.
    var withoutRepetitionCheck: DecodingOptions {
        var options = self
        options.compressionRatioThreshold = nil
        return options
    }
}

private nonisolated extension [TranscriptionResult] {
    var joinedText: String {
        map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var tokenCount: Int {
        flatMap(\.segments).reduce(0) { $0 + $1.tokens.count }
    }

    func repeatThemselves(options: DecodingOptions) -> Bool {
        flatMap(\.segments).contains {
            WhisperRepetition.isSuspect(
                tokens: $0.tokens,
                compressionRatio: $0.compressionRatio,
                threshold: options.compressionRatioThreshold,
                avgLogProb: $0.avgLogprob
            )
        }
    }

    /// Whether words after the last one were never written down. With
    /// timestamps on, WhisperKit goes on from the last one it wrote, so
    /// nothing is lost; and a loop runs to the limit whatever was said.
    func wereCutShort(options: DecodingOptions) -> Bool {
        options.withoutTimestamps && flatMap(\.segments).contains {
            WhisperPartBudget.ranOut(promptTokens: options.promptTokens?.count ?? 0, returnedTokens: $0.tokens.count)
                && !WhisperRepetition.loops($0.tokens)
        }
    }
}

/// Keeps a prompt from ending the decode it is only the lead-in to.
///
/// WhisperKit feeds the prompt in one token at a time and stops if the model
/// would end the text at any of them (fixed upstream in 1.1.0), which the
/// Large models do nearly every time, so their prompt cost a decode and hinted
/// nothing. While the prompt goes in, `tokens` is all of it, ending on the
/// timestamp token; the first word is chosen on the same `tokens`, so that
/// can't be an end either, as in OpenAI's own decoder.
private nonisolated final class PromptEndFilter: LogitsFiltering {
    private let specialTokens: SpecialTokens

    init(_ specialTokens: SpecialTokens) {
        self.specialTokens = specialTokens
    }

    func filterLogits(_ logits: MLMultiArray, withTokens tokens: [Int]) -> MLMultiArray {
        if tokens.first == specialTokens.startOfPreviousToken,
           tokens.last == specialTokens.noTimestampsToken || tokens.last == specialTokens.timeTokenBegin {
            logits[[0, 0, specialTokens.endToken as NSNumber]] = NSNumber(value: -Float.infinity)
        }
        return logits
    }
}
