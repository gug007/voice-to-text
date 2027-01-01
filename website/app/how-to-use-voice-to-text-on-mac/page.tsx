import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";

import { JsonLd } from "@/components/json-ld";
import { ScrollEffects } from "@/components/scroll-effects";
import { Footer } from "@/components/sections/footer";
import { Nav } from "@/components/sections/nav";
import { PageRail } from "@/components/page-rail";
import { StickyCta } from "@/components/sticky-cta";
import { DownloadButton } from "@/components/ui/download-button";
import { ExternalLink } from "@/components/ui/external-link";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { Icon, type IconName } from "@/components/ui/icon";
import {
  AI_TEXT_MODEL,
  APP_LABELS,
  APP_NEEDS,
  APP_REQUIREMENTS,
  BUILT_IN_ACTIONS,
  CLOUD_PROVIDERS_AND,
  CLOUD_PROVIDERS_OR,
  INTEL_LOCAL_MODEL_COUNT,
  LOCAL_MODEL_COUNT,
  MODEL_COUNT,
  cloudModels,
  defaultModel,
  formatDownloadSize,
  formatPrice,
  formatQuality,
  liveModels,
  modelById,
} from "@/lib/app-facts";
import { AUTHOR_URL, GUIDE_PATH, GUIDE_URL } from "@/lib/constants";
import { formatDisplayDate } from "@/lib/pages";
import {
  GUIDE_H1,
  GUIDE_PUBLISHED,
  GUIDE_UPDATED,
  INDEXABLE_ROBOTS,
  countWord,
  guideArticleJsonLd,
  guideBreadcrumbJsonLd,
  guideFaqEntries,
  guideFaqPageJsonLd,
  guidePageJsonLd,
  personJsonLd,
} from "@/lib/seo";

import styles from "./guide.module.css";

const TITLE = "Voice to Text on Mac: Keyboard Shortcut & How to Set It Up";
const DESCRIPTION =
  "Press the Microphone key or Fn-D to start Mac Dictation, Esc to stop. Change it in System Settings → Keyboard → Dictation. VoiceToText uses Option-Space.";

/* The built-in Dictation steps follow Apple's Mac User Guide and its Mac
   keyboard shortcuts page (https://support.apple.com/en-us/102650); re-check
   them there when macOS changes. Last checked 2026-11-13 against the macOS 27
   guide and the shortcuts page published 2026-09-14 ("Fn-D: Start or stop
   dictation"). */
const APPLE_DICTATION_GUIDE = "https://support.apple.com/guide/mac-help/use-dictation-mh40584/mac";
const APPLE_DICTATION_COMMANDS =
  "https://support.apple.com/guide/mac-help/commands-for-dictating-text-on-mac-mh40695/mac";
const APPLE_FEATURE_AVAILABILITY = "https://www.apple.com/macos/feature-availability/";

export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  alternates: { canonical: GUIDE_PATH },
  robots: INDEXABLE_ROBOTS,
  openGraph: {
    type: "article",
    url: GUIDE_URL,
    title: TITLE,
    description: DESCRIPTION,
    siteName: "VoiceToText",
    locale: "en_US",
    publishedTime: GUIDE_PUBLISHED,
    modifiedTime: GUIDE_UPDATED,
    authors: [AUTHOR_URL],
  },
  twitter: {
    card: "summary_large_image",
    title: TITLE,
    description: DESCRIPTION,
  },
};

/* Model facts come from lib/app-facts.ts, so the counts and prices here follow
   the app's catalog instead of drifting from it. */
const DEFAULT_MODEL = defaultModel();
const CLOUD = cloudModels();
const CLOUD_PRICES = CLOUD.map((m) => m.pricePerHourUSD);
const CHEAPEST_CLOUD = formatPrice({ pricePerHourUSD: Math.min(...CLOUD_PRICES) });
const PRICIEST_CLOUD = formatPrice({ pricePerHourUSD: Math.max(...CLOUD_PRICES) });
const LIVE_COUNT = liveModels().length;
const LIVE_TEXT_COUNT = liveModels().filter((m) => m.showsLiveText).length;
const LARGE_V3 = modelById("whisper-large-v3")!;
const TURBO = modelById("whisper-large-v3-turbo")!;
const SMALL = modelById("whisper-small");
const TINY = modelById("whisper-tiny");

const spell = (n: number) => countWord(n).toLowerCase();

/** A keyboard key with a spoken name, the way HotkeyCombo does it. */
function Key({ glyph, name }: { glyph: string; name: string }) {
  return (
    <>
      <span className="sr-only">{name}</span>
      <kbd className="keycap keycap--inline" aria-hidden="true">{glyph}</kbd>
    </>
  );
}

/** Keys pressed together, kept on one line, such as "fn D". */
function Keys({ children }: { children: ReactNode }) {
  return <span className="kbd-combo">{children}</span>;
}

/** The four modifiers, with non-breaking spaces so they and the punctuation around them stay on one line. */
const MODIFIERS = "⌘\u00a0⌥\u00a0⌃\u00a0⇧";

