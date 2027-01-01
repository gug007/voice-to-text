import Foundation
import Network
import Observation
import OSLog

struct ModelDescriptor: Identifiable, Hashable, Sendable {
    enum Backend: String, Sendable, Hashable {
        case whisperKit
        case fluidAudio
        case openAI
        case openAIRealtime
        /// ElevenLabs' live models, on `ElevenLabsRealtimeEngine`.
        case elevenLabs
        /// Its model for finished recordings, on `ElevenLabsTranscriptionEngine`.
        case elevenLabsBatch
        /// Groq's Whisper models, on `OpenAITranscriptionEngine` — Groq speaks
        /// OpenAI's transcription API.
        case groq

        var cloudProvider: CloudProvider? {
            switch self {
            case .whisperKit, .fluidAudio: return nil
            case .openAI, .openAIRealtime: return .openAI
            case .elevenLabs, .elevenLabsBatch: return .elevenLabs
            case .groq: return .groq
            }
        }

        var isCloud: Bool { cloudProvider != nil }

        /// True for engines that transcribe a live audio stream — partials
        /// appear as the user speaks — rather than a buffered recording.
        var isStreaming: Bool {
            switch self {
            case .elevenLabs, .openAIRealtime: return true
            case .whisperKit, .fluidAudio, .openAI, .elevenLabsBatch, .groq: return false
            }
        }
    }

    let id: String
    let displayName: String
    let backend: Backend
    let backendModelId: String
    let approxSizeMB: Int
    let languages: String
    /// The languages this model transcribes, as lowercase ISO 639-1 codes —
    /// what `DictationTakePolicy.localFallback` checks the languages the user
    /// speaks against before offering it in place of a cloud model. `nil`
    /// means broadly multilingual (Whisper's 99): no list worth checking.
    /// `languages` is the same fact worded for the Models pane.
    var languageCodes: Set<String>? = nil
    /// Whether the app may choose this local model on the user's behalf — as
    /// the model a failure card offers when the cloud one can't run. False
    /// for the models whose own notes warn off real use (Whisper Base and
    /// Tiny): offering one of those as the way out would trade a refused
    /// request for a transcript full of mistakes. The user can still pick
    /// them anywhere. Only read for local models; cloud ones are never
    /// fallback candidates.
    var autoPickable: Bool = true
    /// Whether the app may transcribe conversations with this model in place
    /// of a live dictation model (`ConversationModelResolver`). False where
    /// that would upload them, at the user's cost, to a service they chose
    /// only for dictation: such a model is used only where it was picked.
    var standsInForLive: Bool = true
    /// Whether it says who said what in a conversation.
    var labelsSpeakers: Bool = false
    let notes: String
    let speed: Int
    /// Provider list price in USD per hour of audio, as published on the
    /// provider's pricing page in December 2026. `0` for local models (they cost
    /// nothing to run); `nil` when a price is not known, in which case the Models
    /// row omits the segment rather than guessing. Cloud usage is billed by the
    /// provider to the user's own API key, never by this app, so this is a
    /// courtesy estimate — per-minute list prices multiplied by 60.
    let pricePerHourUSD: Double?
    /// Published word error rates for this model, as of the December 2026
    /// snapshot. Artificial Analysis AA-WER is the primary source — it is the
    /// one benchmark that measures local models and cloud APIs on the same
    /// audio, and its streaming board is the only one that covers the live APIs
    /// at all. The Hugging Face Open ASR Leaderboard (English average) is the
    /// fallback for open-weights models AA has not run, and Whisper Large v3
    /// appears on both, which is what lets the two scales meet — see
    /// `ModelQualityScore`. Empty when nothing published covers the model, in
    /// which case it has no quality score rather than a guess. A model that AA
    /// no longer lists keeps its last figure, and its note says from when.
    let benchmarks: [WERMeasurement]
    /// Set on a model its provider is closing.
    var retirement: ModelRetirement? = nil

    /// Whether lists offer this model as a new choice. One that is closing
    /// stays in the catalog, so what already uses it, and History, can name it.
    var isOffered: Bool { retirement == nil }

    /// Whether History can transcribe a recording again with this model. Of
    /// the ones closing soon only the one that labels speakers can be picked,
    /// until its last day: what else labels them takes another provider's key.
    func isOfferedForTranscribingAgain(at date: Date) -> Bool {
        guard !isRealtime else { return false }
        return retirement.map { $0.endsSpeakerLabels && !$0.isOver(at: date) } ?? true
    }

    var isCloud: Bool { backend.isCloud }
    var isRealtime: Bool { backend.isStreaming }
    var approxSizeBytes: Int64 { Int64(approxSizeMB) * 1_000_000 }

    /// "$0.27/hr"; nil when the catalog has no price, or for a local model.
    var hourlyPrice: String? {
        guard let price = pricePerHourUSD, price > 0 else { return nil }
        return String(format: "$%.2f/hr", price)
    }

    /// What `seconds` of audio come to: "about $0.31", "under $0.01", or "Free"
    /// for a model on this Mac. Nil when the catalog has no price.
    func price(forSeconds seconds: Double) -> String? {
        guard isCloud else { return "Free" }
        guard let hourly = pricePerHourUSD else { return nil }
        let price = hourly * max(0, seconds) / 3_600
        return price < 0.01 ? "under $0.01" : String(format: "about $%.2f", price)
    }

    /// Display name with a trailing " (Provider)" removed, for showing a model
    /// where its provider is already said. Local models (no cloud provider)
    /// are returned unchanged.
    var sectionedDisplayName: String {
        guard let provider = backend.cloudProvider else { return displayName }
        let suffix = " (\(provider.displayName))"
        return displayName.hasSuffix(suffix)
            ? String(displayName.dropLast(suffix.count))
            : displayName
    }

    var resolverCandidate: ConversationModelResolver.Candidate {
        ConversationModelResolver.Candidate(
            id: id,
            provider: backend.cloudProvider?.rawValue,
            backendModelId: backendModelId,
            isRealtime: isRealtime,
            standsInForLive: standsInForLive,
            languageCount: ConversationModelResolver.languageCount(from: languages)
        )
    }

    /// Whether the model transcribes the language `identifier` names ("ja",
    /// "ja-JP"); true when that can't be told. Not just a look in
    /// `languageCodes`: for Scribe v3 those are what the Language menu offers,
    /// which is less than it hears (`ScribeLanguage.menuCodes`).
    func knowsLanguage(_ identifier: String) -> Bool {
        guard let languageCodes, let code = SpokenLanguages.primarySubtag(identifier) else { return true }
        let codes = SpokenLanguages.codes(sameLanguageAs: code)
        return !languageCodes.isDisjoint(with: codes)
            || (languageCodes == ScribeLanguage.menuCodes && codes.contains { ScribeLanguage.code($0) != nil })
    }

    /// 1...10 accuracy score derived from `benchmarks`; `nil` when unmeasured.
    var quality: Double? { ModelQualityScore.score(for: benchmarks) }

    /// True when `quality` rests on indirect evidence rather than an
    /// Artificial Analysis figure of this model's own, so the Models row
    /// prefixes the score with "≈".
    var isQualityApproximate: Bool { ModelQualityScore.isApproximate(benchmarks) }
}

enum ModelCatalog {
    /// Every model, in curated order. In the Intel slice the local models run
    /// on transcribe.cpp (`TranscribeCppEngine`) and take the sizes of its
    /// downloads (`ModelDescriptor.adaptedForIntel`). On Apple Silicon the
    /// real Whisper Large v3 isn't among them: what WhisperKit would download
    /// for it is Turbo again (`MergedModels`).
    #if arch(x86_64)
    static let all: [ModelDescriptor] = everyModel.map(\.adaptedForIntel)
    #else
    static let all: [ModelDescriptor] = everyModel.filter { MergedModels.ids[$0.id] == nil }
    #endif

