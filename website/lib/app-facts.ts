// Product facts the site repeats in several places — the home Models section,
// /whisper-vs-parakeet-mac, llms.txt and the README. Each value was checked
// against the app source for the release named in CATALOG_SNAPSHOT:
//   VoiceToText/Engine/ModelRegistry.swift      catalog order, prices, WER, sizes, languages
//   VoiceToText/Engine/ModelQualityScore.swift  the 1–10 quality formula
//   VoiceToText/Settings/ModelsSettingsView.swift  chips and the LIVE badge
//   VoiceToText/Actions/DictationAction.swift   built-in AI actions
//   VoiceToText/Engine/WhisperKitEngine.swift   Whisper model loading (offline once installed)
//   VoiceToText/Engine/OpenAIRealtimeEngine.swift, ElevenLabsRealtimeEngine.swift  live text
//   VoiceToText/Engine/CloudProvider.swift      the cloud providers, in the app's order
//   VoiceToText/Settings/MicrophoneCard.swift   the microphone picker (Settings → General)
//   VoiceToText/UI/HUDLayout.swift, Settings/HUDSizeCard.swift  HUD sizes and where live text shows
// Two claims live outside this repo's copy and must be re-read with it: the
// macOS microphone prompt (INFOPLIST_KEY_NSMicrophoneUsageDescription in
// project.pbxproj) and the GitHub repository description. Neither may promise
// audio stays on the Mac — cloud models send it to their provider.
// When the app's catalog changes, update this file and bump CATALOG_SNAPSHOT.

/** The release whose source the facts below were checked against. */
export const APP_VERSION = "v0.3.26";
export const CATALOG_SNAPSHOT = `December 2026 · VoiceToText ${APP_VERSION}`;

export const APP_REQUIREMENTS = {
  minMacOS: "15.0",
  os: "macOS 15.0 or later",
  processor: "Apple Silicon or Intel",
  /** Universal binary. Local models run much slower on Intel than on Apple Silicon. */
  architecture: "arm64, x86_64",
  short: "macOS 15.0+ · Apple Silicon or Intel",
} as const;

/** The line under a download button. */
export const APP_NEEDS = `Needs ${APP_REQUIREMENTS.os}, on ${APP_REQUIREMENTS.processor}.`;

/** The cloud providers in CloudProvider.swift's order. Each bills the user's own API key. */
export const CLOUD_PROVIDERS = ["OpenAI", "ElevenLabs", "Groq"] as const;
export type CloudProviderName = (typeof CLOUD_PROVIDERS)[number];
export type ModelProvider = "On this Mac" | CloudProviderName;
export type WerBenchmark = "Artificial Analysis AA-WER" | "Open ASR Leaderboard";
export type ModelChip = "Recommended" | "Most accurate";
export type LiveTextCadence = "word by word" | "phrase by phrase";

export type WerFigure = {
  benchmark: WerBenchmark;
  /** Word error rate in percent; lower is better. */
  percent: number;
  /** Carried over from a sibling model rather than measured on this one. */
  estimate: boolean;
  note?: string;
};

