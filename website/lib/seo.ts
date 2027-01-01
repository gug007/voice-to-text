import {
  APP_LABELS,
  APP_REQUIREMENTS,
  BUILT_IN_ACTIONS,
  CLOUD_PROVIDERS,
  CLOUD_PROVIDERS_AND,
  CLOUD_PROVIDERS_OR,
  IPHONE_APP,
  LOCAL_MODEL_COUNT,
  INTEL_LOCAL_MODEL_COUNT,
  MODEL_COUNT,
  cheapestCloudModel,
  cloudModels,
  defaultModel,
  formatPrice,
  liveTextModelNames,
  localModels,
  modelById,
  SPEAKER_MODEL,
} from "./app-facts";
import {
  APP_STORE_URL,
  AUTHOR_URL,
  DMG_URL,
  GUIDE_URL,
  REPO_URL,
  SITE_URL,
} from "./constants";
import { DEMO_ISO_DURATION, DEMO_TAKE, DEMO_VIDEO_DESCRIPTION, DEMO_VIDEO_NAME } from "./demo-take";
import { page } from "./pages";
import {
  HOME_PAGE_ID,
  IPHONE_APP_ID,
  PERSON_ID,
  SOFTWARE_ID,
  VIDEO_ID,
  WEBSITE_ID,
  type FaqEntry,
} from "./seo-ids";

// lib/seo.ts is the home page's structured data. The shared @ids and the other
// pages' JSON-LD live in their own modules and are re-exported here, so
// existing `@/lib/seo` imports keep working.
export * from "./seo-ids";
export * from "./seo-meeting";
export * from "./seo-guide";

export const HOME_TITLE = "VoiceToText: Free Voice to Text for Mac, Offline, No Account";
export const HOME_DESCRIPTION =
  "Free voice to text for Mac. Press Option+Space to dictate into any app, or record meetings and transcribe them. Works offline by default, no account.";
export const HOME_TWITTER_DESCRIPTION =
  "Dictate into any Mac app with Option+Space, or record calls and get a transcript. Free, works offline by default, no account, source on GitHub.";

const NUMBER_WORDS = [
  "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten",
  "Eleven", "Twelve", "Thirteen", "Fourteen", "Fifteen", "Sixteen", "Seventeen", "Eighteen", "Nineteen", "Twenty",
];

/** "Six", "Eleven" — a sentence should not open on a digit. */
export function countWord(n: number): string {
  return NUMBER_WORDS[n] ?? String(n);
}

const LOCAL = localModels();
const CLOUD = cloudModels();
const DEFAULT_MODEL = defaultModel();
const joinList = (xs: readonly string[]) =>
  new Intl.ListFormat("en", { style: "long", type: "conjunction" }).format(xs);
const lower = (n: number) => countWord(n).toLowerCase();
const CLOUD_BY_PROVIDER = CLOUD_PROVIDERS.map(
  (p) => `${p} ${joinList(CLOUD.filter((m) => m.provider === p).map((m) => m.name))}`,
);
const CHEAPEST_CLOUD = cheapestCloudModel();
const GPT_TRANSCRIBE = modelById("openai-gpt-transcribe")!;
const SCRIBE_LIVE = modelById("elevenlabs-scribe-v3-live")!;
const GROQ_COUNT = CLOUD.filter((m) => m.provider === "Groq").length;
// GPT Realtime Whisper is live but only shows its text when you stop.
const LIVE_WORDS = liveTextModelNames("word by word");
const LIVE_PHRASES = liveTextModelNames("phrase by phrase");

const FREE_OFFER = {
  "@type": "Offer",
  price: 0,
  priceCurrency: "USD",
  availability: "https://schema.org/InStock",
} as const;