type ShortcutTable = {
  caption: string;
  rows: { action: string; keys: ReactNode }[];
};

/* The answer to "what is the Mac voice to text shortcut", at the top of the
   article. The built-in half follows the same Apple pages as BUILT_IN_STEPS;
   the VoiceToText half follows Hotkey/HotkeyBinding.swift (⌥Space default),
   HotkeyActionPolicy.swift (toggle default, hold optional) and
   HotkeyCaptureSession.swift (what a shortcut may be). */
const SHORTCUT_TABLES: ShortcutTable[] = [
  {
    caption: "Mac Dictation, built in",
    rows: [
      {
        action: "Start or stop",
        keys: (
          <>
            The Microphone key (🎤), if your keyboard has one, or{" "}
            <Keys><Key glyph="fn" name="Function or Globe" /> <Key glyph="D" name="D" /></Keys>
          </>
        ),
      },
      { action: "Your shortcut", keys: "The one shown in System Settings → Keyboard → Dictation → Shortcut" },
      { action: "Stop", keys: <><Key glyph="Esc" name="Escape" />, or the key you started with</> },
      { action: "From the menu", keys: "Edit → Start Dictation" },
      {
        action: "Change the shortcut",
        keys: (
          <>
            Pick an option in the Shortcut menu, such as pressing <Key glyph="fn" name="Function or Globe" />{" "}
            twice, or choose Customize and press your own, such as Option‑Z
          </>
        ),
      },
    ],
  },
  {
    caption: "VoiceToText",
    rows: [
      { action: "Start, then finish", keys: <><HotkeyCombo /> once to start, again to finish</> },
      {
        action: "Hold to talk",
        keys: <>Hold <HotkeyCombo /> after choosing Hold to record in Settings → Shortcut</>,
      },
      { action: "Paste the text", keys: <><Key glyph="Return" name="Return" /> in the review panel</> },
      { action: "Cancel the take", keys: <Key glyph="Esc" name="Escape" /> },
      {
        action: "Change the shortcut",
        keys: (
          <>
            Settings → Shortcut: any key with one of {MODIFIERS}, F1–F20 on their own, or Right Control alone (it
            needs Input Monitoring)
          </>
        ),
      },
    ],
  },
];

type GuideStep = {
  title: ReactNode;
  body: ReactNode;
};

const BUILT_IN_STEPS: GuideStep[] = [
  {
    title: "Turn on Dictation",
    body: (
      <p>
        Choose Apple menu → System Settings, click <strong>Keyboard</strong> in the sidebar, go to{" "}
        <strong>Dictation</strong> and turn it on, then click Enable. If macOS asks whether to share audio
        recordings to improve Siri and Dictation, choose Share Audio Recordings or Not Now.
      </p>
    ),
  },
  {
    title: "Click where the text goes, then start",
    body: (
      <>
        <p>Start Dictation in any of these ways:</p>
        <dl className={styles.keys}>
          <dt><Key glyph="🎤" name="Microphone key" /></dt>
          <dd>The Microphone key in the top row, if your keyboard has one. Press and release it: holding it activates Siri</dd>
          <dt><Keys><Key glyph="fn" name="Function or Globe" /> <Key glyph="D" name="D" /></Keys></dt>
          <dd>Start or stop dictation, from Apple’s list of Mac keyboard shortcuts</dd>
          <dt>Your shortcut</dt>
          <dd>The one set in Keyboard → Dictation → Shortcut</dd>
          <dt>Edit menu</dt>
          <dd>Edit → Start Dictation</dd>
        </dl>
        <p>Speak when the cursor pulses or you hear the tone.</p>
      </>
    ),
  },
  {
    title: "Say punctuation and line breaks",
    body: (
      <p>
        In supported languages, Dictation inserts commas, periods and question marks for you. You can also
        say a mark such as “exclamation mark”, an emoji name such as “heart emoji”, or “new line” and “new
        paragraph”. Apple’s{" "}
        <ExternalLink className="link" href={APPLE_DICTATION_COMMANDS}>list of dictation commands</ExternalLink>{" "}
        adds symbols and capitals. On a Mac with Apple silicon you can keep typing while you speak.
      </p>
    ),
  },
  {
    title: "Stop",
    body: (
      <p>
        Press <Key glyph="Esc" name="Escape" />, the Microphone key, or your shortcut again. There’s no length
        limit, but Dictation stops on its own after 30 seconds without speech. If a word comes out underlined
        in blue, click it to choose an alternative.
      </p>
    ),
  },
  {
    title: "Change the shortcut",
    body: (
      <p>
        In System Settings → Keyboard → Dictation, open the Shortcut pop-up menu to see which shortcut your Mac
        uses, or pick another. On Macs with a Fn (🌐) key, one option is pressing that key twice. For a
        combination that isn’t listed, choose Customize and press it, for example Option-Z.
      </p>
    ),
  },
];