    private static let everyModel: [ModelDescriptor] = [
        ModelDescriptor(
            id: "parakeet-tdt-v3",
            displayName: "Parakeet TDT v3",
            backend: .fluidAudio,
            backendModelId: "parakeet-tdt-v3",
            approxSizeMB: 470,
            languages: "25 European languages",
            languageCodes: [
                "bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it",
                "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk",
            ],
            notes: "Fastest on your Mac. Best for English and major European languages.",
            speed: 10,
            pricePerHourUSD: 0,
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 4.5,
                    isEstimate: false,
                    note: "Best-host figure (Together AI)."
                ),
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 6.32, isEstimate: false, note: nil),
            ]
        ),
        ModelDescriptor(
            id: "whisper-large-v3-turbo",
            displayName: "Whisper Large v3 Turbo",
            backend: .whisperKit,
            backendModelId: "openai_whisper-large-v3-v20240930_turbo",
            approxSizeMB: 1638,
            languages: "99",
            notes: "Excellent accuracy in 99 languages. A great all-rounder.",
            speed: 7,
            pricePerHourUSD: 0,
            benchmarks: [
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 7.75, isEstimate: false, note: nil),
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 4.5,
                    isEstimate: false,
                    note: "Best-host figure (Groq)."
                ),
            ]
        ),
        ModelDescriptor(
            id: "whisper-large-v3",
            displayName: "Whisper Large v3",
            backend: .whisperKit,
            backendModelId: "openai_whisper-large-v3-v20240930",
            approxSizeMB: 1620,
            languages: "99",
            notes: "Extremely accurate offline. Noticeably slower than Turbo.",
            speed: 3,
            pricePerHourUSD: 0,
            benchmarks: [
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 7.44, isEstimate: false, note: nil),
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 3.9,
                    isEstimate: false,
                    note: "Best-host figure (fal.ai)."
                ),
            ]
        ),
        ModelDescriptor(
            id: "whisper-small",
            displayName: "Whisper Small",
            backend: .whisperKit,
            backendModelId: "openai_whisper-small",
            approxSizeMB: 486,
            languages: "99",
            notes: "Smaller and faster, but makes more mistakes.",
            speed: 8,
            pricePerHourUSD: 0,
            benchmarks: [
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 8.59, isEstimate: false, note: nil),
            ]
        ),
        ModelDescriptor(
            id: "whisper-base",
            displayName: "Whisper Base",
            backend: .whisperKit,
            backendModelId: "openai_whisper-base",
            approxSizeMB: 147,
            languages: "99",
            autoPickable: false,
            notes: "Very small. Quite a few mistakes — only worth it on slow Macs.",
            speed: 9,
            pricePerHourUSD: 0,
            benchmarks: [
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 10.32, isEstimate: false, note: nil),
            ]
        ),
        ModelDescriptor(
            id: "whisper-tiny",
            displayName: "Whisper Tiny",
            backend: .whisperKit,
            backendModelId: "openai_whisper-tiny",
            approxSizeMB: 77,
            languages: "99",
            autoPickable: false,
            notes: "Smallest. Lots of mistakes — mainly useful for testing.",
            speed: 10,
            pricePerHourUSD: 0,
            benchmarks: [
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 12.81, isEstimate: false, note: nil),
            ]
        ),
        ModelDescriptor(
            id: "elevenlabs-scribe-v3-live",
            displayName: "Scribe v3 Live (ElevenLabs)",
            backend: .elevenLabs,
            backendModelId: "scribe_v3_live",
            approxSizeMB: 0,
            languages: "90+",
            languageCodes: ScribeLanguage.menuCodes,
            notes: "ElevenLabs' newest live streaming model — words appear as you speak. Audio goes to ElevenLabs.",
            speed: 10,
            pricePerHourUSD: 0.22, // list price
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 2.7,
                    isEstimate: false,
                    note: "AA-WER Streaming, final transcript."
                ),
            ]
        ),
        ModelDescriptor(
            id: "elevenlabs-scribe-v2-realtime",
            displayName: "Scribe v2 Realtime (ElevenLabs)",
            backend: .elevenLabs,
            backendModelId: "scribe_v2_realtime",
            approxSizeMB: 0,
            languages: "90+",
            notes: "Live streaming — words appear as you speak. Audio goes to ElevenLabs.",
            speed: 10,
            pricePerHourUSD: 0.22, // list price
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 3.3,
                    isEstimate: false,
                    note: "AA-WER Streaming, final transcript."
                ),
            ]
        ),
        ModelDescriptor(
            id: "elevenlabs-scribe-v3",
            displayName: "Scribe v3 (ElevenLabs)",
            backend: .elevenLabsBatch,
            backendModelId: "scribe_v3",
            approxSizeMB: 0,
            languages: "90+",
            languageCodes: ScribeLanguage.menuCodes,
            standsInForLive: false,
            labelsSpeakers: true,
            notes: "Labels who said what in conversations and files. Audio goes to ElevenLabs.",
            // Artificial Analysis measures it at about half the speed of
            // Groq's Whisper Large v3 (9), and well ahead of OpenAI's (4–7).
            speed: 8,
            pricePerHourUSD: 0.20, // list price, speaker labels included
            benchmarks: [
                WERMeasurement(benchmark: .artificialAnalysis, percent: 1.9, isEstimate: false, note: nil),
            ]
        ),
        ModelDescriptor(
            id: "openai-gpt-live-transcribe",
            displayName: "GPT Live Transcribe (OpenAI)",
            backend: .openAIRealtime,
            backendModelId: "gpt-live-transcribe",
            approxSizeMB: 0,
            languages: "99+",
            notes: "OpenAI's newest live streaming model — words appear as you speak. Audio goes to OpenAI.",
            speed: 10,
            pricePerHourUSD: 1.02, // $0.017/min
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 3.8,
                    isEstimate: false,
                    note: "AA-WER Streaming, final transcript."
                ),
            ]
        ),
        ModelDescriptor(
            id: "openai-gpt-realtime-whisper",
            displayName: "GPT Realtime Whisper (OpenAI)",
            backend: .openAIRealtime,
            backendModelId: "gpt-realtime-whisper",
            approxSizeMB: 0,
            languages: "99+",
            notes: "Live streaming built for the lowest latency. Audio goes to OpenAI.",
            speed: 10,
            pricePerHourUSD: 1.02, // $0.017/min
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 4.7,
                    isEstimate: false,
                    note: "AA-WER Streaming, final transcript (7.2% at first partial)."
                ),
            ]
        ),
        ModelDescriptor(
            id: "openai-gpt-4o-transcribe-realtime",
            displayName: "GPT-4o Transcribe Realtime (OpenAI)",
            backend: .openAIRealtime,
            backendModelId: "gpt-4o-transcribe",
            approxSizeMB: 0,
            languages: "99+",
            notes: "Live streaming — words appear as you speak. Audio goes to OpenAI.",
            speed: 9,
            // Realtime sessions bill at the same audio-token rate as the batch
            // gpt-4o-transcribe model.
            pricePerHourUSD: 0.36, // $0.006/min
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 4.0,
                    isEstimate: true,
                    note: "Not on the streaming leaderboard; carried over from GPT-4o Transcribe's batch score of September 2026."
                ),
            ],
            retirement: ModelRetirement(
                day: ModelRetirement.openAITranscriptionDay,
                replacementID: "openai-gpt-transcribe",
                liveReplacementID: "openai-gpt-live-transcribe"
            )
        ),
        ModelDescriptor(
            id: "openai-gpt-transcribe",
            displayName: "GPT Transcribe (OpenAI)",
            backend: .openAI,
            backendModelId: "gpt-transcribe",
            approxSizeMB: 0,
            languages: "99+",
            // OpenAI's highest-scoring model on Artificial Analysis AA-WER
            // (3.2% against GPT-4o Transcribe's 4.0%). That matches
            // OpenAI's own guide: "Start with
            // `gpt-transcribe`. This is the recommended model for transcribing
            // recorded speech in its original language" — GPT-4o Transcribe is
            // now reserved for speaker labels, timestamps, subtitles, or
            // translation. It is also cheaper ($0.0045 vs $0.006/min).
            notes: "OpenAI's recommended transcription model — newer and cheaper than GPT-4o Transcribe. Audio goes to OpenAI.",
            speed: 6,
            pricePerHourUSD: 0.27, // $0.0045/min
            benchmarks: [
                WERMeasurement(benchmark: .artificialAnalysis, percent: 3.2, isEstimate: false, note: nil),
            ]
        ),
        ModelDescriptor(
            id: "openai-gpt-4o-transcribe",
            displayName: "GPT-4o Transcribe (OpenAI)",
            backend: .openAI,
            backendModelId: "gpt-4o-transcribe",
            approxSizeMB: 0,
            languages: "99+",
            // Was "the most accurate option overall" here. Artificial Analysis
            // last measured it at 4.0% AA-WER against gpt-transcribe's 3.2%, so
            // the superlative goes with the chip — it lands about a point
            // below, still a strong model, just no longer the one to reach
            // for first. It is also the pricier of the two: $0.006/min against
            // gpt-transcribe's $0.0045.
            notes: "Previous-generation cloud model, still very accurate. Audio goes to OpenAI.",
            speed: 5,
            pricePerHourUSD: 0.36, // $0.006/min
            benchmarks: [
                WERMeasurement(benchmark: .artificialAnalysis, percent: 4.0, isEstimate: false, note: "Published in September 2026."),
            ],
            retirement: ModelRetirement(
                day: ModelRetirement.openAITranscriptionDay,
                replacementID: "openai-gpt-transcribe"
            )
        ),
        ModelDescriptor(
            id: "openai-gpt-4o-transcribe-diarize",
            displayName: "GPT-4o Transcribe Diarize (OpenAI)",
            backend: .openAI,
            backendModelId: "gpt-4o-transcribe-diarize",
            approxSizeMB: 0,
            languages: "99+",
            labelsSpeakers: true,
            notes: "Labels who said what — best for meetings. Audio goes to OpenAI.",
            speed: 4,
            pricePerHourUSD: 0.36, // $0.006/min, no diarization surcharge
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 4.0,
                    isEstimate: true,
                    note: "Not independently benchmarked; OpenAI calls it roughly comparable to GPT-4o Transcribe, whose score of September 2026 this is."
                ),
            ],
            retirement: ModelRetirement(
                day: ModelRetirement.openAITranscriptionDay,
                replacementID: "openai-gpt-transcribe",
                speakerLabelsID: "elevenlabs-scribe-v3"
            )
        ),
        ModelDescriptor(
            id: "openai-gpt-4o-mini-transcribe",
            displayName: "GPT-4o Mini Transcribe (OpenAI)",
            backend: .openAI,
            backendModelId: "gpt-4o-mini-transcribe",
            approxSizeMB: 0,
            languages: "99+",
            notes: "Nearly as accurate as GPT-4o Transcribe and cheaper to run.",
            speed: 7,
            pricePerHourUSD: 0.18, // $0.003/min
            benchmarks: [
                WERMeasurement(benchmark: .artificialAnalysis, percent: 4.5, isEstimate: false, note: "Published in September 2026."),
            ],
            retirement: ModelRetirement(
                day: ModelRetirement.openAITranscriptionDay,
                replacementID: "openai-gpt-transcribe"
            )
        ),
        ModelDescriptor(
            id: "openai-whisper-1",
            displayName: "Whisper-1 (OpenAI)",
            backend: .openAI,
            backendModelId: "whisper-1",
            approxSizeMB: 0,
            languages: "99",
            notes: "OpenAI's older online model. Less accurate than GPT-4o.",
            speed: 6,
            pricePerHourUSD: 0.36, // $0.006/min
            benchmarks: [
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 4.1,
                    isEstimate: false,
                    note: "Listed by Artificial Analysis as Whisper Large v2 (OpenAI) in September 2026."
                ),
            ],
            retirement: ModelRetirement(
                day: ModelRetirement.openAITranscriptionDay,
                replacementID: "openai-gpt-transcribe"
            )
        ),
        ModelDescriptor(
            id: "groq-whisper-large-v3-turbo",
            displayName: "Whisper Large v3 Turbo (Groq)",
            backend: .groq,
            backendModelId: "whisper-large-v3-turbo",
            approxSizeMB: 0,
            languages: "99",
            notes: "Whisper Large v3 Turbo on Groq — very fast and the cheapest cloud option. Audio goes to Groq.",
            speed: 10,
            // List price; Groq bills each request for at least 10 s of audio,
            // so a short dictation costs a little more than this suggests.
            pricePerHourUSD: 0.04,
            benchmarks: [
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 7.75, isEstimate: false, note: nil),
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 4.5,
                    isEstimate: false,
                    note: "Measured on Groq — Artificial Analysis's best host for this model."
                ),
            ]
        ),
        ModelDescriptor(
            id: "groq-whisper-large-v3",
            displayName: "Whisper Large v3 (Groq)",
            backend: .groq,
            backendModelId: "whisper-large-v3",
            approxSizeMB: 0,
            languages: "99",
            notes: "Full Whisper Large v3 on Groq — a little more accurate than Turbo. Audio goes to Groq.",
            speed: 9,
            pricePerHourUSD: 0.111, // list price; at least 10 s billed per request
            benchmarks: [
                WERMeasurement(benchmark: .openASRLeaderboard, percent: 7.44, isEstimate: false, note: nil),
                WERMeasurement(
                    benchmark: .artificialAnalysis,
                    percent: 3.9,
                    isEstimate: true,
                    note: "Artificial Analysis's best-host figure for these weights (fal.ai); Groq serves the same model."
                ),
            ]
        ),
    ]

    /// The model with `id`, or the one it was merged into (`MergedModels`).
    /// The result's `id` can differ from `id` then, so whatever is stored
    /// goes through `MergedModels.currentID` before it is compared with one.
    static func model(for id: String) -> ModelDescriptor? {
        let id = MergedModels.currentID(for: id)
        return all.first { $0.id == id }
    }

    /// What a picker lists: every offered model, and the one with `id`, so a
    /// choice made earlier stays in its own list.
    static func choices(keeping id: String?) -> [ModelDescriptor] {
        all.filter { $0.isOffered || $0.id == id }
    }

    /// The model `id` runs on: itself, or its replacement once its provider
    /// has closed it.
    static func openModel(for id: String, at date: Date = ModelRetirement.today) -> ModelDescriptor? {
        guard let model = model(for: id) else { return nil }
        guard let retirement = model.retirement, retirement.isOver(at: date) else { return model }
        return self.model(for: retirement.replacementID)
    }

    /// The dictation model on a fresh install, and the local model that
    /// conversations fall back to when nothing else fits.
    static let defaultModelID = "parakeet-tdt-v3"

    /// Per provider, the batch model that transcribes conversations in place of
    /// a realtime model with no batch twin (see `ConversationModelResolver`).
    /// OpenAI's own recommendation for recorded speech. ElevenLabs has none:
    /// Scribe v3 never stands in (`standsInForLive`), so its live models fall
    /// back to another provider's model or a local one.
    /// Groq has no live model, so it needs no entry: its models only stand in
    /// for another provider's, and then the first ready one in catalog order
    /// (Turbo) is used.
    static let preferredConversationBatchModelIDs: [CloudProvider: String] = [
        .openAI: "openai-gpt-transcribe",
    ]
}

