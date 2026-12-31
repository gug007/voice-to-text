import Link from "next/link";

import {
  AI_TEXT_MODEL,
  APP_LABELS,
  APP_REQUIREMENTS,
  defaultModel,
  formatPrice,
  localModels,
  modelById,
  type ModelFact,
} from "@/lib/app-facts";
import { countWord } from "@/lib/seo";
import {
  CONVERSATION_CLOUD_BY_PRICE,
  CONVERSATION_PROVIDERS_OR,
  DIARIZE_MODEL,
  LOCAL_WHISPER_LANGUAGES,
  LOCAL_WHISPER_MODELS,
  pricePerHour,
  RECORDING_MB_PER_HOUR,
  REGENERATE_MODEL_COUNT,
} from "@/lib/seo-meeting";

import type { SeoLandingConfig } from "./seo-landing";

// /transcription-app-mac. Every VoiceToText claim was checked against the app
// source on 2026-11-29 (v0.3.17), and the audio tracks and export again on 2026-12-30 (v0.3.25):
//   Meetings/MediaFileImport.swift     Transcribe File… panel, one file, audio/movie content types
//   Audio/AudioFileExtractor.swift     audio tracks mixed (only the first if they differ in language,
//                                      Audio/AudioTrackMix.swift) → 16 kHz mono WAV, streamed to disk
//   Meetings/MeetingController.swift   importMedia: under 1 s rejected, Remove silence, kept on failure
//   Settings/MeetingSettingsView.swift drag and drop (one at a time), Recording Options → Transcription model
//   Audio/AudioChunker.swift           over 12 min → ~10 min parts cut at a quiet moment
//   Settings/RecordingRow.swift        Copy Transcript, Transcribe Again With…, Name Speakers…, AI menu
//   History/RecordingHistoryEntry.swift at most 3 custom results
//   Engine/OpenAITranscriptionEngine.swift diarize pins each speaker across a long file's parts
// Export writes Markdown, plain text or the audio. There are no timestamps, subtitles, batch import or transcript editing.

const LOCAL = localModels();
const DEFAULT_MODEL = defaultModel();
const MOST_ACCURATE_LOCAL = LOCAL.find((m) => m.chip === "Most accurate") ?? LOCAL[0];
const GPT_TRANSCRIBE = modelById("openai-gpt-transcribe")!;
const CHEAPEST_CLOUD = CONVERSATION_CLOUD_BY_PRICE[0];

/** "GPT Transcribe on OpenAI": local and Groq Whisper share names, so the provider is always said. */
const onProvider = (m: ModelFact) => `${m.name} on ${m.provider}`;

const FORMATS_OK = "MP3, M4A, WAV, AIFF, FLAC, MP4 and MOV";
const FORMATS_NO = "MKV, WebM and AVI";