const STEPS: GuideStep[] = [
  {
    title: "Install VoiceToText",
    body: (
      <p>
        Download the DMG, open it, and drag <strong>VoiceToText</strong> into your Applications folder.
        The app is signed and notarized for macOS. On first launch it asks for microphone access and starts
        downloading the default model.
      </p>
    ),
  },
  {
    title: "Grant two permissions",
    body: (
      <p>
        Microphone lets the app hear you. Accessibility lets it start recording from the global shortcut and
        paste the finished text where your cursor is; the app’s setup asks for it right after the microphone. You
        can revoke either permission in System Settings.
      </p>
    ),
  },
  {
    title: <>Put the cursor anywhere and press <HotkeyCombo /></>,
    body: (
      <p>
        Open Mail, Notes, Slack, a browser, a terminal, or any other Mac app. Click where you want the text,
        press the shortcut, and speak naturally.
      </p>
    ),
  },
  {
    title: "Watch the recording card",
    body: (
      <p>
        A small floating card appears with a live level meter and a timer, without taking focus from your
        app. Press the shortcut again or click Finish when you’re done, or press <Key glyph="Esc" name="Escape" />{" "}
        to throw the take away. If the model is still downloading, the card shows its progress
        first. By default it’s a pill with round ✕ and ✓ buttons for Cancel and Finish; Settings →
        General → Dictation HUD makes it Medium or Large.
      </p>
    ),
  },
  {
    title: "Review, then paste",
    body: (
      <>
        <p>
          The text opens in a review panel where you can edit it before anything is pasted:
        </p>
        <dl className={styles.keys}>
          <dt><Key glyph="Return" name="Return" /></dt>
          <dd>Paste at the cursor</dd>
          <dt><Keys><Key glyph="⇧" name="Shift" /> <Key glyph="Return" name="Return" /></Keys></dt>
          <dd>New line</dd>
          <dt><HotkeyCombo /></dt>
          <dd>Your shortcut again also pastes</dd>
          <dt><Keys><Key glyph="⌘" name="Command" /> <Key glyph="R" name="R" /></Keys></dt>
          <dd>Resume: record another take, inserted at the caret</dd>
          <dt><Keys><Key glyph="⌘1" name="Command 1" />–<Key glyph="⌘9" name="Command 9" /></Keys></dt>
          <dd>Run an AI action, if you’ve turned any on</dd>
          <dt>Undo button</dt>
          <dd>Appears after an AI action; steps back one action at a time</dd>
          <dt><Key glyph="Esc" name="Escape" /></dt>
          <dd>Cancel and discard the take</dd>
        </dl>
        <p>
          VoiceToText pastes rather than types: it saves your clipboard, puts the text on it, presses ⌘V for
          you, and puts your previous clipboard back a moment later. Turn review off and the text pastes as
          soon as it’s ready.
        </p>
      </>
    ),
  },
];

type Choice = {
  icon: IconName;
  title: string;
  body: ReactNode;
};

const APP_HELPS: Choice[] = [
  {
    icon: "sparkle",
    title: "Review before it’s pasted",
    body: "The whole transcript opens in a panel first, so you can fix names, numbers and negations before anything reaches the app, or add another take with ⌘R.",
  },
  {
    icon: "cloud",
    title: "A choice of models",
    body: `${countWord(LOCAL_MODEL_COUNT)} local models work with the network off after one download: Parakeet for 25 European languages and Whisper for 99. ${countWord(CLOUD.length)} optional cloud models use your own key.`,
  },
  {
    icon: "mic",
    title: "Meetings and files",
    body: "Record a call’s microphone and system audio with no bot, or transcribe an audio or video file, then search all of it in History.",
  },
];

const PERMISSIONS: Choice[] = [
  {
    icon: "mic",
    title: "Microphone",
    body: "Required to record your voice. Enable VoiceToText in System Settings → Privacy & Security → Microphone; you can revoke access at any time.",
  },
  {
    icon: "lock",
    title: "Accessibility",
    body: "Required to start dictation, for Esc to cancel, and to paste the transcript into another app. VoiceToText does not use it to read your screen or log keystrokes.",
  },
  {
    icon: "keyboard",
    title: "Input Monitoring, optional",
    body: "Only the standalone Right Control shortcut needs Input Monitoring. The default Option+Space shortcut does not require this third permission.",
  },
];

const MODELS: Choice[] = [
  {
    icon: "bolt",
    title: `${DEFAULT_MODEL.name}, the default`,
    body: `The recommended local model and the one downloaded first (${formatDownloadSize(DEFAULT_MODEL) ?? "a few hundred MB"}). It covers English and 24 other European languages and works out by itself which one you’re speaking.`,
  },
  {
    icon: "sparkle",
    title: "Whisper Large v3 Turbo",
    body: `The local model to pick for a language outside Parakeet’s 25: it covers 99 and recognizes which one you’re speaking, with a quality score of ${formatQuality(TURBO)}. Intel Macs also have Whisper Large v3, which scores highest of the local models (${formatQuality(LARGE_V3)}) but takes longer.`,
  },
  {
    icon: "box",
    title: "Whisper Small, Base, and Tiny",
    body: `Smaller downloads, from ${(SMALL && formatDownloadSize(SMALL)) ?? "a few hundred MB"} for Small down to ${(TINY && formatDownloadSize(TINY)) ?? "under 100 MB"} for Tiny, for Macs short on disk space. They make noticeably more mistakes, and they cover the same 99 languages.`,
  },
  {
    icon: "cloud",
    title: "Cloud models, with your key",
    body: `${countWord(CLOUD.length)} optional ${CLOUD_PROVIDERS_AND} models detect the language on their side (90 to 99+ languages). ${countWord(LIVE_COUNT)} are live models, and with ${spell(LIVE_TEXT_COUNT)} of them text appears while you speak in the Large recording HUD, word by word or phrase by phrase. Audio goes to the provider, billed to your key at ${CHEAPEST_CLOUD} to ${PRICIEST_CLOUD}.`,
  },
];