// This describes the product entity. Do not add aggregateRating/review until
// a genuine review is visible on the page and can be represented faithfully.
export const softwareApplicationJsonLd = {
  "@context": "https://schema.org",
  "@type": "SoftwareApplication",
  "@id": SOFTWARE_ID,
  name: "VoiceToText",
  alternateName: "VoiceToText for Mac",
  description: `Free, open-source voice to text and speech to text app for Mac. Press Option+Space in any app, speak, check the text, and it is pasted at your cursor. Record meetings and calls (microphone plus system audio) or import an audio or video file, and keep every transcript in a searchable local history. Transcription runs on your Mac with ${lower(LOCAL.length)} local models after a one-time download, or with ${lower(CLOUD.length)} optional ${CLOUD_PROVIDERS_AND} cloud models under your own API key. Optional AI actions, summaries, and action items use your own OpenAI key.`,
  keywords:
    "voice to text mac, speech to text mac, mac dictation, dictation app for mac, offline speech recognition mac, free voice to text, meeting transcription mac, whisper mac app",
  url: `${SITE_URL}/`,
  sameAs: REPO_URL,
  downloadUrl: DMG_URL,
  installUrl: DMG_URL,
  softwareHelp: { "@id": `${GUIDE_URL}#webpage` },
  applicationCategory: "UtilitiesApplication",
  applicationSubCategory: "Speech to Text",
  operatingSystem: APP_REQUIREMENTS.os,
  processorRequirements: APP_REQUIREMENTS.processor,
  offers: FREE_OFFER,
  isAccessibleForFree: true,
  author: {
    "@id": PERSON_ID,
  },
  mainEntityOfPage: { "@id": HOME_PAGE_ID },
  image: `${SITE_URL}/opengraph-image`,
  featureList: [
    "Dictate into any Mac app with a global shortcut (Option+Space by default): press to toggle or hold to record, and rebind it to any key with a modifier, a lone F1–F20 key, or Right Control on its own",
    "Dictation HUD with a live level meter and a timer; Esc cancels",
    "Review before pasting, on by default: edit the transcript, then press Return or the shortcut again to paste, or turn review off to paste right away",
    "Resume with Command-R to record another take at the caret",
    "Text is pasted at the cursor with a standard Command-V, and your previous clipboard is put back",
    "Speech to text on your Mac after a one-time model download; with a local model, audio never leaves the Mac, and transcription works with the network off",
    `${MODEL_COUNT} transcription models: ${lower(LOCAL_MODEL_COUNT)} local (${lower(INTEL_LOCAL_MODEL_COUNT)} on an Intel Mac) and ${lower(CLOUD.length)} optional cloud models`,
    `Local models: ${DEFAULT_MODEL.name} (the default, ${DEFAULT_MODEL.languagesInApp}) and ${joinList(LOCAL.filter((m) => !m.isDefault).map((m) => (m.intelOnly ? `${m.name} (Intel Macs only)` : m.name)))}`,
    `${countWord(CLOUD.length)} optional cloud models with your own API key: ${CLOUD_BY_PROVIDER.join("; ")}`,
    `Live text while you speak in the Large recording HUD with streaming cloud models: word by word with ${joinList(LIVE_WORDS)}, phrase by phrase with ${joinList(LIVE_PHRASES)}`,
    "Models pane with a 1–10 quality score based on published word error rates, and the per-hour list price of each cloud model",
    `Optional AI actions in the review panel, off by default: ${BUILT_IN_ACTIONS.join(", ")}, and your own custom actions, run with Command-1 to Command-9 on your own OpenAI key`,
    "Record conversations and meetings from any app: your microphone plus system audio via ScreenCaptureKit, with no bot joining the call; start from the app, the menu bar, or an optional conversation shortcut",
    "Transcribe an audio or video file (MP3, M4A, WAV, AIFF, MP4, MOV, and other formats macOS can read) — on-device by default",
    `Speaker labels (Speaker 1, Speaker 2, …) for conversations and files with the optional cloud model ${SPEAKER_MODEL.name} on your own ElevenLabs key, with names you can assign to each speaker`,
    "AI summaries, action-item checklists, and custom-prompt results for any recording, using your own OpenAI key",
    "Local history of every conversation and your latest 200 dictations with their audio, up to 1,000 older dictations as text, with search across transcripts, summaries, action items, and speaker names, plus favorites, playback, copy, export as Markdown, plain text or audio, and undoable deletes",
    "Regenerate the transcript of any recording that still has its audio with a different model and keep every version side by side",
    "Conversation recordings interrupted by a crash or power loss are recovered into History on next launch",
    "Menu bar item with dictation and conversation controls, and an optional menu-bar-only mode",
    "Automate dictation from Raycast, Shortcuts, or scripts with the voicetotext:// URL scheme (toggle, start, stop, cancel)",
    "Checks GitHub Releases for updates and installs them when you confirm",
    "Native SwiftUI app — no Electron",
  ],
} as const;

