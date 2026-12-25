import Foundation
import FluidAudio

actor FluidAudioEngine: TranscriptionEngine {
    let modelId: String
    private var manager: AsrManager?

    init(modelId: String = "parakeet-tdt-v3") {
        self.modelId = modelId
    }

    nonisolated var isReady: Bool {
        get async { await manager != nil }
    }

    func prepare(progress: PrepareProgress?) async throws {
        guard manager == nil else { return }
        do {
            progress?(0.0, "Starting…")

            // FluidAudio's download fills only 0–0.5 of its range; rescaled
            // so the card and History count it to 100% (`ParakeetProgress`).
            // "0/0 files" is FluidAudio finding the model already on disk —
            // the start of a load, not a download.
            let handler: DownloadUtils.ProgressHandler = { snapshot in
                let message: String
                var isLoading = false
                switch snapshot.phase {
                case .listing:
                    message = "Listing files…"
                case .downloading(_, let total) where total == 0:
                    message = "Loading model…"
                    isLoading = true
                case .downloading(let completed, let total):
                    message = "Downloading \(completed)/\(total) files"
                case .compiling(let name):
                    message = "Compiling \(name)…"
                    isLoading = true
                }
                progress?(ParakeetProgress.fraction(snapshot.fractionCompleted, isLoading: isLoading), message)
            }

            // FluidAudio's default compute units on every Mac. An Intel Mac has
            // no Neural Engine, so this runs on the CPU there — slow, but
            // `.cpuAndGPU` on real Intel/AMD GPUs hung the CoreML compile and
            // crashed on the first transcription (issue #23).
            // `downloadAndLoad` is these two calls. Apart, a cancel that comes
            // during the download's own compile pass skips the second one.
            let folder = try await AsrModels.download(progressHandler: handler)
            try Task.checkCancellation()
            let models = try await AsrModels.load(from: folder, progressHandler: handler)
            try Task.checkCancellation()
            manager = AsrManager(models: models)

            progress?(1.0, "Ready")
        } catch {
            throw TranscriptionEngineError.modelLoadFailed(error.localizedDescription, underlying: error)
        }
    }

    /// Parakeet has no prompt input; `contextPrompt` is ignored, and the
    /// vocabulary only corrects how its words are spelled afterwards.
    nonisolated var usesContextPrompt: Bool { false }

    // Parakeet streams natively over long audio via its TDT decoder state,
    // so the external chunker — and `progress` — are unused.
    func transcribe(
        samples: [Float],
        contextPrompt: String?,
        progress: TranscribeProgress?
    ) async throws -> String {
        try await transcribeTimed(samples: samples, contextPrompt: contextPrompt, progress: progress).text
    }

    func transcribeTimed(
        samples: [Float],
        contextPrompt _: String?,
        progress _: TranscribeProgress?
    ) async throws -> TimedTranscript {
        guard let manager else {
            throw TranscriptionEngineError.notReady
        }
        do {
            var decoderState = try TdtDecoderState()
            let result = try await manager.transcribe(ParakeetInput.padded(samples), decoderState: &decoderState)
            let pieces = result.tokenTimings?.map {
                TranscriptParagraphs.TimedPiece(text: $0.token, start: $0.startTime, end: $0.endTime)
            }
            let transcript = TimedTranscript(
                text: result.text.trimmingCharacters(in: .whitespacesAndNewlines),
                pauses: pieces.map(TranscriptParagraphs.pauses)
            )
            #if os(macOS)
            return await VocabularySpelling.applied(TranscriptionDecoderOptions.current.vocabulary, to: transcript)
            #else
            // The iPhone app has no vocabulary.
            return transcript
            #endif
        } catch {
            throw TranscriptionEngineError.transcriptionFailed(error.localizedDescription)
        }
    }
}