const CHOICES: Choice[] = [
  {
    icon: "keyboard",
    title: "Toggle or hold to talk",
    body: (
      <>
        “Press to toggle” is the default: press once to start, again to stop. In Settings → Shortcut, switch
        Recording mode to “Hold to record” to talk only while the key is down. “Esc cancels dictation” is on by
        default; turn it off there if Esc should reach the app you’re in.
      </>
    ),
  },
  {
    icon: "keyboard",
    title: "Pick a shortcut that suits you",
    body: (
      <>
        Record any key with at least one modifier ({MODIFIERS}), a function key from F1 to F20 on its own, or Right
        Control on its own, which needs Input Monitoring. A second, optional Conversation shortcut starts and
        stops meeting recording.
      </>
    ),
  },
  {
    icon: "sparkle",
    title: "Review or instant paste",
    body: (
      <>
        “Review before pasting” is on by default, so you can edit, resume, or cancel before anything lands.
        Turn it off in Settings → General and the text pastes the moment transcription finishes. A take that
        lost audio when the microphone dropped out still opens review so you can check it.
      </>
    ),
  },
  {
    icon: "agent",
    title: "AI Actions, when you want them",
    body: (
      <>
        {BUILT_IN_ACTIONS.length} built-in actions ({BUILT_IN_ACTIONS.join(", ")}) plus your own, each a name and
        an instruction. All are off by default: turn them on in Settings → Actions and add an OpenAI key in
        Models. They run from the review panel, so keep Review before pasting on to use them. Running one sends
        the transcript text to OpenAI (<code>{AI_TEXT_MODEL}</code>), billed to your key.
      </>
    ),
  },
  {
    icon: "apps",
    title: "Run it from the menu bar",
    body: (
      <>
        The menu bar item starts and stops dictation and meeting recording. In Settings → General, turn off
        Show in Dock to keep VoiceToText in the menu bar only, pick System, Light, or Dark appearance, and
        choose whether it opens at login (it’s on after the first launch).
      </>
    ),
  },
  {
    icon: "bolt",
    title: "Trigger it from other tools",
    body: (
      <>
        Raycast, Shortcuts, Stream Deck, or a script can open <code>voicetotext://toggle</code>,{" "}
        <code>start</code>, <code>stop</code>, or <code>cancel</code>. In Terminal,{" "}
        <code>open -g voicetotext://toggle</code> starts dictation without bringing VoiceToText forward, so the
        text lands in the app you’re using. The URL scheme controls dictation only.
      </>
    ),
  },
  {
    icon: "box",
    title: "Keep, search, or skip history",
    body: (
      <>
        Each dictation is saved on this Mac with its audio and transcript. In History you can search
        transcripts, star favorites, play audio back, and re-transcribe with another model. Turn off Save New
        Dictations in History’s ⋯ menu to stop keeping dictations. History keeps the audio of your newest 200
        dictations and the text of up to 1,000 older ones; favorites, meetings and
        recordings with a summary or action items are never removed automatically.
      </>
    ),
  },
  {
    icon: "cloud",
    title: "Compare models in the Models pane",
    body: (
      <>
        The Models pane lists all {MODEL_COUNT} models, {LOCAL_MODEL_COUNT} on your Mac ({INTEL_LOCAL_MODEL_COUNT} on
        an Intel one) and {CLOUD.length} in the cloud, with a 1–10 quality score based on published third-party word error rates and the hourly
        price of each cloud model. Filter by On this Mac or Cloud, and sort by accuracy or speed.
      </>
    ),
  },
];