enum ModelReadiness: Equatable {
    case notInstalled
    case installed(sizeBytes: Int64)
    case preparing(fraction: Double, message: String)
    case failed(String)

    var isInstalled: Bool {
        if case .installed = self { return true }
        return false
    }

    /// Preparing, in the load/compile tail (CoreML prewarm) rather than
    /// fetching files. The engines report no separate phase for it, only
    /// their progress messages ("Loading model into memory…", "Compiling
    /// AudioEncoder…"), so this reads those. "Downloading 3/12 files"
    /// contains "load" too, so the download phase is ruled out first —
    /// otherwise every download read as unmetered, and the stall watchdog
    /// never evicted one that had stopped.
    var isLoadingOrCompiling: Bool {
        guard case .preparing(_, let message) = self else { return false }
        let lower = message.lowercased()
        if lower.hasPrefix("download") { return false }
        return lower.contains("load") || lower.contains("compil")
    }

    /// Preparing, and not yet past fetching the model's files: the folder on
    /// disk may hold some of them already, but not a model that loads.
    var isDownloading: Bool {
        guard case .preparing = self else { return false }
        return !isLoadingOrCompiling
    }

    /// Preparing, and certainly fetching files. `isDownloading` is also true
    /// at the "Starting…" and "Ready" that a load from disk goes through.
    var isFetchingFiles: Bool {
        guard case .preparing(_, let message) = self else { return false }
        return ["Connecting", "Downloading"].contains { message.hasPrefix($0) }
    }
}