export type ModelFact = {
  /** The app's catalog id. */
  id: string;
  /** Name as the Models pane shows it, without the "(Provider)" suffix. */
  name: string;
  provider: ModelProvider;
  isLocal: boolean;
  /** The dictation model on a fresh install. */
  isDefault: boolean;
  /**
   * Offered on Intel Macs only. On Apple Silicon the app's "Whisper Large v3" was Turbo under another
   * name, and v0.3.26 took it off the list there (MergedModels.swift). Left out of the counts below.
   */
  intelOnly?: boolean;
  /** Shows the LIVE badge: a streaming model, dictation only. */
  live: boolean;
  /**
   * Words appear while you speak, in the Large HUD only (Small and Medium never
   * show live text). False for GPT Realtime Whisper, which commits when you stop.
   */
  showsLiveText: boolean;
  /**
   * How live text arrives, for models with `showsLiveText`. ElevenLabs streams
   * partial words; OpenAI's server-VAD models transcribe each phrase after a
   * short pause (silence_duration_ms 500 in OpenAIRealtimeEngine.swift).
   */
  liveTextCadence?: LiveTextCadence;
  /**
   * Loads and runs with the network off once downloaded. True for every local
   * model: an installed model loads from disk, and Hugging Face is contacted
   * only to download one. Always false for cloud models.
   */
  worksOffline: boolean;
  /** Can transcribe Conversations recordings and imported files (live models are excluded there). */
  conversations: boolean;
  /** Labels speakers (Speaker 1, Speaker 2…). */
  diarize: boolean;
  /**
   * What the model covers inside VoiceToText. Every model detects the spoken
   * language itself, and some can be set to one (APP_LABELS.languageSetting).
   * Left to detect, local Whisper does it once per recording (per 10-minute
   * part of a longer one), from the first speech, and keeps it for the whole
   * recording.
   */
  languagesInApp: string;
  /** Provider list price per hour of audio, billed to the user's own key. 0 for local models. */
  pricePerHourUSD: number;
  /** A billing caveat the price alone hides (Groq bills at least 10 s per request). */
  priceNote?: string;
  /** The 1–10 Quality score the Models pane prints. */
  quality: number;
  /** The pane prefixes the score with "≈": it rests on indirect evidence. */
  qualityApprox: boolean;
  wer: WerFigure[];
  /**
   * Catalog download estimate in MB (local only), on Apple Silicon; for an `intelOnly` model, on Intel
   * (Engine/Intel/TranscribeCppModel.swift). Real on-disk size can be larger.
   */
  approxDownloadMB?: number;
  /** The site's own tag for the model, if any (at most one). Of these the app shows only "Recommended". */
  chip?: ModelChip;
  /** One plain-language line on when to pick it. */
  bestFor: string;
  /**
   * For the local models that are not the default: the reason to leave the
   * default for this one. It finishes the sentence "Switch to Whisper when…",
   * so it starts in lower case and has no full stop. Readers fall back to `bestFor`.
   */
  switchWhen?: string;
};

const AA = "Artificial Analysis AA-WER" as const;
const OPEN_ASR = "Open ASR Leaderboard" as const;

/**
 * Every model the app offers, in its catalog order: the local ones, then the cloud ones. Count with
 * MODEL_COUNT, which leaves out the Intel-only one. The OpenAI models closing on February 26, 2027 are left out, as the app no longer
 * offers them as new choices; the one it still offers for transcribing again is DIARIZE_MODEL below.
 */