const TROUBLESHOOTING: { title: string; body: ReactNode }[] = [
  {
    title: "The shortcut does nothing",
    body: "Confirm VoiceToText is enabled under Accessibility; Settings → General → Permissions shows what’s missing. If another app owns the same combination, record a different shortcut in Settings → Shortcut.",
  },
  {
    title: "Right Control does nothing",
    body: "The standalone Right Control shortcut needs Input Monitoring in addition to Accessibility. Enable VoiceToText under System Settings → Privacy & Security → Input Monitoring.",
  },
  {
    title: "Nothing was pasted",
    body: "Click into a text field first and check that Accessibility is enabled. The text arrives as a paste, so fields that block pasting, such as some password fields, won’t receive it. Unless you turned off Save New Dictations, the transcript is still in History, where you can copy it.",
  },
  {
    title: "The model is still downloading",
    body: "The default model starts downloading when VoiceToText first opens; other local models download from the Models pane. If you dictate before one is ready, the recording card shows download and loading progress. The download needs an internet connection once; after that the model works offline. Press Esc to stop waiting.",
  },
  {
    title: "The words come out in the wrong language",
    body: `Choose the language you speak in ${APP_LABELS.languageSetting}, instead of Auto-detect. Whisper and most cloud models use that setting. Parakeet, the default, doesn’t: it always detects the language itself, so switch to a Whisper model if it keeps guessing wrong. For a language outside Parakeet’s 25, use Whisper (99 languages) or a cloud model from ${CLOUD_PROVIDERS_OR}. Whisper is most accurate in English and other widely spoken languages.`,
  },
  {
    title: "Saying “comma” or “new line” types the word",
    body: "VoiceToText has no voice commands. The model adds punctuation from how you speak, so words like “comma”, “period”, or “new line” are typed as words, and filler words are kept. Press Shift+Return in the review panel for a line break, or turn on the Clean transcript or Fix grammar AI action in Settings → Actions (it needs your OpenAI key), which turns spoken cues like “comma” and “new line” into formatting.",
  },
  {
    title: "Transcription is slow or inaccurate",
    body: "Try Parakeet for local speed. If a word keeps coming out wrong, try Whisper Large v3 Turbo, or Whisper Large v3 on an Intel Mac. For the fewest mistakes, use a cloud model with your own key: ElevenLabs Scribe v3 has the highest quality score in the app. Speak close to the microphone and cut background noise. VoiceToText records from the microphone chosen in Settings → General → Microphone; “System default” follows the input set in System Settings → Sound.",
  },
  {
    title: "My AirPods switched mid-sentence",
    body: "When the microphone changes in the middle of a dictation, capture restarts on its own and the take continues. If it can’t, what was already captured is still transcribed, and the review panel tells you if audio dropped out for a second or more. To stay on one microphone whatever macOS switches to, choose it in Settings → General → Microphone; if it’s unplugged, the app records from the system default until it’s back.",
  },
  {
    title: "Transcription failed",
    body: "The failure card keeps your audio. Retry runs the same recording again. If a cloud model has no key, Add API Key opens Settings → Models; for a permission problem, Open Settings takes you to the right place.",
  },
  {
    title: "“Recording too short” or “No speech detected”",
    body: "Takes under half a second aren’t transcribed. If the app hears no speech, it stops there so the model can’t invent text, but it keeps the audio: if you did speak, click Transcribe Anyway. Watch the level meter on the recording card: if it barely moves, check which microphone is chosen in Settings → General → Microphone.",
  },
];

/* The page's nine sections, in order, by the short name the "On this page" list gives them. */
const CONTENTS = [
  { id: "shortcut", label: "The shortcut" },
  { id: "built-in-dictation", label: "Turn on Mac Dictation" },
  { id: "when-an-app-helps", label: "When an app helps" },
  { id: "quick-start", label: "Set up VoiceToText" },
  { id: "permissions", label: "Permissions" },
  { id: "models-and-languages", label: "Models and languages" },
  { id: "choose-your-flow", label: "Make it yours" },
  { id: "where-it-works", label: "Where it works" },
  { id: "troubleshooting", label: "Fix common problems" },
] as const;