export const transcriptionAppConfig: SeoLandingConfig = {
  path: "/transcription-app-mac",
  title: "Free Transcription App for Mac: Audio & Video, Offline",
  description:
    "Transcribe audio and video files on your Mac for free: MP3, M4A, WAV, MP4, MOV. On-device by default, no account, no minute cap, open source.",
  breadcrumb: "Transcription app for Mac",
  eyebrow: "File transcription guide",
  readingTime: "8 min",
  h1: "A free transcription app for Mac: drop in an audio or video file, get the text on your Mac.",
  lead:
    "VoiceToText transcribes recordings you already have, such as interviews, lectures, voice memos and videos, with a speech model that runs on your Mac. It is free and open source, needs no account, and doesn’t upload the file unless you choose a cloud model.",
  heroPoints: [
    "Free and open source (MIT)",
    "On-device by default",
    "MP3, M4A, WAV, MP4, MOV and more",
    APP_REQUIREMENTS.short,
  ],
  summaryTitle: "The short answer",
  summary: (
    <>
      Yes, VoiceToText works as a free transcription app for Mac. Open Conversations, click {APP_LABELS.transcribeFile} (or
      drag one audio or video file onto the pane), and it extracts the audio and transcribes it with{" "}
      {DEFAULT_MODEL.name} on your Mac by default, with no upload and no minute cap. Files longer than 12 minutes
      are transcribed in parts, and the transcript lands in History with a copy of the audio, ready to search,
      copy, export or transcribe again with another model. It takes one file at a time. Export saves the
      transcript as Markdown or plain text, without timestamps or subtitle files. Speaker labels and AI
      summaries are optional cloud features on your own API key.
    </>
  ),
  atAGlance: {
    title: "What it does with a file, and what it doesn’t.",
    caption: "VoiceToText’s file transcription, checked against the app’s source.",
    rowHeader: "With a file",
    columns: ["VoiceToText", "Details"],
    rows: [
      { label: "Audio files", cells: ["Yes", "MP3, M4A, WAV, AIFF, FLAC and other formats macOS reads"] },
      { label: "Video files", cells: ["Yes", "MP4, MOV and M4V; the audio track is extracted"] },
      { label: FORMATS_NO, cells: ["No", "macOS can’t read them; convert to MP4 or M4A first"] },
      { label: "Offline transcription", cells: ["Yes", `${countWord(LOCAL.length)} local models, the default included`] },
      { label: "Long recordings", cells: ["Yes", "Over 12 minutes, transcribed in parts of about 10 minutes"] },
      { label: "Speaker labels", cells: ["Cloud only", `${DIARIZE_MODEL.name}, when you transcribe a file again, until February 26, 2027`] },
      { label: "Summary and action items", cells: ["Optional", "OpenAI, on your key; sends the text, not the audio"] },
      { label: "Several files at once", cells: ["No", "One file per run"] },
      { label: "Timestamps or subtitles", cells: ["No", "No SRT or VTT; the transcript is plain text"] },
      { label: "Export to a file", cells: ["Yes", "The transcript as Markdown or plain text, or the audio"] },
    ],
  },
  sections: [
    {
      id: "how-to",
      eyebrow: "Step by step",
      title: "How to transcribe an audio or video file on a Mac.",
      intro: `VoiceToText needs ${APP_REQUIREMENTS.os} on an ${APP_REQUIREMENTS.processor} Mac. Transcribing a file uses neither the microphone nor Screen Recording.`,
      cards: [
        {
          title: "Install and let the model download",
          body: `Download VoiceToText and let it fetch ${DEFAULT_MODEL.name} (about ${DEFAULT_MODEL.approxDownloadMB} MB), the default model. After that one download it transcribes with the network off.`,
        },
        {
          title: "Pick the model for files",
          body: "In Conversations, open Recording Options and choose the Transcription model. “Same as dictation” is the default; any local or cloud model listed there also transcribes files.",
        },
        {
          title: "Add the file",
          body: `Click ${APP_LABELS.transcribeFile}, or choose ${APP_LABELS.transcribeFile} from the menu bar icon, and pick the file. You can also drag one file onto the Conversations pane.`,
        },
        {
          title: "Watch the two stages",
          body: "The card shows the file’s name, then Extracting audio… with a percentage, then Transcribing and the file’s length. A long file also shows which part it is on, then about how much time is left.",
        },
        {
          title: "Read it in History",
          body: "The transcript appears in Conversations and History. Copy Transcript puts the text on the clipboard, and you can play the audio back or show it in Finder.",
        },
        {
          title: "Try another model if needed",
          body: `${APP_LABELS.transcribeAgain} reruns the same audio with any of the ${REGENERATE_MODEL_COUNT} models that transcribe recordings. The earlier transcript is kept beside the new one so you can compare them.`,
        },
      ],
      note: (
        <>
          Turning on Remove silence in Recording Options cuts the stretches with no speech out of the saved audio
          before transcribing, which helps a recording with long pauses. It is off by default and applies to
          imported files too.
        </>
      ),
    },
    {
      id: "formats",
      eyebrow: "Supported formats",
      title: "Files macOS can read work; a few common video containers don’t.",
      paragraphs: [
        <>
          VoiceToText reads a file through Apple’s own media framework, so the rule is simple: if macOS can play
          its audio, VoiceToText can transcribe it. That covers {FORMATS_OK}, along with M4V video. {FORMATS_NO} files don’t open; convert them to MP4 or M4A first.
        </>,
        <>
          Separate microphone and computer sound tracks are both transcribed; a film with several languages uses
          only its first. A video’s picture is ignored and isn’t kept. The audio is converted to 16 kHz mono, the format the speech models expect, and saved in History at about{" "}
          {RECORDING_MB_PER_HOUR} MB per hour. Your original file is never changed or moved.
        </>,
        <>
          One file can run up to 37 hours. Decoding streams to disk, so a two-hour lecture doesn’t have to fit in
          memory, and a file needs at least one second of audio. A file with no audio track is refused with a
          message saying so.
        </>,
      ],
      note: (
        <>
          History keeps the file’s name with the transcript. Search finds it, and text exports use it, so many
          interviews stay easy to tell apart.
        </>
      ),
    },
    {
      id: "models",
      eyebrow: "Long recordings",
      title: "Choosing a model for interviews, lectures and other long files.",
      intro:
        `Every file is transcribed by the model chosen for Conversations, and you can rerun it with another one later. Each model detects the spoken language itself; for every one except Parakeet, you can set it in ${APP_LABELS.languageSetting} instead.`,
      cards: [
        {
          title: `${DEFAULT_MODEL.name}, the default`,
          body: `Runs on your Mac in ${DEFAULT_MODEL.languagesInApp}, English included. A good first choice for an interview or a lecture in one of them.`,
        },
        {
          title: "Whisper, for other languages",
          body: `${countWord(LOCAL_WHISPER_MODELS.length)} local Whisper sizes cover ${LOCAL_WHISPER_LANGUAGES}. ${MOST_ACCURATE_LOCAL.name} is the most accurate model that stays on your Mac, if you can wait a little longer. Whisper detects the language from the first speech and keeps it, once per 10-minute part of a long file.`,
        },
        {
          title: "Cloud, for hard audio or a slow Mac",
          body: `With your own key, ${CONVERSATION_PROVIDERS_OR} transcribes instead. ${onProvider(GPT_TRANSCRIBE)} has the highest quality score in the app (${formatPrice(GPT_TRANSCRIBE)}); ${onProvider(CHEAPEST_CLOUD)} is the cheapest (${formatPrice(CHEAPEST_CLOUD)}).`,
        },
        {
          title: "Speaker labels for interviews",
          body: `Only ${DIARIZE_MODEL.name} labels turns as Speaker 1, Speaker 2 and so on, at ${pricePerHour(DIARIZE_MODEL)} of audio on your OpenAI key. Pick it with ${APP_LABELS.transcribeAgain} on the saved file, until OpenAI closes it on February 26, 2027. On a long file, each speaker’s numbering carries across the parts, and Name Speakers… swaps the labels for real names. Local models don’t label speakers.`,
        },
      ],
      note: (
        <>
          On an Intel Mac, local models run much slower than on Apple Silicon. For long files there, a cloud model
          such as {onProvider(CHEAPEST_CLOUD)} is a quick choice. The{" "}
          <Link href="/whisper-vs-parakeet-mac">Whisper vs. Parakeet guide</Link> compares the local models in
          detail.
        </>
      ),
    },
    {
      id: "privacy",
      eyebrow: "Privacy",
      title: "The file is transcribed on your Mac unless you choose otherwise.",
      paragraphs: [
        <>
          With a local model, the audio never leaves your Mac, and transcription works with Wi-Fi off once the model
          has downloaded. That makes it a reasonable fit for confidential interviews or research recordings that
          shouldn’t go to a web uploader. The Transcription model row says which applies: “Transcribed on this Mac;
          audio never leaves it,” or which provider the audio is uploaded to.
        </>,
        <>
          Three things send a file’s audio or text to a cloud provider, and only when you choose them. A cloud model sends the audio, in parts of about
          10 minutes for a long file, directly to {CONVERSATION_PROVIDERS_OR} under your own API key. Summarize, Find Action Items and Ask AI…
          send the transcript text, not the audio, to OpenAI’s {AI_TEXT_MODEL} on your key; the menu labels them
          “AI · sends the transcript to OpenAI.” Ask History, which answers a question about all your recordings,
          sends the question and a few short excerpts there too.
        </>,
        <>
          VoiceToText has no account, no server of its own and no telemetry, so neither your files nor your
          transcripts reach its developer. The source is on GitHub under the MIT license if you want to check how
          files are read and stored.
        </>,
      ],
    },
    {
      id: "limits",
      eyebrow: "Honest limits",
      title: "When another app fits better.",
      intro:
        "VoiceToText is built around dictation and conversations, and file transcription shares that pipeline. If files are most of your work, check these gaps first.",
      cards: [
        {
          title: "Subtitles and timestamps",
          body: "There are no SRT or VTT files and no timestamps in the transcript. For captioning video, use an app made for subtitles.",
        },
        {
          title: "Batches and queues",
          body: "One file per run, and none while a conversation is recording. There is no queue, watched folder or bulk import.",
        },
        {
          title: "Word, PDF and editing",
          body: "Export saves Markdown, plain text or the audio. There is no DOCX or PDF, and the transcript can’t be edited in the app.",
        },
        {
          title: "Every container",
          body: `${FORMATS_NO} need converting first, since VoiceToText reads only what macOS reads.`,
        },
      ],
      note: (
        <>
          For heavy file work, a dedicated transcription app may suit you better. The{" "}
          <Link href="/macwhisper-alternative">MacWhisper alternative page</Link> compares VoiceToText with one,
          with sources for every claim about it.
        </>
      ),
    },
  ],
  faqTitle: "Transcribing files on a Mac: common questions.",
  faq: [
    {
      question: "What is a free transcription app for Mac?",
      answer: `VoiceToText is a free, open-source Mac app that transcribes audio and video files, records meetings and types dictation into any app. It has no paid tier, account or minute cap. Files are transcribed on your Mac with ${DEFAULT_MODEL.name} by default, and cloud models are optional on your own API key. It needs ${APP_REQUIREMENTS.os} on ${APP_REQUIREMENTS.processor}.`,
    },
    {
      question: "Can I transcribe audio offline on a Mac?",
      answer: `Yes. VoiceToText's ${countWord(LOCAL.length).toLowerCase()} local models, including the default ${DEFAULT_MODEL.name}, transcribe with the network off once they have downloaded, and the audio stays on your Mac. The internet is needed to download the app and models, and for any cloud model or AI feature you choose.`,
    },
    {
      question: "Which audio and video formats can it transcribe?",
      answer: `Any file macOS can read, such as ${FORMATS_OK}. ${FORMATS_NO} files don't open, so convert them to MP4 or M4A first. For a video, only the audio track is used, and History keeps the audio, not the video. The original file is left untouched.`,
    },
    {
      question: "How do I transcribe an interview recording on Mac?",
      answer: `Open Conversations in VoiceToText, click ${APP_LABELS.transcribeFile} and choose the recording, or drag it onto the pane. It is transcribed with the Conversations model, ${DEFAULT_MODEL.name} on your Mac by default. To label who said what, rerun the file with ${DIARIZE_MODEL.name} using ${APP_LABELS.transcribeAgain}, until OpenAI closes that model on February 26, 2027; it sends the audio to OpenAI at ${pricePerHour(DIARIZE_MODEL)}. Local models don't separate speakers.`,
    },
    {
      question: "Which model is best for long recordings like lectures and interviews?",
      answer: `Start with ${DEFAULT_MODEL.name}, the free default, if the language is one of its ${DEFAULT_MODEL.languagesInApp}; otherwise use a local Whisper model, which covers ${LOCAL_WHISPER_LANGUAGES}, with ${MOST_ACCURATE_LOCAL.name} the most accurate on-device choice. For difficult audio, ${onProvider(GPT_TRANSCRIBE)} has the highest quality score in the app at ${pricePerHour(GPT_TRANSCRIBE)}. Files longer than 12 minutes are transcribed in parts of about 10 minutes, cut at quiet moments.`,
    },
    {
      question: "Is there a limit on file length or minutes?",
      answer: `VoiceToText doesn't meter minutes. One file can run up to 37 hours, and needs at least one second of audio. Long files are decoded to disk and transcribed in parts. The practical limit is disk space: History keeps each file's audio at about ${RECORDING_MB_PER_HOUR} MB per hour until you delete it.`,
    },
    {
      question: "Can it make subtitles or export SRT, VTT or TXT files?",
      answer:
        "It exports text, not subtitles. Export in a recording's ⋯ menu saves the transcript as plain text (.txt) or Markdown (.md), or the audio as WAV. The Markdown file also holds the summary and action items, if you made them. Transcripts have no timestamps, so there is no SRT or VTT, and there is no DOCX or PDF either. If you need subtitle files or batch processing, a dedicated file-transcription app is a better fit.",
    },
    {
      question: "Can it summarize a transcript?",
      answer: `Yes, with your own OpenAI API key. From a recording’s ⋯ menu you can Summarize, Find Action Items, or Ask AI… with your own instruction, keeping up to three custom results. These run on OpenAI's ${AI_TEXT_MODEL} and send the transcript text, not the audio. Without a key, copy the transcript into an AI assistant you already use.`,
    },
  ],
  related: [
    {
      href: "/meeting-recording",
      title: "Record and transcribe meetings",
      description: "Record a call’s audio with your microphone, then transcribe it the same way as a file.",
    },
    {
      href: "/macwhisper-alternative",
      title: "MacWhisper alternative",
      description: "A file-transcription specialist compared with a free app built around dictation and meetings.",
    },
    {
      href: "/offline-speech-to-text-mac",
      title: "Offline speech to text on Mac",
      description: "What stays on your Mac with local models, and where the network comes in.",
    },
    {
      href: "/whisper-vs-parakeet-mac",
      title: "Whisper vs. Parakeet on Mac",
      description: "Speed, languages and accuracy of the local models, and which to pick.",
    },
  ],
  ctaTitle: "Transcribe your next recording on your Mac.",
  ctaBody:
    "Download VoiceToText, drop in a file and read the transcript in History. No account, no upload with a local model, and no minute cap.",
  analyticsPlacement: "transcription_app",
};