export const MODEL_CATALOG: readonly ModelFact[] = [
  {
    id: "parakeet-tdt-v3",
    name: "Parakeet TDT v3",
    provider: "On this Mac",
    isLocal: true,
    isDefault: true,
    live: false,
    showsLiveText: false,
    worksOffline: true,
    conversations: true,
    diarize: false,
    languagesInApp: "25 European languages",
    pricePerHourUSD: 0,
    quality: 7.4,
    qualityApprox: false,
    wer: [
      { benchmark: AA, percent: 4.5, estimate: false, note: "Best-host figure (Together AI)." },
      { benchmark: OPEN_ASR, percent: 6.32, estimate: false },
    ],
    approxDownloadMB: 470,
    chip: "Recommended",
    bestFor: "Everyday dictation on your Mac, in English and 24 other European languages.",
  },
  {
    id: "whisper-large-v3-turbo",
    name: "Whisper Large v3 Turbo",
    provider: "On this Mac",
    isLocal: true,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: true,
    conversations: true,
    diarize: false,
    languagesInApp: "99 languages",
    pricePerHourUSD: 0,
    quality: 7.4,
    qualityApprox: false,
    wer: [
      { benchmark: OPEN_ASR, percent: 7.75, estimate: false },
      { benchmark: AA, percent: 4.5, estimate: false, note: "Best-host figure (Groq)." },
    ],
    approxDownloadMB: 1638,
    bestFor: "The most accurate Whisper on a Mac with Apple Silicon, in 99 languages.",
    switchWhen: "you speak a language outside Parakeet’s 25, and want few mistakes",
  },
  {
    id: "whisper-large-v3",
    name: "Whisper Large v3",
    provider: "On this Mac",
    isLocal: true,
    isDefault: false,
    intelOnly: true,
    live: false,
    showsLiveText: false,
    worksOffline: true,
    conversations: true,
    diarize: false,
    languagesInApp: "99 languages",
    pricePerHourUSD: 0,
    quality: 8.0,
    qualityApprox: false,
    wer: [
      { benchmark: OPEN_ASR, percent: 7.44, estimate: false },
      { benchmark: AA, percent: 3.9, estimate: false, note: "Best-host figure (fal.ai)." },
    ],
    approxDownloadMB: 1161,
    bestFor: "On an Intel Mac, the most accurate local model and the slowest. Apple Silicon Macs don’t have it.",
    switchWhen: "you have an Intel Mac, want the most accurate local model, and can wait for it",
  },
  {
    id: "whisper-small",
    name: "Whisper Small",
    provider: "On this Mac",
    isLocal: true,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: true,
    conversations: true,
    diarize: false,
    languagesInApp: "99 languages",
    pricePerHourUSD: 0,
    quality: 7.4,
    qualityApprox: true,
    wer: [{ benchmark: OPEN_ASR, percent: 8.59, estimate: false }],
    approxDownloadMB: 486,
    bestFor: "Whisper on a Mac short on disk space, with more mistakes.",
    switchWhen: "your Mac is short on disk space, and you accept more mistakes",
  },
  {
    id: "whisper-base",
    name: "Whisper Base",
    provider: "On this Mac",
    isLocal: true,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: true,
    conversations: true,
    diarize: false,
    languagesInApp: "99 languages",
    pricePerHourUSD: 0,
    quality: 6.6,
    qualityApprox: true,
    wer: [{ benchmark: OPEN_ASR, percent: 10.32, estimate: false }],
    approxDownloadMB: 147,
    bestFor: "Slow Macs where a small download matters more than accuracy.",
    switchWhen: "your Mac is slow, and a small download matters more than accuracy",
  },
  {
    id: "whisper-tiny",
    name: "Whisper Tiny",
    provider: "On this Mac",
    isLocal: true,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: true,
    conversations: true,
    diarize: false,
    languagesInApp: "99 languages",
    pricePerHourUSD: 0,
    quality: 5.6,
    qualityApprox: true,
    wer: [{ benchmark: OPEN_ASR, percent: 12.81, estimate: false }],
    approxDownloadMB: 77,
    bestFor: "Testing your setup. Too many mistakes for daily use.",
    switchWhen: "you’re only testing your setup; too many mistakes for daily use",
  },
  {
    id: "elevenlabs-scribe-v3-live",
    name: "Scribe v3 Live",
    provider: "ElevenLabs",
    isLocal: false,
    isDefault: false,
    live: true,
    showsLiveText: true,
    liveTextCadence: "word by word",
    worksOffline: false,
    conversations: false,
    diarize: false,
    languagesInApp: "90+ languages",
    pricePerHourUSD: 0.22,
    quality: 9.6,
    qualityApprox: false,
    wer: [{ benchmark: AA, percent: 2.7, estimate: false, note: "AA-WER Streaming, final transcript." }],
    bestFor: "Live dictation with the fewest mistakes; with the Large HUD, text appears word by word as you speak.",
  },
  {
    id: "elevenlabs-scribe-v2-realtime",
    name: "Scribe v2 Realtime",
    provider: "ElevenLabs",
    isLocal: false,
    isDefault: false,
    live: true,
    showsLiveText: true,
    liveTextCadence: "word by word",
    worksOffline: false,
    conversations: false,
    diarize: false,
    languagesInApp: "90+ languages",
    pricePerHourUSD: 0.22,
    quality: 8.7,
    qualityApprox: false,
    wer: [{ benchmark: AA, percent: 3.3, estimate: false, note: "AA-WER Streaming, final transcript." }],
    bestFor: "The earlier version of Scribe v3 Live, at the same price; with the Large HUD, text appears word by word as you speak.",
  },
  {
    id: "elevenlabs-scribe-v3",
    name: "Scribe v3",
    provider: "ElevenLabs",
    isLocal: false,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: false,
    conversations: true,
    diarize: true,
    languagesInApp: "90+ languages",
    pricePerHourUSD: 0.2,
    quality: 10,
    qualityApprox: false,
    wer: [{ benchmark: AA, percent: 1.9, estimate: false }],
    chip: "Most accurate",
    bestFor: "The highest quality score in the catalog, and the one that labels who said what in conversations and files.",
  },
  {
    id: "openai-gpt-live-transcribe",
    name: "GPT Live Transcribe",
    provider: "OpenAI",
    isLocal: false,
    isDefault: false,
    live: true,
    showsLiveText: true,
    liveTextCadence: "phrase by phrase",
    worksOffline: false,
    conversations: false,
    diarize: false,
    languagesInApp: "99+ languages",
    pricePerHourUSD: 1.02,
    quality: 8.1,
    qualityApprox: false,
    wer: [{ benchmark: AA, percent: 3.8, estimate: false, note: "AA-WER Streaming, final transcript." }],
    bestFor: "Live dictation with OpenAI's newest streaming model; with the Large HUD, text appears phrase by phrase, after each short pause.",
  },
  {
    id: "openai-gpt-realtime-whisper",
    name: "GPT Realtime Whisper",
    provider: "OpenAI",
    isLocal: false,
    isDefault: false,
    live: true,
    showsLiveText: false,
    worksOffline: false,
    conversations: false,
    diarize: false,
    languagesInApp: "99+ languages",
    pricePerHourUSD: 1.02,
    quality: 7.2,
    qualityApprox: false,
    wer: [
      {
        benchmark: AA,
        percent: 4.7,
        estimate: false,
        note: "AA-WER Streaming, final transcript (7.2% at first partial).",
      },
    ],
    bestFor: "Low-latency OpenAI dictation; the text appears only when you stop, not while you speak.",
  },
  {
    id: "openai-gpt-transcribe",
    name: "GPT Transcribe",
    provider: "OpenAI",
    isLocal: false,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: false,
    conversations: true,
    diarize: false,
    languagesInApp: "99+ languages",
    pricePerHourUSD: 0.27,
    quality: 8.9,
    qualityApprox: false,
    wer: [{ benchmark: AA, percent: 3.2, estimate: false }],
    bestFor: "OpenAI’s highest quality score, for dictation, meetings and files.",
  },
  {
    id: "groq-whisper-large-v3-turbo",
    name: "Whisper Large v3 Turbo",
    provider: "Groq",
    isLocal: false,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: false,
    conversations: true,
    diarize: false,
    languagesInApp: "99 languages",
    pricePerHourUSD: 0.04,
    priceNote: "Groq bills each request as at least 10 seconds of audio.",
    quality: 7.4,
    qualityApprox: false,
    wer: [
      { benchmark: OPEN_ASR, percent: 7.75, estimate: false },
      {
        benchmark: AA,
        percent: 4.5,
        estimate: false,
        note: "Measured on Groq — Artificial Analysis's best host for this model.",
      },
    ],
    bestFor: "The cheapest cloud option: Whisper Large v3 Turbo on Groq's servers, fast and in 99 languages, and a quick choice on an Intel Mac.",
  },
  {
    id: "groq-whisper-large-v3",
    name: "Whisper Large v3",
    provider: "Groq",
    isLocal: false,
    isDefault: false,
    live: false,
    showsLiveText: false,
    worksOffline: false,
    conversations: true,
    diarize: false,
    languagesInApp: "99 languages",
    pricePerHourUSD: 0.111,
    priceNote: "Groq bills each request as at least 10 seconds of audio.",
    quality: 8.0,
    qualityApprox: true,
    wer: [
      { benchmark: OPEN_ASR, percent: 7.44, estimate: false },
      {
        benchmark: AA,
        percent: 3.9,
        estimate: true,
        note: "Artificial Analysis's best-host figure for these weights (fal.ai); Groq serves the same model.",
      },
    ],
    bestFor: "Full Whisper Large v3 on Groq, a little more accurate than Turbo, without the large download or the wait on a slower Mac.",
  },
];