export default function VoiceToTextGuidePage() {
  return (
    <>
      <JsonLd data={guideArticleJsonLd} />
      <JsonLd data={guidePageJsonLd} />
      <JsonLd data={guideBreadcrumbJsonLd} />
      <JsonLd data={guideFaqPageJsonLd} />
      <JsonLd data={personJsonLd} />

      <Nav linkPrefix="/" current={GUIDE_PATH} />
      <main id="main" tabIndex={-1}>
        <article>
          <header className="section guide-hero" id="top" aria-labelledby="guide-title">
            <div className="container guide-hero__inner">
              <nav className="breadcrumb" aria-label="Breadcrumb">
                <ol role="list">
                  <li><Link href="/">Home</Link></li>
                  <li aria-current="page">Mac voice-to-text guide</li>
                </ol>
              </nav>
              <p className="hero__eyebrow">
                <span className="hero__eyebrow-dot" aria-hidden="true" />
                Practical guide · about 14 minutes
              </p>
              <h1 id="guide-title" className="hero__title guide-hero__title">
                {GUIDE_H1}
              </h1>
              <p className="hero__lead guide-hero__lead">
                Press the Microphone key or Fn-D to start Mac Dictation and Esc to stop, once Dictation is on in
                System Settings → Keyboard. For a review step, offline model choice and meeting transcripts,
                VoiceToText adds an Option-Space shortcut that pastes into any app.
              </p>
              <div className="hero__ctas">
                <DownloadButton placement="guide_hero" />
                <Link className="btn btn--secondary btn--lg" href="/#watch">
                  <span>Watch the dictation demo</span>
                  <Icon name="arrow-right" />
                </Link>
              </div>
              <p className={styles.needs}>{APP_NEEDS}</p>
              <p className="guide__meta">
                Written by <a className="link" href={AUTHOR_URL} rel="author">Gurgen Abagyan</a>, the
                developer of VoiceToText · <time dateTime={GUIDE_UPDATED}>Updated {formatDisplayDate(GUIDE_UPDATED)}</time>
              </p>
              <details className={styles.contents}>
                <summary>
                  On this page
                  <Icon name="chevron-down" />
                </summary>
                <nav aria-label="On this page">
                  <ol role="list">
                    {CONTENTS.map(({ id, label }) => (
                      <li key={id}><a href={`#${id}`}>{label}</a></li>
                    ))}
                  </ol>
                </nav>
              </details>
            </div>
          </header>

          <div className={styles.withRail}>
            <PageRail sections={CONTENTS} />

            <section className={`section how ${styles.shortcutBand}`} id="shortcut" aria-labelledby="shortcut-title">
              <div className="container guide__container">
                <p className="section__eyebrow">Mac voice to text shortcut</p>
                <h2 id="shortcut-title" className="section__title">The keyboard shortcut for voice to text on Mac.</h2>
                <p className="section__deck">
                  With Dictation turned on, press the Microphone key or Fn-D, speak, and press Esc when you’re
                  done. Apple’s guide names no single default shortcut: the Shortcut menu in System Settings →
                  Keyboard → Dictation shows the one your Mac uses and lets you change it. VoiceToText starts and
                  finishes with Option-Space.
                </p>
                <div className={styles.shortcutGrid}>
                  {SHORTCUT_TABLES.map(({ caption, rows }) => (
                    <div key={caption} className={styles.shortcutPlate}>
                      <table className={styles.shortcuts}>
                        <caption>{caption}</caption>
                        <thead>
                          <tr>
                            <th scope="col">Action</th>
                            <th scope="col">Keys</th>
                          </tr>
                        </thead>
                        <tbody>
                          {rows.map(({ action, keys }) => (
                            <tr key={action}>
                              <th scope="row">{action}</th>
                              <td>{keys}</td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  ))}
                </div>
                <p className="guide__context-link">
                  Using both? Give each its own shortcut so they never compete for the same keys. Step by step:{" "}
                  <a className="link" href="#built-in-dictation">turn on Mac Dictation</a> or{" "}
                  <a className="link" href="#quick-start">set up VoiceToText</a>.
                </p>
              </div>
            </section>

            <section className="section guide-section" id="built-in-dictation" aria-labelledby="built-in-title">
              <div className="container guide__container">
                <p className="section__eyebrow">Built into macOS</p>
                <h2 id="built-in-title" className="section__title">Turn on Mac Dictation and learn the shortcut.</h2>
                <p className="section__deck">
                  Every Mac has Dictation built in, so there is nothing to install: you can speak anywhere you can
                  type. These steps follow Apple’s{" "}
                  <ExternalLink className="link" href={APPLE_DICTATION_GUIDE}>Mac User Guide</ExternalLink>.
                </p>
                <ol className="guide__steps" role="list">
                  {BUILT_IN_STEPS.map(({ title, body }, index) => (
                    <li key={index} className="guide__step">
                      <span className="guide__step-number" aria-hidden="true">{index + 1}</span>
                      <div>
                        <h3>{title}</h3>
                        <div className={styles.stepBody}>{body}</div>
                      </div>
                    </li>
                  ))}
                </ol>
                <aside className="guide__note" aria-label="Offline dictation">
                  <Icon name="cloud" size="lg" />
                  <div>
                    <strong>Does Mac Dictation work offline?</strong>
                    <p>
                      It depends on your language and settings. In System Settings → Keyboard, the text below
                      Dictation says whether your voice input is processed on your Mac rather than sent to Siri
                      servers. Apple lists the languages with on-device Dictation on its{" "}
                      <ExternalLink className="link" href={APPLE_FEATURE_AVAILABILITY}>
                        macOS Feature Availability
                      </ExternalLink>{" "}
                      page, and they may need a one-time download of speech models. Dictation isn’t available in
                      every language or region.
                    </p>
                  </div>
                </aside>
                <p className="guide__context-link">
                  To control the whole Mac by voice, with commands like “Click Done”, turn on Voice Control in
                  System Settings → Accessibility; while it’s on, you dictate through Voice Control instead. Coming
                  from Dragon? Read{" "}
                  <Link className="link" href="/dragon-for-mac-alternative">Mac dictation vs Dragon</Link>.
                </p>
              </div>
            </section>

            <section className="section how" id="when-an-app-helps" aria-labelledby="app-helps-title">
              <div className="container guide__container">
                <p className="section__eyebrow">When an app helps</p>
                <h2 id="app-helps-title" className="section__title">
                  Built-in Dictation covers quick text. An app adds three things.
                </h2>
                <p className="section__deck">
                  Apple’s Dictation is free, starts with a key press, and takes punctuation by voice. VoiceToText is a
                  free app for the jobs Dictation isn’t built for. It has no voice commands or spoken punctuation, so
                  keep Dictation for those.
                </p>
                <div className="guide__choices">
                  {APP_HELPS.map(({ icon, title, body }) => (
                    <article key={title} className="guide__choice">
                      <span className="feature-card__icon" aria-hidden="true"><Icon name={icon} size="lg" /></span>
                      <h3>{title}</h3>
                      <p>{body}</p>
                    </article>
                  ))}
                </div>
                <p className="guide__context-link">
                  For the full comparison, read{" "}
                  <Link className="link" href="/apple-dictation-alternative">Apple Dictation vs VoiceToText</Link>.
                  To try the app, follow the five steps below.
                </p>
              </div>
            </section>

            <section className="section guide-section" id="quick-start" aria-labelledby="quick-start-title">
              <div className="container guide__container">
                <p className="section__eyebrow">VoiceToText setup</p>
                <h2 id="quick-start-title" className="section__title">Set up VoiceToText in five steps.</h2>
                <p className="section__deck">
                  VoiceToText works system-wide rather than inside one editor. Once the permissions are granted,
                  the same shortcut works in nearly any app that accepts a paste.
                </p>
                <ol className="guide__steps" role="list">
                  {STEPS.map(({ title, body }, index) => (
                    <li key={index} className="guide__step">
                      <span className="guide__step-number" aria-hidden="true">{index + 1}</span>
                      <div>
                        <h3>{title}</h3>
                        <div className={styles.stepBody}>{body}</div>
                      </div>
                    </li>
                  ))}
                </ol>
                <aside className="guide__note" aria-label="System requirements">
                  <Icon name="bolt" size="lg" />
                  <div>
                    <strong>Before you install</strong>
                    <p>
                      Current builds require {APP_REQUIREMENTS.os} and an {APP_REQUIREMENTS.processor} Mac.
                      Keep an internet connection for the first model download; after that the default Parakeet
                      model works offline, and so does any Whisper model you download. The app checks
                      GitHub for new versions and asks before installing one.
                    </p>
                  </div>
                </aside>
              </div>
            </section>

            <section className="section how" id="permissions" aria-labelledby="permissions-title">
              <div className="container guide__container">
                <p className="section__eyebrow">Mac permissions</p>
                <h2 id="permissions-title" className="section__title">
                  Grant only the permissions your shortcut needs.
                </h2>
                <p className="section__deck">
                  The default setup needs Microphone and Accessibility. Input Monitoring is requested only when
                  you choose Right Control as a standalone shortcut. Recording meetings adds Screen Recording,
                  which is how macOS shares system audio. The screen itself is recorded only if you choose Screen +
                  Audio.
                </p>
                <div className="guide__choices">
                  {PERMISSIONS.map(({ icon, title, body }) => (
                    <article key={title} className="guide__choice">
                      <span className="feature-card__icon" aria-hidden="true"><Icon name={icon} size="lg" /></span>
                      <h3>{title}</h3>
                      <p>{body}</p>
                    </article>
                  ))}
                </div>
              </div>
            </section>

            <section className="section guide-section" id="models-and-languages" aria-labelledby="models-title">
              <div className="container guide__container">
                <p className="section__eyebrow">Models &amp; languages</p>
                <h2 id="models-title" className="section__title">
                  Choose an offline speech-to-text model for your language and Mac.
                </h2>
                <p className="section__deck">
                  VoiceToText has {spell(LOCAL_MODEL_COUNT)} local models ({spell(INTEL_LOCAL_MODEL_COUNT)} on an Intel Mac). Each downloads once, then transcribes on your
                  Mac without sending audio anywhere, even with the network off. Pick
                  a model that covers the language you speak.
                </p>
                <div className={`guide__choices ${styles.grid2}`}>
                  {MODELS.map(({ icon, title, body }) => (
                    <article key={title} className="guide__choice">
                      <span className="feature-card__icon" aria-hidden="true"><Icon name={icon} size="lg" /></span>
                      <h3>{title}</h3>
                      <p>{body}</p>
                    </article>
                  ))}
                </div>
                <p className="guide__context-link">
                  Deciding between the two local families? Read{" "}
                  <Link className="link" href="/whisper-vs-parakeet-mac">Parakeet vs Whisper on Mac</Link>. For a
                  privacy walkthrough, see how{" "}
                  <Link className="link" href="/offline-speech-to-text-mac">
                    offline speech to text works on Mac
                  </Link>.
                </p>
              </div>
            </section>

            <section className="section how" id="choose-your-flow" aria-labelledby="flow-title">
              <div className="container guide__container">
                <p className="section__eyebrow">Make it yours</p>
                <h2 id="flow-title" className="section__title">Choose the dictation flow that feels natural.</h2>
                <p className="section__deck">
                  Start with the defaults, then change only what removes friction from your own workflow.
                </p>
                <div className={`guide__choices ${styles.grid2}`}>
                  {CHOICES.map(({ icon, title, body }) => (
                    <article key={title} className={`guide__choice ${styles.card}`}>
                      <span className="feature-card__icon" aria-hidden="true"><Icon name={icon} size="lg" /></span>
                      <h3>{title}</h3>
                      <p>{body}</p>
                    </article>
                  ))}
                </div>
              </div>
            </section>

            <section className="section guide-section" id="where-it-works" aria-labelledby="apps-title">
              <div className="container guide__container">
                <p className="section__eyebrow">Use it anywhere</p>
                <h2 id="apps-title" className="section__title">Dictate into Mail, Notes, Slack, browsers, and coding tools.</h2>
                <p className="section__deck">
                  The focused text field receives the transcript. That includes documents, chat apps, browser
                  search boxes, terminals, ChatGPT, Claude Code, Cursor, and nearly any native or web app that
                  accepts a paste.
                </p>
                <ul className="guide__app-list" role="list" aria-label="Example supported apps">
                  {["Mail", "Notes", "Slack", "Notion", "Google Docs", "ChatGPT", "Cursor", "Terminal"].map((app) => (
                    <li key={app}>{app}</li>
                  ))}
                </ul>
                <p className="guide__context-link">
                  Need longer-form capture? VoiceToText can also{" "}
                  <Link className="link" href="/meeting-recording">record and transcribe meetings on your Mac</Link>.
                </p>
              </div>
            </section>

            <section className="section faq" id="troubleshooting" aria-labelledby="troubleshooting-title">
              <div className="container guide__container">
                <p className="section__eyebrow">Troubleshooting</p>
                <h2 id="troubleshooting-title" className="section__title">Fix common Mac dictation setup problems.</h2>
                <p className="section__deck">
                  Check permissions and the selected model first; most shortcut, paste, language, and offline
                  issues come from one of those settings.
                </p>
                <div className={`faq__list ${styles.trouble}`}>
                  {TROUBLESHOOTING.map(({ title, body }, index) => (
                    <details key={title} className="faq-item" open={index === 0}>
                      <summary className="faq-item__q">
                        <span>{title}</span>
                        <Icon name="chevron-down" className="faq-item__chevron" />
                      </summary>
                      <div className="faq-item__a">{body}</div>
                    </details>
                  ))}
                </div>
                <p className="guide__context-link">
                  For model, privacy, and language details, read the{" "}
                  <Link className="link" href="/#faq">complete VoiceToText FAQ</Link>.
                </p>
              </div>
            </section>
          </div>

          <section className="section guide-section" id="related-guides" aria-labelledby="related-guides-title">
            <div className="container guide__container">
              <p className="section__eyebrow">Continue learning</p>
              <h2 id="related-guides-title" className="section__title">Choose your next Mac voice workflow.</h2>
              <div className={`guide__choices ${styles.grid2}`}>
                <article className="guide__choice">
                  <h3>
                    <Link className="link" href="/offline-speech-to-text-mac">
                      Keep speech to text offline
                    </Link>
                  </h3>
                  <p>Compare local processing, model downloads, privacy boundaries, and offline limitations.</p>
                </article>
                <article className="guide__choice">
                  <h3>
                    <Link className="link" href="/voice-to-text-for-coding">
                      Dictate into coding tools
                    </Link>
                  </h3>
                  <p>Use voice for prompts and implementation notes in Cursor, Claude Code, ChatGPT, and terminals.</p>
                </article>
                <article className="guide__choice">
                  <h3>
                    <Link className="link" href="/meeting-recording">
                      Record and transcribe meetings
                    </Link>
                  </h3>
                  <p>Capture microphone and system audio together, transcribed on your Mac by default.</p>
                </article>
                <article className="guide__choice">
                  <h3>
                    <Link className="link" href="/compare">
                      Compare Mac voice-to-text apps
                    </Link>
                  </h3>
                  <p>See how VoiceToText stacks up against Apple Dictation, Wispr Flow, Superwhisper, and others.</p>
                </article>
              </div>
            </div>
          </section>

          <section className="section faq" id="faq" aria-labelledby="guide-faq-title">
            <div className="container">
              <p className="section__eyebrow">FAQ</p>
              <h2 id="guide-faq-title" className="section__title">Voice to text on Mac: common questions.</h2>
              <div className="faq__list">
                {guideFaqEntries.map(({ question, answer }) => (
                  <details key={question} className="faq-item">
                    <summary className="faq-item__q">
                      <span>{question}</span>
                      <Icon name="chevron-down" className="faq-item__chevron" />
                    </summary>
                    <div className="faq-item__a">{answer}</div>
                  </details>
                ))}
              </div>
            </div>
          </section>

          <section className="section download" id="download" aria-labelledby="guide-download-title" data-download-cta>
            <div className="container download__inner">
              <p className="section__eyebrow">Ready to speak</p>
              <h2 id="guide-download-title" className="section__title">Try voice to text in the app you already use.</h2>
              <p className="section__deck">
                Free, local by default, and open source on GitHub. Download the DMG and dictate your first sentence in a few minutes.
              </p>
              <div className="download__ctas">
                <DownloadButton placement="guide_footer" />
                <Link className="btn btn--secondary btn--lg" href="/#features">
                  <span>Explore key features</span>
                  <Icon name="arrow-right" />
                </Link>
              </div>
              <p className={styles.needs}>{APP_NEEDS}</p>
            </div>
          </section>
        </article>
      </main>
      <Footer linkPrefix="/" />
      <StickyCta />
      <ScrollEffects />
    </>
  );
}