@Observable
@MainActor
final class ModelRegistry {
    private enum Keys {
        static let activeModelId = "activeModelId"
        static let conversationModelId = "conversationModelId"
        static let cancelledDownloadsToRemove = "cancelledDownloadsToRemove"
        static let launchSkippedDownload = "launchSkippedDownload"
        static let closedModelNotice = "closedModelNotice"
    }

    static let shared = ModelRegistry()

    private(set) var activeModelId: String

    /// Explicit model for conversations/meetings, independent of dictation.
    /// `nil` means "follow the dictation model" (`activeModel`).
    private(set) var conversationModelId: String?
    /// The picks moved off closed models, until the user has seen it.
    private(set) var closedModelNotice: ClosedModelNotice? {
        didSet {
            guard closedModelNotice != oldValue else { return }
            UserDefaults.standard.set(
                closedModelNotice.flatMap { try? JSONEncoder().encode($0) },
                forKey: Keys.closedModelNotice
            )
        }
    }
    private(set) var readiness: [String: ModelReadiness] = [:]

    /// The local models on disk whole — downloaded and loadable offline
    /// (`ModelStorage.isDownloaded`) — as of the last change to what is
    /// installed. `localFallbackCandidates` reads this instead of walking the
    /// model folders and every model's `readiness`, so a History row that
    /// asks for a fallback in its body neither walks the disk on each render
    /// nor re-renders on each download progress tick. Refreshed only where
    /// the answer can change: a load that turns into a download, a preparation
    /// that ends (installed, failed or stalled out), a delete, and
    /// `refreshInstalledState`.
    private(set) var downloadedLocalModelIDs: Set<String> = []