/**
 * The other model that labels speakers, next to SPEAKER_MODEL. The app no longer offers it as a new
 * choice for dictation or conversations, only under "Transcribe Again With…" on a saved recording
 * (ModelRegistry.swift, `isOfferedForTranscribingAgain`), so it isn't in MODEL_CATALOG. OpenAI closes it
 * on DIARIZE_MODEL_CLOSES: on that day, remove it, that constant and every sentence that uses either.
 */
export const DIARIZE_MODEL: ModelFact = {
  id: "openai-gpt-4o-transcribe-diarize",
  name: "GPT-4o Transcribe Diarize",
  provider: "OpenAI",
  isLocal: false,
  isDefault: false,
  live: false,
  showsLiveText: false,
  worksOffline: false,
  conversations: true,
  diarize: true,
  languagesInApp: "99+ languages",
  pricePerHourUSD: 0.36,
  quality: 7.9,
  qualityApprox: true,
  wer: [
    {
      benchmark: AA,
      percent: 4.0,
      estimate: true,
      note: "Not independently benchmarked; OpenAI calls it roughly comparable to GPT-4o Transcribe, whose score this is.",
    },
  ],
  bestFor: "Meetings where you need to know who said what: it labels speakers.",
};

/** The day OpenAI closes DIARIZE_MODEL. */
export const DIARIZE_MODEL_CLOSES = "February 26, 2027";

