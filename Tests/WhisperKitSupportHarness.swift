import Foundation

struct WhisperKitSupportHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw WhisperKitSupportHarnessFailure(description: message)
    }
}

@main
struct WhisperKitSupportHarness {
    static func main() throws {
        try installedFolderNeedsAllThreeModels()
        try optionalBundleIsWholeOrAbsent()
        try packagesCountLikeCompiledBundles()
        try missingFolderIsNotInstalled()
        try chunkCheckRetriesEmptyPromptedSpeechWithoutPrompt()
        try chunkCheckAcceptsHonestSilence()
        try silentChunkIsNotDecoded()
        try remainderUnderASecondIsKept()
        try remainderThatOverflowsSplitsEvenly()
        try coveredChunksAreUntouched()
        try languageProbeStartsAtFirstSpeech()
        try partThatRanOutIsNoticed()
        try promptKeepsToItsTokens()
        try promptSharesItsTokens()
        try cutFallsInAQuietPlaceNearTheMiddle()
        try confidentTextIsNotARepetition()
        try loopsAreRepetitions()
        try skippedSpeechIsHeardAgain()
        print("WhisperKit support harness passed")
    }

    /// `VADAudioChunker.chunkAll`'s loop (WhisperKit 0.17, AudioChunker.swift
    /// 66-107) with the split point supplied by the caller: it stops once less
    /// than `windowPadding` is left after a cut.
    private static func chunkAll(count: Int, maxChunk: Int = 480_000, split: (Int, Int) -> Int) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var start = 0
        while start < count - 16_000 {
            var end = count
            if start + maxChunk < end { end = split(start, min(count, start + maxChunk)) }
            guard end > start else { break }
            out.append(start..<end)
            start = end
        }
        return out
    }

    private static func remainderUnderASecondIsKept() throws {
        let rate = 16_000
        let count = Int(30.8 * Double(rate))
        // Longest pause at 29.8 s: the chunker stops with 1.0 s left over.
        let cuts = chunkAll(count: count) { _, _ in Int(29.8 * Double(rate)) }
        try expect(cuts.last?.upperBound == Int(29.8 * Double(rate)), "the replica drops the last second, as WhisperKit does")
        let covered = WhisperChunkCheck.coveringRemainder(cuts, sampleCount: count, maxLength: 480_000)
        try expect(covered.last?.upperBound == count, "the remainder is decoded")
        try expect(covered.count == 2 && covered.allSatisfy { $0.count <= 480_000 }, "split in two, each within a window: \(covered)")
        try expect(covered.first?.lowerBound == 0 && zip(covered, covered.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound },
                   "contiguous from the start")
    }

    private static func remainderThatOverflowsSplitsEvenly() throws {
        let rate = 16_000
        let count = Int(75.6 * Double(rate))
        let cuts = [0..<(25 * rate), (25 * rate)..<(50 * rate), (50 * rate)..<Int(74.9 * Double(rate))]
        let covered = WhisperChunkCheck.coveringRemainder(cuts, sampleCount: count, maxLength: 480_000)
        try expect(covered.count == 3, "a remainder that fits joins the last chunk: \(covered)")
        try expect(covered.last == (50 * rate)..<count, "the last chunk now runs to the end")

        let full = [0..<(30 * rate - 100)]
        let overflow = WhisperChunkCheck.coveringRemainder(full, sampleCount: 30 * rate + 8_000, maxLength: 30 * rate)
        try expect(overflow.count == 2 && overflow.allSatisfy { $0.count <= 30 * rate && $0.count > 16_000 },
                   "a merge past one window splits evenly, no piece under a second: \(overflow)")
        try expect(overflow.last?.upperBound == 30 * rate + 8_000, "still to the end")
    }

    private static func coveredChunksAreUntouched() throws {
        let cuts = [0..<100, 100..<200]
        try expect(WhisperChunkCheck.coveringRemainder(cuts, sampleCount: 200, maxLength: 150) == cuts,
                   "chunks that reach the end are left alone")
        try expect(WhisperChunkCheck.coveringRemainder([], sampleCount: 250, maxLength: 100) == [0..<83, 83..<166, 166..<250],
                   "no chunks at all: even pieces within the window")
    }

    private static func languageProbeStartsAtFirstSpeech() throws {
        typealias P = WhisperLanguageProbe
        try expect(P.window(firstSpeechSample: 32_000, sampleCount: 1_000_000, windowSamples: 480_000) == 32_000..<512_000,
                   "one window from the first speech")
        try expect(P.window(firstSpeechSample: 900_000, sampleCount: 1_000_000, windowSamples: 480_000) == 520_000..<1_000_000,
                   "speech late in the take: a full window ending at the end")
        try expect(P.window(firstSpeechSample: nil, sampleCount: 80_000, windowSamples: 480_000) == 0..<80_000,
                   "no speech found, short take: the whole take")
        try expect(P.window(firstSpeechSample: 5, sampleCount: 0, windowSamples: 480_000).isEmpty, "no audio, no window")
    }

    private static func partThatRanOutIsNoticed() throws {
        typealias B = WhisperPartBudget
        // Both measured: 29 s of Hindi with no prompt, and 29 s of English
        // that filled what a 110-token prompt left.
        try expect(B.ranOut(promptTokens: 0, returnedTokens: 224), "all 224 tokens used, no prompt")
        try expect(B.ranOut(promptTokens: 110, returnedTokens: 113), "the prompt and its marker count too")
        try expect(!B.ranOut(promptTokens: 0, returnedTokens: 223), "a part that ended by itself")
        try expect(!B.ranOut(promptTokens: 60, returnedTokens: 135), "the whole of the English part, under a short prompt")
    }

    /// A stand-in tokenizer: one token for every three letters of a word.
    private static func count(_ text: String) -> Int {
        text.split(separator: " ").reduce(0) { $0 + ($1.count + 2) / 3 }
    }

    private static func promptKeepsToItsTokens() throws {
        let names = (1...60).map { "Vocabulary\($0)" }
        let context = String(repeating: "and then they said ", count: 20)
        for (initial, vocabulary, context) in [
            (nil, names, nil), (nil, names, context), (nil, [], context),
            (context, names, context), ("Hello there.", names, context),
        ] as [(String?, [String], String?)] {
            let prompt = WhisperPartBudget.prompt(initial: initial, vocabulary: vocabulary, context: context, count: count)
            try expect(prompt.map(count) ?? 0 > 32, "a full prompt is used: \(prompt ?? "nil")")
            try expect(prompt.map(count) ?? 0 <= WhisperPartBudget.promptTokens, "and never over the limit: \(prompt ?? "nil")")
        }
        try expect(WhisperPartBudget.prompt(initial: nil, vocabulary: [], context: nil, count: count) == nil, "nothing to say, no prompt")
        try expect(WhisperPartBudget.prompt(initial: " ", vocabulary: [" "], context: "\n", count: count) == nil, "blanks are nothing")
    }

    private static func promptSharesItsTokens() throws {
        func prompt(_ initial: String?, _ vocabulary: [String], _ context: String?, _ limit: Int) -> String? {
            WhisperPartBudget.prompt(initial: initial, vocabulary: vocabulary, context: context, limit: limit) {
                $0.split(separator: " ").count
            }
        }
        try expect(prompt("Mine.", ["One", "Two"], "so far", 10) == "Mine. One, Two. so far", "in order, when all of it fits")
        try expect(prompt(nil, ["A", "B", "C", "D", "E", "F"], "u v w x y z", 8) == "A, B, C, D. w x y z",
                   "half each when both are long: the first names, the end of the context")
        try expect(prompt(nil, ["A", "B", "C", "D", "E", "F"], "z", 6) == "A, B, C, D, E. z", "a short context leaves its half to the list")
        try expect(prompt(nil, ["A"], "u v w x y z", 6) == "A. v w x y z", "and a short list leaves its half to the context")
        try expect(prompt(nil, ["A", "Bee Cee Dee", "E"], nil, 3) == "A.", "a name goes in whole or not at all")
        try expect(prompt("a b c d e", ["One"], nil, 3) == "c d e", "a user's prompt over the limit keeps its end, as WhisperKit did")
    }

    private static func cutFallsInAQuietPlaceNearTheMiddle() throws {
        let rate = 16_000
        var speech = (0..<(28 * rate)).map { Float($0 % 2 == 0 ? 0.3 : -0.3) }
        func silence(_ from: Double, _ to: Double) {
            for index in Int(from * Double(rate))..<Int(to * Double(rate)) { speech[index] = 0 }
        }
        silence(5, 8)
        try expect(WhisperPartBudget.cut(in: speech, sampleRate: rate) == 14 * rate, "no quiet near the middle: the middle, not a far pause")
        silence(15, 15.3)
        let cut = Double(WhisperPartBudget.cut(in: speech, sampleRate: rate)) / Double(rate)
        try expect(cut >= 15.04 && cut <= 15.26, "inside the pause near the middle: \(cut)")
        try expect(WhisperPartBudget.cut(in: [0, 0, 0, 0], sampleRate: rate) == 2, "too short to look around")
        try expect(WhisperPartBudget.cut(in: [], sampleRate: rate) == 0, "no audio")
    }

    private static func confidentTextIsNotARepetition() throws {
        func suspect(_ ratio: Float, _ logProb: Float, threshold: Float? = 2.4, tokens: [Int] = Array(0..<200)) -> Bool {
            WhisperRepetition.isSuspect(tokens: tokens, compressionRatio: ratio, threshold: threshold, avgLogProb: logProb)
        }
        // Measured: Large v3 right about Hindi, Tiny muddling the same audio.
        try expect(!suspect(2.75, -0.03), "good Hindi compresses this well and is kept")
        try expect(suspect(3.14, -0.66), "as well compressed and unsure: heard again")
        try expect(!suspect(1.6, -0.66), "under the threshold there is nothing to check")
        try expect(!suspect(9, -2, threshold: nil), "nor with the check turned off")
        try expect(suspect(8.4, -0.07, tokens: (0..<120).map { $0 % 15 }), "sure of a loop is still a loop")
    }

    private static func loopsAreRepetitions() throws {
        try expect(WhisperRepetition.loops([1, 2, 3, 7, 7, 7, 7, 9]), "one token four times")
        try expect(!WhisperRepetition.loops([1, 2, 3, 7, 7, 7, 9]), "said three times is only said three times")
        try expect(WhisperRepetition.loops([50, 1, 2, 3, 1, 2, 3, 1, 2, 3, 1, 2, 3, 60]), "a phrase four times")
        try expect(!WhisperRepetition.loops([1, 2, 3, 4, 1, 2, 3, 5, 1, 2, 3, 6, 1, 2, 3, 7]), "a list with the same start is not a loop")
        try expect(!WhisperRepetition.loops([]), "no tokens")
    }

    private static func scratchFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("whisperkit-support-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func makeCompiled(_ name: String, in folder: URL, weights: Bool = true) throws {
        let bundle = folder.appendingPathComponent("\(name).mlmodelc", isDirectory: true)
        try FileManager.default.createDirectory(
            at: bundle.appendingPathComponent("weights", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Data("x".utf8).write(to: bundle.appendingPathComponent("coremldata.bin"))
        if weights { try Data("x".utf8).write(to: bundle.appendingPathComponent("weights/weight.bin")) }
    }

    private static func installedFolderNeedsAllThreeModels() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder), "an empty folder isn't loadable")
        // Exactly what a real download leaves beside the bundles; none of it
        // stands in for a model.
        try Data("{}".utf8).write(to: folder.appendingPathComponent("config.json"))
        try Data("{}".utf8).write(to: folder.appendingPathComponent("generation_config.json"))
        try makeCompiled("MelSpectrogram", in: folder)
        try makeCompiled("AudioEncoder", in: folder)
        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder),
                   "a folder without TextDecoder goes to the download path")
        try makeCompiled("TextDecoder", in: folder, weights: false)
        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder),
                   "nor is one whose download stopped in TextDecoder's weights, the last file it needs")
        try makeCompiled("TextDecoder", in: folder)
        try expect(WhisperKitModelFiles.hasRequiredModels(in: folder),
                   "MelSpectrogram + AudioEncoder + TextDecoder load from disk")
        try expect(WhisperKitModelFiles.requiredModelNames == ["MelSpectrogram", "AudioEncoder", "TextDecoder"],
                   "the list matches WhisperKit.loadModels; TextDecoderContextPrefill stays optional")
    }

    /// Review: Turbo's download stopped in its fourth bundle, which counted as
    /// whole, and the older copy that did load was removed for it.
    private static func optionalBundleIsWholeOrAbsent() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in WhisperKitModelFiles.requiredModelNames { try makeCompiled(name, in: folder) }
        let prefill = folder.appendingPathComponent("TextDecoderContextPrefill.mlmodelc", isDirectory: true)

        try expect(WhisperKitModelFiles.hasRequiredModels(in: folder), "without it the model loads")
        try FileManager.default.createDirectory(at: prefill, withIntermediateDirectories: true)
        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder), "WhisperKit loads it once its folder is there, empty or not")
        try makeCompiled("TextDecoderContextPrefill", in: folder, weights: false)
        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder), "so a download that stopped before its weights isn't whole")
        try makeCompiled("TextDecoderContextPrefill", in: folder)
        try expect(WhisperKitModelFiles.hasRequiredModels(in: folder), "and is once they are there")
    }

    private static func packagesCountLikeCompiledBundles() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        try makeCompiled("MelSpectrogram", in: folder)
        try makeCompiled("AudioEncoder", in: folder)
        let packageModel = folder.appendingPathComponent("TextDecoder.mlpackage/Data/com.apple.CoreML", isDirectory: true)
        try FileManager.default.createDirectory(at: packageModel, withIntermediateDirectories: true)
        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder),
                   "an .mlpackage without its model.mlmodel doesn't count")
        try Data("x".utf8).write(to: packageModel.appendingPathComponent("model.mlmodel"))
        try expect(WhisperKitModelFiles.hasRequiredModels(in: folder),
                   "an .mlpackage counts, as ModelUtilities.detectModelURL resolves it")
        try makeCompiled("TextDecoder", in: folder, weights: false)
        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder),
                   "but not beside a compiled bundle, which it prefers, whole or not")
    }

    private static func missingFolderIsNotInstalled() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("whisperkit-support-missing-\(UUID().uuidString)", isDirectory: true)
        try expect(!WhisperKitModelFiles.hasRequiredModels(in: folder), "a folder that doesn't exist isn't loadable")
    }

    private static func chunkCheckRetriesEmptyPromptedSpeechWithoutPrompt() throws {
        let action = WhisperChunkCheck.action(for: "  ", prompted: true) { true }
        try expect(action == .retryWithoutPrompt,
                   "empty under a prompt over speech: the prefill end-of-text bug, so decode again unprompted")
    }

    /// Counts from Whisper Large on half-minute clips.
    private static func skippedSpeechIsHeardAgain() throws {
        typealias C = WhisperChunkCheck
        try expect(C.isThin(tokens: 82, voicedSeconds: 30), "a window that began at its last sentence")
        for (tokens, seconds) in [(106, 28.0), (110, 25.0), (145, 30.0), (178, 28.0)] {
            try expect(!C.isThin(tokens: tokens, voicedSeconds: seconds), "ordinary speech: \(tokens) in \(seconds) s")
        }
        try expect(!C.isThin(tokens: 9, voicedSeconds: 5), "a short remark says nothing about a rate")
        try expect(!C.isThin(tokens: 20, voicedSeconds: 0), "nor does a quiet window")
        let part = String(repeating: "a", count: 51), whole = String(repeating: "b", count: 292)
        try expect(C.fuller(prompted: part, unprompted: whole) == whole, "the text that has all of it")
        try expect(C.fuller(prompted: "Ask Claude Code.", unprompted: "Ask cloud code now.") == "Ask Claude Code.",
                   "a few more letters aren't worth the names")
        try expect(C.fuller(prompted: part, unprompted: "") == part, "nothing without the prompt")
    }

    private static func chunkCheckAcceptsHonestSilence() throws {
        var asked = false
        let unprompted = WhisperChunkCheck.action(for: "", prompted: false) {
            asked = true
            return true
        }
        try expect(unprompted == .accept(""), "an unprompted empty result is the model's answer")
        try expect(!asked, "speech energy isn't measured when it can't change the outcome")

        let silent = WhisperChunkCheck.action(for: "", prompted: true) { false }
        try expect(silent == .accept(""),
                   "empty under a prompt over silence stays empty — an unprompted pass would invite a hallucination")

        let text = WhisperChunkCheck.action(for: " Hello there. ", prompted: true) {
            asked = true
            return true
        }
        try expect(text == .accept("Hello there."), "text is accepted, trimmed")
        try expect(!asked, "and never pays for the energy check")
    }

    private static func silentChunkIsNotDecoded() throws {
        // Silero's scores for a real take's 2.9 s tail before Stop, which
        // Whisper turned into "Продолжение следует...".
        let tail: [Float] = [0.22, 0.17, 0.20, 0.11, 0.19, 0.34, 0.15, 0.06, 0.02, 0.03, 0.02, 0.03]
        try expect(!WhisperChunkCheck.shouldDecode(speechProbabilities: tail, threshold: 0.5),
                   "a chunk Silero never scored as speech is skipped")

        var word = tail
        word[6] = 0.5
        try expect(WhisperChunkCheck.shouldDecode(speechProbabilities: word, threshold: 0.5),
                   "one 256 ms unit at the threshold, a lone short word, keeps the chunk")
        try expect(WhisperChunkCheck.shouldDecode(speechProbabilities: nil, threshold: 0.5),
                   "without Silero every chunk is decoded, as before")
        try expect(!WhisperChunkCheck.shouldDecode(speechProbabilities: [], threshold: 0.5),
                   "no scores at all is no speech")
    }
}
