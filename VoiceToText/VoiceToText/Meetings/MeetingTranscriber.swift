import AVFoundation
import Foundation
import OSLog

/// Transcribes a finished meeting recording off the main actor: walks it in
/// model-sized chunks, transcribes each on the active engine while carrying a
/// little context across boundaries, and joins the pieces. Reports progress as
/// (completedChunks, totalChunks). `corrections` are the user's own fixes,
/// made in every piece (`TermCorrections`); the iPhone app has none. What
/// they fixed, by correction, goes to `onFixes` once the whole recording is
/// done, for Settings to count.
///
/// Chunks are streamed off disk via `AudioChunkReader` rather than split out of
/// one big in-memory buffer, so peak memory is a chunk's worth regardless of
/// how long the conversation ran — see that type for the arithmetic.
enum MeetingTranscriber {
    static func transcribe(
        url: URL,
        engine: TranscriptionEngine,
        corrections: [TermCorrection],
        onProgress: @escaping @MainActor (Int, Int) -> Void,
        onFixes: @MainActor ([UUID: Int]) -> Void = { _ in }
    ) async throws -> String {
        // Engines that chunk internally (and carry their own cross-request
        // context or speaker numbering) must see the whole buffer — pre-chunking
        // here would reset that state at every cut. Hand them the full samples
        // and bridge their `@Sendable` progress callback to `onProgress`.
        if engine.chunksInternally {
            let samples = try await Task.detached(priority: .userInitiated) {
                try loadSamples(url: url)
            }.value
            onProgress(0, 1)
            let raw = try await engine.transcribe(
                samples: samples,
                contextPrompt: nil,
                progress: { current, total in
                    Task { @MainActor in onProgress(current, total) }
                }
            )
            // The whole conversation in one string: off the main actor, as
            // the reads below are.
            let (text, fixes) = await Task.detached(priority: .userInitiated) {
                var prepared = TermCorrections.Prepared(corrections)
                let text = TranscriptPostProcessor.processPreservingLines(raw, corrections: &prepared)
                return (text, prepared.fixes)
            }.value
            onFixes(fixes)
            return text
        }

        let reader = try await Task.detached(priority: .userInitiated) {
            try AudioChunkReader(url: url)
        }.value
        let estimate = reader.estimatedChunkCount
        guard estimate > 0 else { return "" }
        onProgress(0, estimate)

        var pieces: [String] = []
        // Aligned with `pieces`: for a piece that came back empty over speech,
        // where in the recording that speech was (see `MeetingChunkRecovery`).
        var gaps: [ClosedRange<Double>?] = []
        // One set for every piece: each matcher is built once, and the fixes
        // add up across the recording.
        var prepared = TermCorrections.Prepared(corrections)
        let sampleRate = reader.sampleRate
        var chunkStart = 0.0
        while true {
            // Detached on purpose: reading and scanning a chunk is synchronous
            // work, and under `NonisolatedNonsendingByDefault` an awaited
            // `nonisolated` call would run it on this caller's executor — the
            // main actor — and stall the UI.
            let chunk = try await Task.detached(priority: .userInitiated) {
                try reader.next()
            }.value
            guard let chunk, !chunk.isEmpty else { break }

            // Give Whisper-style engines the tail of the prior chunk so
            // punctuation and proper nouns stay consistent across the cut.
            let context = pieces.last.map { String($0.suffix(200)) }
            var raw = try await engine.transcribe(samples: chunk, contextPrompt: context, progress: nil)
            var gap: ClosedRange<Double>?
            if MeetingChunkRecovery.isBlank(raw) {
                // Measured only for the rare empty chunk; detached for the
                // same reason as the read above.
                let speech = await Task.detached(priority: .userInitiated) {
                    SpeechEnergy.voicedSpan(in: chunk, sampleRate: sampleRate)
                }.value
                // Only for an engine the prompt reaches: on Parakeet the retry
                // would be the identical decode.
                if engine.usesContextPrompt,
                   MeetingChunkRecovery.shouldRetryWithoutContext(text: raw, contextPrompt: context, hasSpeech: speech != nil) {
                    AppLog.engine.notice("Conversation part \(pieces.count + 1) came back empty with a context prompt; retrying without it")
                    raw = try await engine.transcribe(samples: chunk, contextPrompt: nil, progress: nil)
                }
                if MeetingChunkRecovery.isBlank(raw), let speech {
                    gap = (chunkStart + speech.lowerBound)...(chunkStart + speech.upperBound)
                    AppLog.engine.warning("Conversation part \(pieces.count + 1) has speech but no transcript; marking it")
                }
            }
            // Only the recording's opening words are sure to start a sentence;
            // a later cut usually lands mid-sentence, so keep its casing as-is.
            let isOpening = !pieces.contains { !$0.isEmpty }
            pieces.append(TranscriptPostProcessor.processPreservingLines(
                raw,
                capitalizeFirst: isOpening,
                corrections: &prepared
            ))
            gaps.append(gap)
            chunkStart += Double(chunk.count) / Double(sampleRate)
            // The estimate can land one over when a cut drifts early, so keep
            // the denominator honest rather than letting the bar stall short.
            onProgress(pieces.count, max(estimate, pieces.count))
        }
        guard !pieces.isEmpty else { return "" }
        onProgress(pieces.count, pieces.count)
        onFixes(prepared.fixes)
        return MeetingTranscriptJoiner.join(MeetingChunkRecovery.fillingGaps(pieces, gaps: gaps))
    }

    /// Decodes the recorded WAV into 16 kHz mono Float samples. Downmixes
    /// defensively if the file is ever multi-channel (ours is already mono).
    /// Read in blocks into the destination array: decoding the whole file into
    /// one `AVAudioPCMBuffer` and then copying it out held two full copies at
    /// once, doubling the peak for exactly as long as the copy took.
    nonisolated static func loadSamples(url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let total = Int(file.length)
        guard total > 0 else { return [] }

        let blockFrames = min(total, Int(format.sampleRate) * 60)
        guard blockFrames > 0,
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: format,
                  frameCapacity: AVAudioFrameCount(blockFrames)
              ) else { return [] }

        var samples: [Float] = []
        samples.reserveCapacity(total)
        while samples.count < total {
            let remaining = total - samples.count
            try file.read(into: buffer, frameCount: AVAudioFrameCount(min(blockFrames, remaining)))
            // A short read means the file ended early (truncated by a crash, say);
            // keep what decoded rather than spinning on an empty buffer.
            guard buffer.frameLength > 0 else { break }
            samples.append(contentsOf: AudioChunkReader.monoSamples(from: buffer))
        }
        return samples
    }
}