export const QUALITY_SCORE_SOURCES =
  "Quality scores (1–10) are the ones the app's Models pane shows. They are derived from third-party published word error rates — Artificial Analysis AA-WER first, the Hugging Face Open ASR Leaderboard where Artificial Analysis has no figure — on a log scale anchored so Whisper Large v3 scores 8.0. \"≈\" marks a score built from indirect evidence. VoiceToText does not run its own accuracy tests.";

export const DOWNLOAD_SIZE_NOTE =
  "Download sizes are the app's catalog estimates on an Apple Silicon Mac (for Whisper Large v3, on an Intel one); the space a model takes once installed can differ, and Intel Macs download different builds of the same models.";

/**
 * The offline note, worded once for every page that needs it in full.
 * Parakeet (FluidAudio) and Whisper (WhisperKitEngine) both load an installed
 * model from disk. Hugging Face is contacted only to download a model, or to
 * fetch files missing from an installed one (a damaged file on disk is not
 * re-checked).
 */
export const WHISPER_OFFLINE_NOTE =
  "Parakeet, the default, works with the network off after its one-time download. Whisper models do too: they transcribe on your Mac, your audio never leaves it, and an installed model loads from disk. The app contacts Hugging Face only to download a model.";

/** The six built-in AI actions in the app's order. All start switched off. */
export const BUILT_IN_ACTIONS = [
  "Clean transcript",
  "To English",
  "Improve prompt",
  "Fix grammar",
  "Summarize",
  "Essentials only",
] as const;

export type BuiltInAction = (typeof BUILT_IN_ACTIONS)[number];

/** The OpenAI model AI actions and AI insights run on, with the user's own key. */
export const AI_TEXT_MODEL = "gpt-5.5";

export type HudSize = "Small" | "Medium" | "Large";

/**
 * The dictation recording HUD's sizes, picked in Settings → General → Dictation
 * HUD (checked against v0.2.2: UI/HUDLayout.swift, UI/HUDCompactRow.swift).
 * Small and Medium are one capsule row that prints no key hints; only Large
 * shows live text. The review panel is the same at every size.
 */