// The companion iPhone app, as its own entity: a different platform, install
// URL and feature set from the Mac app above.
export const iphoneAppJsonLd = {
  "@context": "https://schema.org",
  "@type": "MobileApplication",
  "@id": IPHONE_APP_ID,
  name: IPHONE_APP.storeName,
  alternateName: "VoiceToText for iPhone",
  description: "Free iPhone app that records or imports audio and transcribes it offline on the phone, and doubles as a remote for VoiceToText on a Mac.",
  url: `${SITE_URL}/iphone`,
  sameAs: APP_STORE_URL,
  installUrl: APP_STORE_URL,
  applicationCategory: "UtilitiesApplication",
  applicationSubCategory: "Speech to Text",
  operatingSystem: IPHONE_APP.os,
  offers: FREE_OFFER,
  isAccessibleForFree: true,
  author: { "@id": PERSON_ID },
  featureList: [
    "Record with the iPhone microphone, or import an audio or video file",
    `On-device transcription with ${IPHONE_APP.model} in ${IPHONE_APP.languages}; offline after a one-time download of about ${IPHONE_APP.approxDownloadMB} MB`,
    "Search across transcripts",
    `Playback at ${IPHONE_APP.playbackRange} with a scrubbable waveform`,
    "Share a transcript or its audio",
    "Stop & Save keeps a recording to transcribe later",
    "Optional Summary and Action Items with your own OpenAI key; only transcript text is sent",
    "Control VoiceToText for Mac over your own Tailscale account: start and stop recordings, read and play conversations, listen live",
  ],
} as const;

export const websiteJsonLd = {
  "@context": "https://schema.org",
  "@type": "WebSite",
  "@id": WEBSITE_ID,
  name: "VoiceToText",
  alternateName: "voicetotext.cc",
  url: `${SITE_URL}/`,
  inLanguage: "en",
  publisher: { "@id": PERSON_ID },
  about: { "@id": SOFTWARE_ID },
} as const;

export const homePageJsonLd = {
  "@context": "https://schema.org",
  "@type": "WebPage",
  "@id": HOME_PAGE_ID,
  url: `${SITE_URL}/`,
  name: HOME_TITLE,
  description: HOME_DESCRIPTION,
  datePublished: page("/").published,
  dateModified: page("/").modified,
  isPartOf: { "@id": WEBSITE_ID },
  mainEntity: { "@id": SOFTWARE_ID },
  primaryImageOfPage: {
    "@type": "ImageObject",
    url: `${SITE_URL}/opengraph-image`,
    width: 1200,
    height: 630,
  },
  video: { "@id": VIDEO_ID },
  inLanguage: "en",
} as const;

export const videoObjectJsonLd = {
  "@context": "https://schema.org",
  "@type": "VideoObject",
  "@id": VIDEO_ID,
  name: DEMO_VIDEO_NAME,
  description: DEMO_VIDEO_DESCRIPTION,
  thumbnailUrl: `${SITE_URL}${DEMO_TAKE.poster.jpg}`,
  uploadDate: DEMO_TAKE.uploadDate,
  duration: DEMO_ISO_DURATION,
  contentUrl: `${SITE_URL}${DEMO_TAKE.src}`,
  transcript: DEMO_TAKE.spoken,
  url: `${SITE_URL}/#demo`,
  inLanguage: "en",
  isFamilyFriendly: true,
  about: { "@id": SOFTWARE_ID },
  creator: { "@id": PERSON_ID },
  mainEntityOfPage: { "@id": HOME_PAGE_ID },
} as const;