    /// Without a value here, so that setting it in `init` doesn't store the
    /// skipped id again under its current name (`updateStoredModelIDs`).
    private(set) var downloads: ModelDownloadLedger {
        didSet {
            guard downloads.launchSkippedID != oldValue.launchSkippedID else { return }
            if let id = downloads.launchSkippedID {
                UserDefaults.standard.set(id, forKey: Keys.launchSkippedDownload)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.launchSkippedDownload)
            }
        }
    }

    /// Why a local preparation failed, for the readiness's `.failed`;
    /// `ModelDownloadFailure.sentence` words it for the Models pane.
    private(set) var failureCauses: [String: ModelDownloadFailure.Cause] = [:]

    /// Per model, the cancelled preparations still winding down
    /// (`ModelDownloadLedger`). A new preparation of the model waits on it.
    @ObservationIgnored
    private var drainTasks: [String: Task<Void, Never>] = [:]

    @ObservationIgnored
    private var engines: [String: TranscriptionEngine] = [:]

    /// Ids of the resident **local** engines, least-recently-used first. A local
    /// engine holds its CoreML model in memory for as long as it's referenced,
    /// and nothing but `deleteModel` ever dropped one — so trying a few models
    /// in one session kept every one of them resident until relaunch. Cloud
    /// engines are a URLSession and a few fields, so they stay cached untracked.
    @ObservationIgnored
    private var residentLocalEngines: [String] = []

    /// How many local engines stay warm. Two covers the common case — dictation
    /// and conversations on different models — while switching models releases
    /// the one that fell out instead of stacking it up. An evicted model simply
    /// reloads on its next use; `prepareModel` already handles that path.
    private static let maxResidentLocalEngines = 2

    /// Engines for background batch work (meeting transcription, transcript
    /// regeneration), deliberately never shared with `engines`. An engine runs
    /// one inference at a time, so a meeting chunk-transcribing on dictation's
    /// instance left a short dictation queued behind it for tens of seconds.
    /// One resident is enough: those jobs don't run side by side.
    @ObservationIgnored
    private var backgroundEngines: [String: TranscriptionEngine] = [:]

    @ObservationIgnored
    private var residentBackgroundLocalEngines: [String] = []

    private static let maxResidentBackgroundLocalEngines = 1

    @ObservationIgnored
    private var preparationTasks: [String: Task<TranscriptionEngine?, Never>] = [:]

    @ObservationIgnored
    private var preparationGenerations: [String: UInt64] = [:]

    /// `prepare()` (HuggingFace download, CoreML compile) has no internal
    /// timeout, so a stalled network read parks the caller forever. Treat a
    /// preparation that makes no progress for this long as stuck.
    private static let prepareStallTimeoutMs = 120_000
    /// The same, once files are coming in ("Downloading x/y files").
    /// WhisperKit's Hub downloader reports progress only per 10 MB chunk, and
    /// weighs each file the same whatever its size, so on a slow link a
    /// healthy download can go two minutes without moving. A dead connection
    /// doesn't need this to end it — both libraries' own transport timeouts
    /// (the Hub's 10 s with retries, URLSession's 60 s) get there first — so
    /// this is only the backstop, and a long one costs little.
    private static let downloadStallTimeoutMs = 300_000
    private static let prepareStallPollMs = 1_000

    private init() {
        // A stored id the catalog no longer holds falls back to the default,
        // as a stale `conversationModelId` does. Left in place rather than
        // overwritten, like that one.
        self.activeModelId = UserDefaults.standard.string(forKey: Keys.activeModelId)
            .flatMap { ModelCatalog.model(for: $0)?.id }
            ?? ModelCatalog.defaultModelID
        self.conversationModelId = UserDefaults.standard.string(forKey: Keys.conversationModelId)
            .map(MergedModels.currentID)
        self.downloads = ModelDownloadLedger(
            launchSkippedID: UserDefaults.standard.string(forKey: Keys.launchSkippedDownload)
                .map(MergedModels.currentID)
        )
        self.closedModelNotice = UserDefaults.standard.data(forKey: Keys.closedModelNotice)
            .flatMap { try? JSONDecoder().decode(ClosedModelNotice.self, from: $0) }
        #if arch(x86_64)
        TranscribeCppModel.removeLegacyWhisperCppModels()
        #endif
        removeDownloadsCancelledBeforeQuit()
        // Second, so it never counts on a copy that is about to go.
        removeSpareModelCopies()
        refreshInstalledState()
        NotificationCenter.default.addObserver(
            forName: OpenAIAPIKeyStore.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshCloudReadiness() }
        }
        NotificationCenter.default.addObserver(
            forName: ElevenLabsAPIKeyStore.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshCloudReadiness() }
        }
        NotificationCenter.default.addObserver(
            forName: GroqAPIKeyStore.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshCloudReadiness() }
        }
    }

    /// Kick off a background download of the active model if it isn't already
    /// installed or being prepared. Safe to call multiple times — no-ops when
    /// the model is already present or a download is in flight, and for a
    /// model whose download the user cancelled (`ModelDownloadLedger`).
    func bootstrapActiveModelIfNeeded() {
        let id = activeModelId
        guard let descriptor = ModelCatalog.model(for: id) else { return }
        if descriptor.isCloud { return }
        if downloads.skipsLaunchDownload(of: id) {
            AppLog.engine.notice("Launch download of \(id, privacy: .public) skipped: the user cancelled it")
            return
        }
        switch readiness(for: id) {
        case .installed, .preparing:
            return
        case .notInstalled, .failed:
            Task { [weak self] in
                await self?.prepareModel(id: id)
            }
        }
    }

    /// Loads the active model a few seconds after launch, so the first take
    /// of the day doesn't wait on loading it (for CoreML, a compile). Only a
    /// local model already on disk and not yet loaded: a download is
    /// `bootstrapActiveModelIfNeeded`'s, and a cloud model has nothing to load.
    /// Nor one whose download the user cancelled: its files didn't load, so
    /// loading them would only start that download again.
    /// A take that starts first shares this load through `prepareModel`.
    func warmActiveModelAfterLaunch() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.launchWarmDelay)
            guard let self, let descriptor = self.activeModel, !descriptor.isCloud,
                  self.isOnDisk(descriptor),
                  !self.isResident(descriptor.id),
                  !self.downloads.skipsLaunchDownload(of: descriptor.id) else { return }
            AppLog.engine.info("Loading \(descriptor.id, privacy: .public) ahead of the first take")
            await self.prepareModel(id: descriptor.id)
        }
    }

    private static let launchWarmDelay: Duration = .seconds(5)

    /// Whether `id`'s engine is loaded, so `prepareModel` returns it at once.
    func isResident(_ id: String) -> Bool {
        engines[id] != nil && readiness[id]?.isInstalled == true
    }

    /// Every file a load needs is on disk (`ModelStorage.isDownloaded`), not
    /// just the folder a download in progress writes into.
    func isOnDisk(_ descriptor: ModelDescriptor) -> Bool {
        ModelStorage.isDownloaded(descriptor, readiness: readiness(for: descriptor.id))
    }

    func refreshInstalledState() {
        for model in ModelCatalog.all {
            updateReadiness(for: model)
        }
        refreshDownloadedLocalModels()
    }

    /// Recomputes `downloadedLocalModelIDs`, assigning only on a change so
    /// its readers aren't invalidated for nothing.
    private func refreshDownloadedLocalModels() {
        let next = Set(ModelCatalog.all.lazy
            .filter { !$0.isCloud && self.isOnDisk($0) }
            .map(\.id))
        if next != downloadedLocalModelIDs {
            downloadedLocalModelIDs = next
        }
    }

    /// Cheaper variant used when only API-key-driven readiness can have
    /// changed. Skips disk scans for local models.
    private func refreshCloudReadiness() {
        for model in ModelCatalog.all where model.backend.isCloud {
            updateReadiness(for: model)
        }
    }

    private func updateReadiness(for model: ModelDescriptor) {
        let next: ModelReadiness
        switch model.backend.cloudProvider {
        case .openAI:
            next = OpenAIAPIKey.read() != nil ? .installed(sizeBytes: 0) : .notInstalled
        case .elevenLabs:
            next = ElevenLabsAPIKey.read() != nil ? .installed(sizeBytes: 0) : .notInstalled
        case .groq:
            next = GroqAPIKey.read() != nil ? .installed(sizeBytes: 0) : .notInstalled
        case nil:
            // A download in flight is its own readiness: its folder already
            // holds files, which would read as installed.
            if preparationTasks[model.id] != nil, case .preparing = readiness[model.id] { return }
            // Nor is the folder of a download the app quit part way through
            // installed: it reads as not downloaded, and Download finishes it.
            let state = ModelStorage.installedState(model)
            next = state.installed && ModelStorage.isWhole(model)
                ? .installed(sizeBytes: state.sizeBytes)
                : .notInstalled
        }
        // Avoid spurious view invalidation: @Observable propagates assignments
        // regardless of equality, so guard with an explicit compare.
        if readiness[model.id] != next {
            readiness[model.id] = next
        }
    }

    var totalDiskUsageBytes: Int64 {
        ModelCatalog.all.reduce(Int64(0)) { total, model in
            if case .installed(let bytes) = readiness[model.id] {
                return total + bytes
            }
            return total
        }
    }

    var activeModel: ModelDescriptor? {
        ModelCatalog.model(for: activeModelId)
    }

    /// Model used to transcribe conversations/meetings: the explicitly chosen
    /// one when set and still present in the catalog (a stale stored id falls
    /// back), otherwise the dictation model — with a live model swapped for a
    /// batch one, since a finished recording is no job for a streaming engine.
    var conversationModel: ModelDescriptor? {
        if let id = conversationModelId, let explicit = ModelCatalog.model(for: id) {
            return conversationTranscription(for: explicit).model
        }
        return dictationModelForConversations?.model
    }

    /// What "Same as dictation" transcribes conversations with right now: the
    /// dictation model, or the batch model standing in for a live one — and
    /// whether that model has to be downloaded first.
    var dictationModelForConversations: (model: ModelDescriptor, needsDownload: Bool)? {
        activeModel.map(conversationTranscription(for:))
    }

    /// `model` itself unless it's realtime; then the batch model that
    /// `ConversationModelResolver` picks. A cloud model counts as ready while
    /// its readiness says the provider's key is set, a local one while it is
    /// installed (or on its way).
    ///
    /// A closed model is swapped for its replacement here too: a dictation in
    /// progress holds the stored picks still (`moveOffClosedModels`), and a
    /// conversation that ends meanwhile must not be sent to it.
    private func conversationTranscription(for model: ModelDescriptor) -> (model: ModelDescriptor, needsDownload: Bool) {
        let model = ModelCatalog.openModel(for: model.id) ?? model
        guard model.isRealtime else { return (model, false) }
        let preferred = Dictionary(uniqueKeysWithValues: ModelCatalog.preferredConversationBatchModelIDs.map {
            ($0.key.rawValue, $0.value)
        })
        let resolution = ConversationModelResolver.resolve(
            model.resolverCandidate,
            catalog: ModelCatalog.all.map(\.resolverCandidate),
            preferredBatchModelIDs: preferred,
            isReady: { [readiness] id in
                switch readiness[id] {
                case .installed, .preparing: return true
                case .notInstalled, .failed, nil: return false
                }
            },
            defaultLocalModelID: ModelCatalog.defaultModelID
        )
        guard let resolved = ModelCatalog.model(for: resolution.id) else { return (model, false) }
        return (resolved, resolution.needsDownload)
    }

    /// The user picked a dictation model. Picking any model — Switch Back
    /// included — ends a switch "Use for Dictation" made, so the Models
    /// pane's "Switched from …" banner goes with it.
    func setActive(_ modelId: String) {
        guard ModelCatalog.model(for: modelId) != nil else { return }
        activeModelId = modelId
        UserDefaults.standard.set(modelId, forKey: Keys.activeModelId)
        downloads.dictationModelChanged(to: modelId)
        CloudCreditStatus.shared.clearSwitchedFrom()
    }

    /// "Use for Dictation" on an out-of-credit failure card: makes the local
    /// `modelId` the dictation model, and remembers `cloudModelId` so the
    /// Models pane can offer to switch back once the balance is topped up.
    /// The one place the rescue changes the dictation model, and only on that
    /// explicit click.
    func useForDictation(_ modelId: String, switchingFrom cloudModelId: String) {
        guard ModelCatalog.model(for: modelId) != nil else { return }
        setActive(modelId)
        CloudCreditStatus.shared.noteSwitchedForDictation(from: cloudModelId)
    }

    /// Sets the conversation model. Pass `nil` to follow the dictation model
    /// (this clears the stored preference).
    func setConversationModel(_ modelId: String?) {
        conversationModelId = modelId
        if let modelId {
            UserDefaults.standard.set(modelId, forKey: Keys.conversationModelId)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.conversationModelId)
        }
    }

    // MARK: - Models their provider closes

    /// What the user has chosen for each role, as stored.
    var picks: ModelPicks {
        ModelPicks(
            dictation: activeModelId,
            conversations: conversationModelId,
            secondShortcut: HotkeyStore.shared.secondModelId
        )
    }

    func setPick(_ modelId: String, for role: ModelPicks.Role) {
        switch role {
        case .dictation: setActive(modelId)
        case .conversations: setConversationModel(modelId)
        case .secondShortcut: HotkeyStore.shared.updateSecondModel(to: modelId)
        }
    }

    /// Moves every pick on a model its provider has closed to the replacement,
    /// and keeps a notice of it. Run at launch and as a take starts; a no-op
    /// while a dictation holds its model still.
    ///
    /// `refusedId` is a model the provider just refused as gone, whatever this
    /// Mac's date says: the user pressed the failure card's button for its
    /// replacement, which is reason enough to move mid-session.
    func moveOffClosedModels(refusedId: String? = nil) {
        guard refusedId != nil || ModelSwitchPolicy.canChangeDictationModel else { return }
        let today = ModelRetirement.today
        let (moved, moves) = picks.movingOff { id in
            guard let retirement = ModelCatalog.model(for: id)?.retirement,
                  id == refusedId || retirement.isOver(at: today) else { return nil }
            return retirement
        }
        for move in moves {
            AppLog.engine.notice("Moved \(move.role.rawValue, privacy: .public) off \(move.from, privacy: .public), closed by its provider, to \(move.to, privacy: .public)")
            setPick(move.to, for: move.role)
        }
        let standing = closedModelNotice?.standing(in: moved)
        closedModelNotice = moves.isEmpty ? standing : ClosedModelNotice(moves: (standing?.moves ?? []) + moves)
    }

    /// The notice while it is worth showing: its moves still stand, and the
    /// replacement has its provider's key. Without one nothing was running on
    /// the closed model.
    var visibleClosedModelNotice: ClosedModelNotice? {
        guard let notice = closedModelNotice?.standing(in: picks),
              let provider = notice.moves.first.flatMap({ ModelCatalog.model(for: $0.to) })?.backend.cloudProvider,
              provider.hasAPIKey else { return nil }
        return notice
    }

    func dismissClosedModelNotice() {
        closedModelNotice = nil
    }

    func markClosedModelNoticeAnnounced() {
        closedModelNotice?.isAnnounced = true
    }

    func readiness(for modelId: String) -> ModelReadiness {
        readiness[modelId] ?? .notInstalled
    }

    // MARK: - Local fallback

    /// Every model on this Mac as `DictationTakePolicy.localFallback` weighs
    /// it, in catalog order. Installed means downloaded and loadable offline
    /// (`ModelStorage.isDownloaded`), as History's model menu asks it — read
    /// from `downloadedLocalModelIDs`, so it touches neither the disk nor
    /// `readiness`.
    func localFallbackCandidates() -> [DictationTakePolicy.LocalCandidate] {
        ModelCatalog.all.filter { !$0.isCloud }.map { model in
            DictationTakePolicy.LocalCandidate(
                id: model.id,
                isInstalled: downloadedLocalModelIDs.contains(model.id),
                languageCodes: model.languageCodes,
                sizeMB: model.approxSizeMB,
                autoPickable: model.autoPickable
            )
        }
    }

    /// The model on this Mac to offer in place of `failedModelId`, for the
    /// languages this user dictates in (`SpokenLanguages`, read from their
    /// recent dictations in History). Pass `canDownload: false` offline,
    /// where only a model already here helps. Cheap enough for a view's body:
    /// everything it reads is cached.
    func localFallback(
        replacing failedModelId: String,
        canDownload: Bool
    ) -> DictationTakePolicy.LocalFallback? {
        let spoken = SpokenLanguages.current(recentDictations: Self.recentDictations())
        return DictationTakePolicy.localFallback(
            candidates: localFallbackCandidates(),
            failedModelID: failedModelId,
            spokenLanguages: spoken.languages,
            primaryLanguage: spoken.primary,
            canDownload: canDownload
        )
    }

    /// The language this user dictates in that `model` doesn't know, for
    /// General → Language to say so: from the Language setting, else their
    /// recent dictations, else this Mac's first language. Of the dictations,
    /// only those a model that knows the Mac's language wrote count
    /// (`SpokenLanguages.unheard`). Cheap enough for a view's body.
    func unheardLanguage(by model: ModelDescriptor) -> SpokenLanguages.Unheard? {
        guard model.languageCodes != nil else { return nil }
        let macLanguage = Locale.preferredLanguages.first
        let dictations = Self.recentDictations { entry in
            guard let macLanguage, let modelId = entry.modelId, let writer = ModelCatalog.model(for: modelId) else {
                return false
            }
            return writer.knowsLanguage(macLanguage)
        }
        return SpokenLanguages.unheard(
            override: UserDefaults.standard.string(forKey: SpokenLanguages.overrideDefaultsKey),
            dictatedLanguages: SpokenLanguages.dictatedLanguages(in: dictations),
            macLanguage: macLanguage,
            modelKnows: model.knowsLanguage
        )
    }

    /// The newest dictations in History with a real transcript, newest
    /// first — what `SpokenLanguages` reads the user's languages from.
    /// Conversations are left out: half of what they hold is other people.
    private static func recentDictations(
        where counts: @escaping (RecordingHistoryEntry) -> Bool = { _ in true }
    ) -> [SpokenLanguages.Dictation] {
        Array(RecordingHistoryStore.shared.entries.lazy
            .filter { ($0.source ?? .dictation) == .dictation && !$0.transcriptIsPlaceholder && counts($0) }
            .prefix(SpokenLanguages.recentDictationsRead)
            .map { SpokenLanguages.Dictation(id: $0.id, text: $0.transcript) })
    }

    @discardableResult
    func prepareModel(id: String) async -> TranscriptionEngine? {
        guard let descriptor = ModelCatalog.model(for: id) else { return nil }

        if let existing = engines[id], readiness[id]?.isInstalled == true {
            touchResidentEngine(descriptor)
            return existing
        }

        if let existingTask = preparationTasks[id] {
            let generation = preparationGenerations[id] ?? 0
            let engine = await awaitPreparationOrStall(existingTask, id: id, generation: generation)
            if engine == nil { evictStalledPreparation(id: id, generation: generation) }
            return engine
        }

        let generation = nextPreparationGeneration(for: id)
        if !descriptor.isCloud {
            downloads.began(id, isDownload: !ModelStorage.isDownloaded(descriptor, readiness: readiness(for: id)))
        }
        failureCauses[id] = nil
        readiness[id] = .preparing(fraction: 0.0, message: "Starting…")
        let engine = makeEngine(for: descriptor)
        let drain = drainTasks[id]

        let task = Task<TranscriptionEngine?, Never> { @MainActor [weak self] in
            if let drain { await drain.value }
            guard let self, self.isCurrentPreparation(id: id, generation: generation),
                  !Task.isCancelled else { return nil }
            do {
                try await engine.prepare { [weak self] fraction, message in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.isCurrentPreparation(id: id, generation: generation) else { return }
                        let readiness = ModelReadiness.preparing(fraction: fraction, message: message)
                        self.readiness[id] = readiness
                        if readiness.isFetchingFiles, !self.downloads.canCancel(id) {
                            self.downloads.turnedIntoDownload(id, isRepair: ModelStorage.isDownloadWhole(descriptor))
                            self.refreshDownloadedLocalModels()
                        }
                    }
                }
                guard self.isCurrentPreparation(id: id, generation: generation),
                      !Task.isCancelled else { return nil }
                self.engines[id] = engine
                // Touch *before* evicting so the engine we're about to hand back
                // is the newest entry and can never be the one dropped.
                self.touchResidentEngine(descriptor)
                self.downloads.ended(id)
                self.readiness[id] = .installed(sizeBytes: ModelStorage.diskUsageBytes(descriptor))
                self.refreshDownloadedLocalModels()
                return engine
            } catch {
                guard self.isCurrentPreparation(id: id, generation: generation),
                      !Task.isCancelled else { return nil }
                let cause = descriptor.isCloud ? nil : await Self.failureCause(
                    of: error,
                    descriptor: descriptor,
                    wasDownloading: self.downloads.canCancel(id)
                )
                guard self.isCurrentPreparation(id: id, generation: generation),
                      !Task.isCancelled else { return nil }
                self.downloads.ended(id)
                if cause == .cancelled {
                    // Cancelled underneath us (URLError -999): no failure, and
                    // no download left in flight for the readiness to keep.
                    self.preparationTasks[id] = nil
                    self.updateReadiness(for: descriptor)
                } else {
                    self.failureCauses[id] = cause
                    self.readiness[id] = .failed(error.localizedDescription)
                }
                self.refreshDownloadedLocalModels()
                return nil
            }
        }
        preparationTasks[id] = task
        let prepared = await awaitPreparationOrStall(task, id: id, generation: generation)
        if isCurrentPreparation(id: id, generation: generation) {
            preparationTasks[id] = nil
        }
        if prepared == nil { evictStalledPreparation(id: id, generation: generation) }
        return prepared
    }

    /// A separate engine instance for background batch transcription. The
    /// download, dedup and stall handling all ride on `prepareModel`; only the
    /// loaded instance differs, so a long meeting can never hold up dictation.
    /// Cancelling the caller ends its wait with nil and leaves the shared
    /// download or load running, for dictation and the Models pane.
    func prepareBackgroundEngine(id: String) async -> TranscriptionEngine? {
        guard let descriptor = ModelCatalog.model(for: id) else { return nil }

        // A cached cloud engine outlives its API key: handing it back after
        // the key was removed would fail inside the transcription as "Call
        // prepare() first" instead of reading as the missing key it is. It
        // is dropped, and the preparation below says what is missing.
        if let existing = backgroundEngines[id] {
            let usable = descriptor.isCloud ? await existing.isReady : true
            if usable {
                touchResidentBackgroundEngine(descriptor)
                return existing
            }
            if backgroundEngines[id] === existing { backgroundEngines[id] = nil }
        }

        guard !Task.isCancelled else { return nil }
        let (prepared, ready) = AsyncStream.makeStream(of: Bool.self)
        Task { await ready.yield(prepareForBackground(id: id)) }
        // A cancelled wait on a stream ends at once; one on a task does not.
        var wait = prepared.makeAsyncIterator()
        guard await wait.next() ?? false, !Task.isCancelled else { return nil }

        let engine = makeEngine(for: descriptor)
        do {
            try await engine.prepare(progress: nil)
        } catch {
            AppLog.engine.error("Background engine \(id, privacy: .public) failed to prepare: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        backgroundEngines[id] = engine
        touchResidentBackgroundEngine(descriptor)
        return engine
    }

    /// Whether `id` is downloaded and loads, without leaving it in dictation's
    /// pool for a background transcription's sake.
    private func prepareForBackground(id: String) async -> Bool {
        guard await prepareModel(id: id) != nil else { return false }

        // `prepareModel` also drops its result into dictation's own pool as a
        // side effect of ensuring the download. When this isn't the active
        // dictation model, that's dead weight sitting in a 2-slot cache sized
        // for dictation's own needs — left in place, it can evict the model
        // dictation actually wants warm the next time it transcribes.
        if id != activeModelId {
            engines[id] = nil
            residentLocalEngines.removeAll { $0 == id }
        }
        return true
    }

    /// Awaits an in-flight preparation but gives up if it makes no progress for
    /// `stallTimeoutMs(for:)`. Returns the engine on success, or nil if the
    /// wait timed out — the underlying task is cancelled (best-effort) and left
    /// to be fenced by `evictStalledPreparation`. This is what keeps a stalled
    /// model download from parking the dictation state machine in `.preparing`
    /// (and, via the dedup above, every later attempt with it) until relaunch.
    private func awaitPreparationOrStall(
        _ task: Task<TranscriptionEngine?, Never>,
        id: String,
        generation: UInt64
    ) async -> TranscriptionEngine? {
        let gate = TimeoutGate()
        return await withCheckedContinuation { (continuation: CheckedContinuation<TranscriptionEngine?, Never>) in
            Task { @MainActor in
                let value = await task.value
                if gate.resolve() { continuation.resume(returning: value) }
            }
            Task { @MainActor in
                var lastFraction = -1.0
                var stalledMs = 0
                while stalledMs < Self.stallTimeoutMs(for: self.readiness[id]) {
                    try? await Task.sleep(for: .milliseconds(Self.prepareStallPollMs))
                    if gate.isResolved { return }
                    // Cancelled or deleted: the SDK call may not return for a
                    // while, and nobody should wait on it.
                    if !self.isCurrentPreparation(id: id, generation: generation) {
                        if gate.resolve() {
                            let ready = self.readiness[id]?.isInstalled == true ? self.engines[id] : nil
                            continuation.resume(returning: ready)
                        }
                        return
                    }
                    let readiness = self.readiness[id]
                    // The load/compile tail (CoreML prewarm) emits no progress
                    // callbacks and can legitimately run for minutes on a cold
                    // machine — don't count it as a stall. Only the metered
                    // download phase has a meaningful "no progress" signal.
                    if Self.isUnmeteredPrepPhase(readiness) {
                        stalledMs = 0
                        continue
                    }
                    let fraction = Self.preparingFraction(of: readiness)
                    if fraction > lastFraction + 0.0001 {
                        lastFraction = fraction
                        stalledMs = 0
                    } else {
                        stalledMs += Self.prepareStallPollMs
                    }
                }
                if gate.resolve() {
                    // The prepare may have completed in the same tick we timed
                    // out — prefer the real engine over a spurious failure.
                    if let ready = self.engines[id], self.readiness[id]?.isInstalled == true {
                        continuation.resume(returning: ready)
                    } else {
                        task.cancel()
                        continuation.resume(returning: nil)
                    }
                }
            }
        }
    }

    /// Fences a preparation that stalled out: drops the cached task and bumps
    /// the generation so the still-running task's late writes are ignored, then
    /// surfaces a recoverable failure. No-op once the task has finished
    /// (readiness is no longer `.preparing`).
    private func evictStalledPreparation(id: String, generation: UInt64) {
        guard isCurrentPreparation(id: id, generation: generation) else { return }
        guard case .preparing = readiness[id] else { return }
        preparationTasks[id] = nil
        downloads.ended(id)
        failureCauses[id] = .stalled
        readiness[id] = .failed("Preparation stalled. Check your connection and try again.")
        _ = nextPreparationGeneration(for: id)
        refreshDownloadedLocalModels()
    }

    // MARK: - Cancelling a download

    func canCancelDownload(id: String) -> Bool {
        guard case .preparing = readiness(for: id) else { return false }
        return downloads.canCancel(id)
    }

    /// Whether the last preparation of `id` ended in `cancelDownload`, so a
    /// caller that waited on it can stand down quietly instead of failing.
    func preparationWasCancelled(id: String) -> Bool {
        downloads.wasCancelled(id)
    }

    /// How many downloads of `id` the user has cancelled
    /// (`ModelDownloadLedger.cancelCount`).
    func downloadCancelCount(id: String) -> Int {
        downloads.cancelCount(id)
    }

    /// Stops a local model's download and removes its files, unless it was a
    /// repair (`ModelDownloadLedger.keepsFilesOnCancel`). What the SDK writes
    /// before it notices is removed when it returns, or at next launch.
    func cancelDownload(id: String) {
        guard let descriptor = ModelCatalog.model(for: id), !descriptor.isCloud,
              canCancelDownload(id: id), downloads.cancel(id, isDictationModel: id == activeModelId) else { return }
        AppLog.engine.notice("Download of \(id, privacy: .public) cancelled")
        let task = preparationTasks[id]
        task?.cancel()
        preparationTasks[id] = nil
        _ = nextPreparationGeneration(for: id)
        engines[id] = nil
        residentLocalEngines.removeAll { $0 == id }
        failureCauses[id] = nil
        let keepsFiles = downloads.keepsFilesOnCancel(id)
        if !keepsFiles { Self.removeFiles(of: descriptor) }
        updateReadiness(for: descriptor)
        refreshDownloadedLocalModels()
        persistDownloadsToRemove()

        let previous = drainTasks[id]
        drainTasks[id] = Task { @MainActor [weak self] in
            await previous?.value
            _ = await task?.value
            if !keepsFiles { Self.removeFiles(of: descriptor) }
            guard let self else { return }
            self.downloads.drained(id)
            self.persistDownloadsToRemove()
            if !self.downloads.isDraining(id) { self.drainTasks[id] = nil }
            if self.preparationTasks[id] == nil {
                self.updateReadiness(for: descriptor)
                self.refreshDownloadedLocalModels()
            }
        }
    }

    private static func removeFiles(of descriptor: ModelDescriptor) {
        do {
            try ModelStorage.deleteDownload(of: descriptor)
        } catch {
            AppLog.engine.error("Couldn't remove the files of \(descriptor.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persistDownloadsToRemove() {
        let ids = downloads.drainingIDs.filter { !downloads.keepsFilesOnCancel($0) }
        if ids.isEmpty {
            UserDefaults.standard.removeObject(forKey: Keys.cancelledDownloadsToRemove)
        } else {
            UserDefaults.standard.set(ids, forKey: Keys.cancelledDownloadsToRemove)
        }
    }

    /// A download cancelled just before a quit may have written files after
    /// the cancel removed them; they go before anything reads the disk.
    private func removeDownloadsCancelledBeforeQuit() {
        guard let ids = UserDefaults.standard.stringArray(forKey: Keys.cancelledDownloadsToRemove) else { return }
        for id in ids {
            // A merged id's files aren't in the folder its model downloads to.
            // They are an older copy, which `removeSpareModelCopies` judges.
            guard let descriptor = ModelCatalog.model(for: id), descriptor.id == id, !descriptor.isCloud else { continue }
            Self.removeFiles(of: descriptor)
        }
        UserDefaults.standard.removeObject(forKey: Keys.cancelledDownloadsToRemove)
    }

    /// Frees an older copy of a Whisper model that nothing loads
    /// (`WhisperKitCopies.spareOlder`). It can't take files from under a load
    /// or a download: no download writes there, and a load only reads there
    /// while that copy isn't spare. On Intel no model has one.
    ///
    /// The stored picks keep a merged id for as long as its files are there.
    /// v0.3.25, should the user go back to it, loads the older copy by that id,
    /// and would download it again once it is gone.
    private func removeSpareModelCopies() {
        let cleansUp = WhisperKitCopies.areCleanedUp(by: Bundle.main.bundleIdentifier)
        Task.detached(priority: .utility) { [weak self] in
            for variant in MergedModels.olderVariants.keys where cleansUp {
                guard let spare = ModelStorage.whisperKitCopies(variant: variant).spareOlder else { continue }
                let name = spare.folder.lastPathComponent
                do {
                    try spare.remove()
                    AppLog.engine.notice("Removed \(name, privacy: .public), an older copy of \(variant, privacy: .public)")
                } catch {
                    AppLog.engine.error("Couldn't remove \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            let hasOlderCopy = MergedModels.olderVariants.keys.contains {
                ModelStorage.whisperKitCopies(variant: $0).older?.isWhole == true
            }
            if !hasOlderCopy { await self?.updateStoredModelIDs() }
        }
    }

    /// Stores every pick under its current id, together: v0.3.25 skips a
    /// cancelled download only while that id is also the dictation model's.
    private func updateStoredModelIDs() {
        for key in [Keys.activeModelId, Keys.conversationModelId, Keys.launchSkippedDownload] {
            MergedModels.updateStoredID(forKey: key)
        }
        HotkeyStore.shared.updateStoredSecondModelID()
    }

    // MARK: - Why a download failed

    /// The failed preparation of `id` in one plain sentence; nil unless it
    /// failed. The full message stays in the readiness's `.failed`.
    func failureSentence(for id: String) -> String? {
        guard case .failed(let message) = readiness(for: id) else { return nil }
        return ModelDownloadFailure.sentence(for: failureCauses[id] ?? .other(message), formatBytes: \.formattedDiskSize)
            ?? message
    }

    /// `error` as `ModelDownloadFailure` reads it, plus what no error says
    /// reliably: being offline (only while downloading) and the room on disk.
    private static func failureCause(
        of error: Error,
        descriptor: ModelDescriptor,
        wasDownloading: Bool
    ) async -> ModelDownloadFailure.Cause {
        let root = (error as? TranscriptionEngineError)?.underlyingError ?? error
        let isOffline = wasDownloading ? await networkIsUnavailable() : false
        let freeBytes = (try? ModelStorage.modelsVolumeURL.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        ))?.volumeAvailableCapacityForImportantUsage
        return ModelDownloadFailure.cause(
            of: root,
            isOffline: isOffline,
            neededBytes: descriptor.approxSizeBytes,
            freeBytes: freeBytes
        )
    }

    /// One reading of the current network path. Built outside the main
    /// actor: the handler runs on the monitor's queue.
    private nonisolated static func networkIsUnavailable() async -> Bool {
        await withCheckedContinuation { continuation in
            let gate = TimeoutGate()
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                guard gate.resolve() else { return }
                monitor.cancel()
                continuation.resume(returning: path.status != .satisfied)
            }
            monitor.start(queue: DispatchQueue(label: "voice-to-text-ai.VoiceToText.models.network", qos: .utility))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                guard gate.resolve() else { return }
                monitor.cancel()
                continuation.resume(returning: false)
            }
        }
    }

    /// How long `readiness` may go without progress before it counts as
    /// stalled: `downloadStallTimeoutMs` for the whole fetch — including the
    /// "Connecting…" stretch before the first "Downloading" report, which on a
    /// slow link is where WhisperKit's first 10 MB chunk lands —
    /// `prepareStallTimeoutMs` otherwise.
    private static func stallTimeoutMs(for readiness: ModelReadiness?) -> Int {
        readiness?.isDownloading == true ? downloadStallTimeoutMs : prepareStallTimeoutMs
    }

    private static func preparingFraction(of readiness: ModelReadiness?) -> Double {
        if case .preparing(let fraction, _) = readiness { return fraction }
        // Any non-preparing state means the task finished; report full progress
        // so the stall watchdog doesn't fire while the value path resolves.
        return 1.0
    }

    /// The download phase reports continuous fraction progress, so a stall there
    /// is real. The load/compile phase (CoreML prewarm) is a blocking call that
    /// emits no progress — exempt it from stall detection so a slow cold compile
    /// isn't mistaken for a hang.
    private static func isUnmeteredPrepPhase(_ readiness: ModelReadiness?) -> Bool {
        readiness?.isLoadingOrCompiling ?? false
    }

    func deleteModel(id: String) {
        guard let descriptor = ModelCatalog.model(for: id) else { return }
        if descriptor.isCloud {
            engines[id] = nil
            backgroundEngines[id] = nil
            return
        }
        preparationTasks[id]?.cancel()
        preparationTasks[id] = nil
        _ = nextPreparationGeneration(for: id)
        downloads.ended(id)
        failureCauses[id] = nil
        engines[id] = nil
        residentLocalEngines.removeAll { $0 == id }
        backgroundEngines[id] = nil
        residentBackgroundLocalEngines.removeAll { $0 == id }
        do {
            try ModelStorage.delete(descriptor)
            readiness[id] = .notInstalled
        } catch {
            readiness[id] = .failed("Delete failed: \(error.localizedDescription)")
        }
        refreshDownloadedLocalModels()
    }

    // MARK: - Resident engine cache

    /// Marks a local engine as most-recently-used and drops whatever falls past
    /// `maxResidentLocalEngines`. Dropping the last reference here is what
    /// actually frees the CoreML model — an engine still mid-transcription is
    /// held by its caller and survives until that call returns, so eviction can
    /// never pull the model out from under a running request.
    private func touchResidentEngine(_ descriptor: ModelDescriptor) {
        guard !descriptor.isCloud else { return }
        residentLocalEngines.removeAll { $0 == descriptor.id }
        residentLocalEngines.append(descriptor.id)
        while residentLocalEngines.count > Self.maxResidentLocalEngines {
            let evicted = residentLocalEngines.removeFirst()
            engines[evicted] = nil
            AppLog.engine.info("Released cached engine \(evicted, privacy: .public) to free its model")
        }
    }

    /// `touchResidentEngine` for the background pool: same eviction rules,
    /// its own budget, so a background load never pushes out a dictation model.
    private func touchResidentBackgroundEngine(_ descriptor: ModelDescriptor) {
        guard !descriptor.isCloud else { return }
        residentBackgroundLocalEngines.removeAll { $0 == descriptor.id }
        residentBackgroundLocalEngines.append(descriptor.id)
        while residentBackgroundLocalEngines.count > Self.maxResidentBackgroundLocalEngines {
            let evicted = residentBackgroundLocalEngines.removeFirst()
            backgroundEngines[evicted] = nil
            AppLog.engine.info("Released background engine \(evicted, privacy: .public) to free its model")
        }
    }

    private func makeEngine(for descriptor: ModelDescriptor) -> TranscriptionEngine {
        switch descriptor.backend {
        case .whisperKit:
            #if arch(x86_64)
            // Neither CoreML engine holds up in the Intel slice; its local
            // models run on transcribe.cpp, keyed by catalog id
            // (`TranscribeCppModel`).
            return TranscribeCppEngine(modelId: descriptor.id)
            #else
            return WhisperKitEngine(modelId: descriptor.backendModelId)
            #endif
        case .fluidAudio:
            #if arch(x86_64)
            return TranscribeCppEngine(modelId: descriptor.id)
            #else
            return FluidAudioEngine(modelId: descriptor.backendModelId)
            #endif
        case .openAI:
            return OpenAITranscriptionEngine(
                modelId: descriptor.backendModelId,
                closedReason: ClosingModelCopy.refusal(of: descriptor)
            )
        case .openAIRealtime:
            return OpenAIRealtimeEngine(
                modelId: descriptor.backendModelId,
                closedReason: ClosingModelCopy.refusal(of: descriptor)
            )
        case .elevenLabs:
            return ElevenLabsRealtimeEngine(modelId: descriptor.backendModelId)
        case .elevenLabsBatch:
            return ElevenLabsTranscriptionEngine(modelId: descriptor.backendModelId)
        case .groq:
            return OpenAITranscriptionEngine(modelId: descriptor.backendModelId, service: .groq)
        }
    }

    private func nextPreparationGeneration(for id: String) -> UInt64 {
        let next = (preparationGenerations[id] ?? 0) + 1
        preparationGenerations[id] = next
        return next
    }

    private func isCurrentPreparation(id: String, generation: UInt64) -> Bool {
        preparationGenerations[id] == generation
    }
}