export const DICTATION_HUD_SIZES: readonly { size: HudSize; isDefault: boolean; looks: string }[] = [
  {
    size: "Small",
    isDefault: true,
    looks:
      "a pill with a recording dot, a short level meter, the timer, and round ✕ (Cancel) and ✓ (Finish) buttons whose shortcuts show on hover",
  },
  {
    size: "Medium",
    isDefault: false,
    looks: "a slim bar with the dot, the level meter, the timer, and Cancel and Finish buttons whose shortcuts show on hover",
  },
  {
    size: "Large",
    isDefault: false,
    looks:
      "the full card, with a tall level meter over the timer, Cancel and Finish with their keys, and up to three lines of live text from the streaming models",
  },
];

/**
 * The conversation HUD, Conversations → Recording Options → Conversation HUD (UI/ConversationHUD.swift,
 * UI/ConversationHUDView.swift). It floats at the top centre of the screen while a
 * conversation records and closes once it is saved. Its buttons are Stop & Save and
 * Stop & Transcribe; there is no Discard on it on purpose (Discard stays in the
 * Conversations pane). Don't claim it is hidden from screen shares: the app asks
 * for that, and macOS doesn't always honour it.
 */
export const CONVERSATION_HUD_SETTINGS = ["Off", "Small", "Medium", "Large"] as const;
export const CONVERSATION_HUD_DEFAULT: (typeof CONVERSATION_HUD_SETTINGS)[number] = "Small";

export { APP_LABELS } from "./app-labels";

export const localModels = (): ModelFact[] => MODEL_CATALOG.filter((m) => m.isLocal);
export const cloudModels = (): ModelFact[] => MODEL_CATALOG.filter((m) => !m.isLocal);
export const liveModels = (): ModelFact[] => MODEL_CATALOG.filter((m) => m.live);
/** Names of the live models whose text appears at the given cadence while you speak. */
export const liveTextModelNames = (cadence: LiveTextCadence): string[] =>
  MODEL_CATALOG.filter((m) => m.live && m.showsLiveText && m.liveTextCadence === cadence).map((m) => m.name);
/** "A and B", "A, B and C". */
export function joinNames(names: readonly string[]): string {
  return names.length < 2 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
}
/** Live models that show nothing until you stop (GPT Realtime Whisper). */
export const liveOnStopModelNames = (): string[] =>
  MODEL_CATALOG.filter((m) => m.live && !m.showsLiveText).map((m) => m.name);
/** The models every Mac is offered; an Intel Mac has the `intelOnly` ones as well. */
export const MODEL_COUNT = MODEL_CATALOG.filter((m) => !m.intelOnly).length;
export const LOCAL_MODEL_COUNT = localModels().filter((m) => !m.intelOnly).length;
export const INTEL_LOCAL_MODEL_COUNT = localModels().length;
export const defaultModel = (): ModelFact => MODEL_CATALOG.find((m) => m.isDefault) ?? MODEL_CATALOG[0];
export const modelById = (id: string): ModelFact | undefined => MODEL_CATALOG.find((m) => m.id === id);

/**
 * The model that labels speakers, in conversations and files. Choose it for Conversations, or transcribe a
 * saved recording again with it; it is used only where it was picked (`standsInForLive` in ModelRegistry.swift).
 */
export const SPEAKER_MODEL: ModelFact = modelById("elevenlabs-scribe-v3")!;

/** What the default model, Parakeet TDT v3, transcribes (`languageCodes` in ModelRegistry.swift). */
export const PARAKEET_LANGUAGES = [
  "Bulgarian", "Croatian", "Czech", "Danish", "Dutch", "English", "Estonian", "Finnish", "French", "German",
  "Greek", "Hungarian", "Italian", "Latvian", "Lithuanian", "Maltese", "Polish", "Portuguese", "Romanian",
  "Russian", "Slovak", "Slovenian", "Spanish", "Swedish", "Ukrainian",
] as const;

/** The iPhone app (Mobile/), checked against project.yml, Model/Transcriber.swift,
 *  Model/RecordingPlayer.swift, Views/SettingsView.swift and its App Store
 *  listing. It runs the catalog's Parakeet model (same id) and nothing else: no
 *  Whisper, no cloud models, no speaker labels, and no keyboard for dictating
 *  into other apps. */