// The home FAQ's single source: components/sections/faq.tsx renders these
// entries as-is and faqPageJsonLd below serialises the same array, so the
// visible answers and the FAQPage JSON-LD cannot drift apart. `link` is shown
// on a line of its own under the answer and stays out of the JSON-LD.
export const faqEntries: FaqEntry[] = [
  {
    question: "Is VoiceToText free?",
    answer:
      `Yes. VoiceToText has no paid tier, no account, and no in-app purchases, and its source is available on GitHub. The optional cloud models and AI features bill your own ${CLOUD_PROVIDERS_OR} account at the provider's prices.`,
    link: { label: "See what’s free and what can cost money", href: "/free-meeting-recorder-mac" },
  },
  {
    question: "Does it work offline? Is my voice data sent anywhere?",
    answer:
      `Yes, with a local model, Parakeet (the default) or Whisper: after a one-time download it works with the network off, and your audio is transcribed on your Mac and never leaves it. Apart from model downloads and an update check, nothing leaves your Mac unless you opt in: a cloud model sends audio directly to ${CLOUD_PROVIDERS_OR} under your own API key, and AI actions, summaries, and action items send the transcript text to OpenAI. VoiceToText has no servers of its own, so it never receives your audio or your text.`,
    link: { label: "See what stays on your Mac", href: "/offline-speech-to-text-mac" },
  },
  {
    question: "How do I use voice to text on my Mac?",
    answer:
      "Install from the DMG and allow Microphone and Accessibility. Then press Option+Space in any app, speak, and press it again. The transcript opens in a small review panel: press Return, or the shortcut again, to paste it at your cursor, or Esc to discard it. You can turn review off to paste right away, or switch the shortcut to hold-to-record. It works the same on any MacBook Air, MacBook Pro, iMac, Mac mini, or Mac Studio running macOS 15 or later.",
    link: { label: "Read the Mac setup guide", href: "/how-to-use-voice-to-text-on-mac" },
  },
  {
    question: "What apps does VoiceToText work in?",
    answer:
      "Any app where Command-V pastes text: Notes, Notion, Obsidian, Google Docs, Word, Slack, Messages, Mail, Gmail, Outlook, WhatsApp, Discord, browser address bars, ChatGPT, Claude, Cursor, and Terminal. VoiceToText puts the transcript on the clipboard, sends a standard Command-V, and then puts your previous clipboard back, so there is no per-app setup. A field that blocks pasting won't receive the text.",
    link: { label: "See how it works in coding tools", href: "/voice-to-text-for-coding" },
  },
  {
    question: "Why does it need Accessibility permission?",
    answer:
      "macOS asks for Accessibility whenever one app sends keystrokes to another. VoiceToText uses it to paste with Command-V, to run the global shortcut, and to catch Esc so you can cancel, so recording won't start without it. It does not log your typing, read your screen, or read other apps' content. A Right Control shortcut also needs Input Monitoring, and recording calls needs Screen Recording to capture the other participants' audio (the screen itself only if you choose Screen + Audio).",
    link: { label: "See what each permission is for", href: "/how-to-use-voice-to-text-on-mac#permissions" },
  },
  {
    question: "What are the system requirements?",
    answer:
      `macOS 15.0 or later on an Apple Silicon or Intel Mac; the app is a universal build. Local models run much faster on Apple Silicon; on an Intel Mac they run through transcribe.cpp and take noticeably longer, so Groq's hosted Whisper models are a fast cloud option there. The default local model is a one-time download of about ${DEFAULT_MODEL.approxDownloadMB} MB; cloud models need an internet connection and your own API key.`,
  },
  {
    question: "How accurate is it? Which models does it use?",
    answer:
      `You choose from ${MODEL_COUNT} models: ${lower(LOCAL_MODEL_COUNT)} on your Mac (${lower(INTEL_LOCAL_MODEL_COUNT)} on an Intel one) and ${lower(CLOUD.length)} in the cloud. Parakeet TDT v3 is the recommended default: fast, on-device, and 25 European languages. For other languages, Whisper Large v3 Turbo is the strongest local choice; Small, Base, and Tiny trade accuracy for size, and Intel Macs also have Whisper Large v3, the most accurate local model and the slowest. With your own API key, ElevenLabs ${SPEAKER_MODEL.name} has the highest score of all, followed by ${SCRIBE_LIVE.name}, which shows your words as you speak, and OpenAI's ${GPT_TRANSCRIBE.name}. Groq's hosted ${CHEAPEST_CLOUD.name} is the cheapest at ${formatPrice(CHEAPEST_CLOUD).replace("/hr", " per hour")}. The Models pane shows a 1–10 quality score for each, based on published word error rates rather than our own tests, so try two or three on your own voice.`,
    link: { label: "Compare Parakeet and Whisper", href: "/whisper-vs-parakeet-mac" },
  },
  {
    question: "Which languages does it support?",
    answer:
      `It depends on the model. Parakeet TDT v3, the default, covers 25 European languages. The local Whisper models cover 99. Or use a cloud model with your own key: OpenAI's models cover 99 or more languages, Groq's ${lower(GROQ_COUNT)} Whisper models 99, and ElevenLabs' Scribe models more than 90. Every model detects the language for you. If short dictations come back in the wrong one, choose yours in ${APP_LABELS.languageSetting}. Whisper and most cloud models use that setting; Parakeet and Scribe v2 Realtime always detect the language themselves.`,
    link: { label: "Choose a model for your language", href: "/how-to-use-voice-to-text-on-mac#models-and-languages" },
  },
  {
    question: "Can it record meetings and write summaries or action items?",
    answer:
      `Yes. Conversations records your microphone and the call's system audio from any app, such as Zoom, Meet, Teams, or FaceTime, with no bot joining, and transcribes it when you stop, on your Mac by default. You can also drop in an audio or video file. With your own OpenAI key, any recording can get a summary, an action-item checklist, or the result of your own prompt; that sends the transcript text to OpenAI. Speaker labels need the cloud model ${SPEAKER_MODEL.name} and your ElevenLabs key: choose it for Conversations, or transcribe a saved recording again with it.`,
    link: { label: "See how meeting recording works", href: "/meeting-recording" },
  },
  {
    question: "Is there an iPhone app?",
    answer:
      `Yes. Voice to Text for iPhone is free on the App Store and needs ${IPHONE_APP.os}. It records with the iPhone's microphone or imports an audio or video file, and transcribes on the phone with ${IPHONE_APP.model} after a one-time download of about ${IPHONE_APP.approxDownloadMB} MB, so the audio stays on the iPhone. With your own OpenAI key it adds a summary and action items. It can also start and stop recordings on your Mac, play the Mac's conversations, and listen live while the Mac records, over your own Tailscale account. It doesn't dictate into other iPhone apps: Option+Space dictation is Mac-only. There is no iPad, Android or Windows version.`,
    link: { label: "See the iPhone app", href: "/iphone" },
  },
  {
    question: "Do you collect any usage data or telemetry?",
    answer:
      "No. The app has no analytics, no accounts, and no servers of its own. Without API keys, and with Control from iPhone off (the default), its only connections are to Hugging Face, for model downloads, and an update check against GitHub Releases at launch and once a day. Adding a key sends a one-time verification request to that provider; after that, a cloud model sends audio, and AI actions, summaries or Ask History send transcript text, directly from your Mac to the provider. The source is on GitHub if you want to check, or watch the traffic with a tool like Little Snitch. This website uses Google Analytics to count visits; the app contains no analytics code.",
    link: { label: "Read the privacy policy", href: "/privacy" },
  },
];

export const faqPageJsonLd = {
  "@context": "https://schema.org",
  "@type": "FAQPage",
  "@id": `${SITE_URL}/#faq-page`,
  url: `${SITE_URL}/#faq`,
  isPartOf: { "@id": HOME_PAGE_ID },
  mainEntity: faqEntries.map(({ question, answer }) => ({
    "@type": "Question",
    name: question,
    acceptedAnswer: { "@type": "Answer", text: answer },
  })),
} as const;

export const personJsonLd = {
  "@context": "https://schema.org",
  "@type": "Person",
  "@id": PERSON_ID,
  name: "Gurgen Abagyan",
  url: AUTHOR_URL,
  sameAs: [AUTHOR_URL],
} as const;

export const themeInitScript = `(function () {
  if (/iPhone/.test(navigator.userAgent)) {
    document.documentElement.setAttribute('data-device', 'iphone');
  }
  try {
    var t = localStorage.getItem('vtt-theme');
    if (t === 'light' || t === 'dark') {
      document.documentElement.setAttribute('data-theme', t);
    }
  } catch (e) {}
})();`;