const IPHONE_MODEL = modelById("parakeet-tdt-v3")!;
const MIN_IOS = "18.0";
export const IPHONE_APP = {
  storeName: "Voice to Text: Offline AI",
  minIOS: MIN_IOS,
  os: `iOS ${MIN_IOS} or later`,
  short: `iOS ${MIN_IOS}+ · iPhone`,
  model: IPHONE_MODEL.name,
  languages: IPHONE_MODEL.languagesInApp,
  approxDownloadMB: IPHONE_MODEL.approxDownloadMB!,
  playbackRange: "0.5× to 5×",
  /** First Mac release with Settings → iPhone (the Tailscale remote). */
  macRemoteMinVersion: "v0.3.14",
} as const;
/** "A, B or C". */
export function joinNamesOr(names: readonly string[]): string {
  return names.length < 2 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} or ${names[names.length - 1]}`;
}
/** "OpenAI, ElevenLabs or Groq": where a cloud model may send audio. */
export const CLOUD_PROVIDERS_OR = joinNamesOr(CLOUD_PROVIDERS);
/** "OpenAI, ElevenLabs and Groq". */
export const CLOUD_PROVIDERS_AND = joinNames(CLOUD_PROVIDERS);
export const cloudModelsBy = (provider: CloudProviderName): ModelFact[] =>
  MODEL_CATALOG.filter((m) => m.provider === provider);
const byPrice = (a: ModelFact, b: ModelFact) => a.pricePerHourUSD - b.pricePerHourUSD;
/** The cloud model with the lowest list price per hour. */
export const cheapestCloudModel = (): ModelFact => [...cloudModels()].sort(byPrice)[0];
/** The cloud model with the highest list price per hour. */
export const priciestCloudModel = (): ModelFact => [...cloudModels()].sort(byPrice).at(-1)!;

/**
 * The microphone picker, Settings → General → Microphone (Settings/MicrophoneCard.swift,
 * shipped in v0.3.4). "System default" follows macOS; a chosen microphone is used for
 * dictation and conversations from the next recording. An unplugged chosen microphone
 * stays selected, and recording falls back to the system default until it is back
 * (Audio/InputDeviceCatalog.swift).
 */
export const MICROPHONE_SETTING =
  "Settings → General → Microphone picks the input for dictation and conversations: the macOS system default, or a specific microphone. A change applies from the next recording. If the chosen microphone is unplugged, it stays selected and the app records from the system default until it is back.";

/** "Free" for local models, otherwise "$0.27/hr" as the Models pane prints it. */
export function formatPrice(model: Pick<ModelFact, "pricePerHourUSD">): string {
  return model.pricePerHourUSD === 0 ? "Free" : `$${model.pricePerHourUSD.toFixed(2)}/hr`;
}

/** "8.9" or "≈7.4", as the Models pane prints the score; a full score is "10". */
export function formatQuality(model: Pick<ModelFact, "quality" | "qualityApprox">): string {
  return `${model.qualityApprox ? "≈" : ""}${scoreDigits(model.quality)}`;
}

/** The same for a screen reader, which often skips "≈": "about 7.4". */
export function spokenQuality(model: Pick<ModelFact, "quality" | "qualityApprox">): string {
  return `${model.qualityApprox ? "about " : ""}${scoreDigits(model.quality)}`;
}

const scoreDigits = (score: number) => (score === 10 ? "10" : score.toFixed(1));

/** "~470 MB" or "~1.64 GB", the catalog estimate as the Models pane prints it; undefined for cloud models. */
export function formatDownloadSize(model: Pick<ModelFact, "approxDownloadMB">): string | undefined {
  const mb = model.approxDownloadMB;
  if (mb === undefined) return undefined;
  return mb >= 1000 ? `~${(mb / 1000).toFixed(2)} GB` : `~${mb} MB`;
}
