import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";

import { JsonLd } from "@/components/json-ld";
import { ScrollEffects } from "@/components/scroll-effects";
import { Footer } from "@/components/sections/footer";
import { Nav } from "@/components/sections/nav";
import { StickyCta } from "@/components/sticky-cta";
import { AppStoreButton } from "@/components/ui/app-store-button";
import { AppStoreQr } from "@/components/ui/app-store-qr";
import { ExternalLink } from "@/components/ui/external-link";
import { Icon } from "@/components/ui/icon";
import { PhoneStage } from "@/components/ui/phone-stage";
import { APP_REQUIREMENTS, IPHONE_APP, LOCAL_MODEL_COUNT, MODEL_COUNT, SPEAKER_MODEL } from "@/lib/app-facts";
import { REPO_URL } from "@/lib/constants";
import { page, pageUrl, type PagePath } from "@/lib/pages";
import { IPHONE_APP_ID, PERSON_ID, WEBSITE_ID, iphoneAppJsonLd, personJsonLd } from "@/lib/seo";
import { INDEXABLE_ROBOTS, type FaqEntry } from "@/lib/seo-ids";

import {
  Breadcrumbs,
  Byline,
  CardGrid,
  ChapterHeader,
  ComparisonTableView,
  FaqList,
  RelatedGrid,
  breadcrumbJsonLd,
  faqPageJsonLd,
  type ComparisonTable,
  type ContentCard,
  type RelatedLink,
} from "./seo-landing";
import styles from "./seo-landing.module.css";
import own from "./iphone-page.module.css";

const PATH = "/iphone" satisfies PagePath;
const PAGE_URL = pageUrl(PATH);

const TITLE = "Free Offline Voice to Text App for iPhone | VoiceToText";
const DESCRIPTION =
  "Record or import audio on your iPhone and transcribe it on the phone with Parakeet, offline after one download. Free, no account, open source.";
const H1 = "Offline voice to text on your iPhone.";
const BREADCRUMB = "iPhone app";

export const iphonePageMetadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  alternates: { canonical: PATH },
  robots: INDEXABLE_ROBOTS,
  openGraph: {
    type: "website",
    url: PAGE_URL,
    siteName: "VoiceToText",
    title: TITLE,
    description: DESCRIPTION,
    locale: "en_US",
  },
  twitter: {
    card: "summary_large_image",
    title: "Voice to Text for iPhone: free offline transcription",
    description: DESCRIPTION,
  },
};

const HERO_POINTS = [
  "Free · no account",
  "Transcribed on the phone",
  "Open source (MIT)",
  IPHONE_APP.short,
];

const FEATURES: ContentCard[] = [
  {
    title: "Record, or import a file.",
    body: "Tap Record at a meeting, a lecture or on the go. Recording keeps going when the screen is locked, and if another app takes the microphone, what you have so far is kept and you can resume. Or tap Import audio and pick an audio or video file from Files.",
  },
  {
    title: "Transcribed on the iPhone.",
    body: `${IPHONE_APP.model} turns speech into text on the phone, in ${IPHONE_APP.languages}, and detects the language itself. The model is a one-time download of about ${IPHONE_APP.approxDownloadMB} MB. After that, transcription needs no internet and costs nothing.`,
  },
  {
    title: "Search every recording.",
    body: "One search box looks through your transcripts, and through summaries and action items once you have them. Recordings are grouped by day.",
  },
  {
    title: "Play back from 0.5× to 5×.",
    body: `Scrub the waveform and set any speed from ${IPHONE_APP.playbackRange}. Pitch stays natural, and the speed applies to every recording. Above 3× works best for skimming.`,
  },
  {
    title: "Share the text or the audio.",
    body: "Copy the transcript, send it with the share sheet, or share the audio file itself.",
  },
  {
    title: "Stop & Save to transcribe later.",
    body: "Stop & Save keeps the audio without transcribing it. Tap Transcribe on the recording whenever you’re ready, still on the phone.",
  },
  {
    title: "Summary and action items, if you want them.",
    body: "Add your own OpenAI API key in Settings and each recording gets Summary and Action Items tabs. Only the transcript text is sent to OpenAI, only when you tap one, and it is billed to your OpenAI account. Without a key, everything else works.",
  },
];

const MAC_STEPS: Array<{ title: string; body: ReactNode }> = [
  {
    title: "On the Mac.",
    body: (
      <>
        In VoiceToText for Mac ({IPHONE_APP.macRemoteMinVersion} or later), open <strong>iPhone</strong> in the sidebar, turn on{" "}
        <strong>Control from iPhone</strong> and sign in with Tailscale. To hear recordings live, also turn on{" "}
        <strong>Let iPhone listen live</strong>.
      </>
    ),
  },
  {
    title: "On the iPhone.",
    body: (
      <>
        Open <strong>Settings → Mac</strong> and tap <strong>Sign in with Tailscale</strong>, using the same
        Tailscale account as the Mac. Your Mac appears in the list once it’s found.
      </>
    ),
  },
  {
    title: "Pick the Mac.",
    body: (
      <>
        The menu at the top of Recordings switches between <strong>This iPhone</strong> and each Mac. With a Mac
        chosen, the Record button becomes <strong>Record on</strong> that Mac, and the list shows its conversations.
      </>
    ),
  },
];

const LIMITS = [
  "It doesn’t type into other iPhone apps: there is no keyboard. Dictating into any app with Option+Space is in the Mac app only.",
  `It runs one model, ${IPHONE_APP.model}. There is no Whisper, no cloud transcription model and no speaker labels on the phone.`,
  "It records only what the iPhone’s microphone hears. It doesn’t capture other apps’ audio the way the Mac app captures a call.",
  "It is made for iPhone. There is no iPad, Android or Windows version.",
];

const IPHONE_VS_MAC: ComparisonTable = {
  caption: "What each VoiceToText app does.",
  rowHeader: "Feature",
  columns: ["iPhone app", "Mac app"],
  rows: [
    { label: "Price", cells: ["Free", "Free"] },
    { label: "Runs on", cells: [IPHONE_APP.os, APP_REQUIREMENTS.short] },
    { label: "Dictate into other apps", cells: ["No", "Yes, Option+Space in any app"] },
    {
      label: "Speech models",
      cells: [
        `${IPHONE_APP.model}, on the phone`,
        `${MODEL_COUNT} models: ${LOCAL_MODEL_COUNT} on the Mac, the rest in the cloud on your own key`,
      ],
    },
    {
      label: "What it records",
      cells: [
        "The iPhone microphone, or an imported audio or video file",
        "Your microphone plus any app’s system audio, with no bot joining the call, or an imported file",
      ],
    },
    {
      label: "Speaker labels",
      cells: ["No", `With the cloud model ${SPEAKER_MODEL.name}, on your own ElevenLabs key`],
    },
    { label: "Summary and action items", cells: ["Your own OpenAI key", "Your own OpenAI key"] },
  ],
};

const FAQ: FaqEntry[] = [
  {
    question: "Is Voice to Text for iPhone free?",
    answer:
      "Yes. It’s free on the App Store, with no account, no subscription and no in-app purchases. The only paid part is optional: Summary and Action Items run on your own OpenAI key and are billed to your OpenAI account.",
  },
  {
    question: "Does it transcribe offline?",
    answer: `Yes, after one download. The first time, the app downloads the ${IPHONE_APP.model} speech model, about ${IPHONE_APP.approxDownloadMB} MB, from Hugging Face. After that, recording and transcription work with no internet connection. Summary, Action Items and the Mac remote need a connection.`,
  },
  {
    question: "Which languages can it transcribe?",
    answer: `${IPHONE_APP.languages}, including English. ${IPHONE_APP.model} detects the language itself, so there is no language setting. The Mac app adds local Whisper models for 99 languages.`,
  },
  {
    question: "Can it transcribe a recording or video I already have?",
    answer:
      "Yes. Tap Import audio and pick an audio or video file from Files. The app transcribes it on the iPhone like one of its own recordings.",
  },
  {
    question: "Can I dictate into other apps with it?",
    answer:
      "No. It has no keyboard and doesn’t type into other iPhone apps. You record in the app, then copy or share the transcript. Dictating into any app with Option+Space is a feature of VoiceToText for Mac.",
  },
  {
    question: "Does my audio leave the iPhone?",
    answer:
      "Not unless you turn on a feature that needs it. Recordings, imported files and transcripts are kept in the app’s storage on the iPhone. Summary and Action Items send the transcript text, never the audio, to OpenAI on your key. The Mac remote connects only to your own devices over your Tailscale account. Once you sign in to Tailscale, its built-in software sends its own logs to Tailscale, which is why the App Store privacy label lists Other Diagnostic Data.",
  },
  {
    question: "How do I control my Mac from the iPhone?",
    answer: `In VoiceToText for Mac (${IPHONE_APP.macRemoteMinVersion} or later), open iPhone in the sidebar, turn on Control from iPhone and sign in with Tailscale. On the iPhone, open Settings → Mac and sign in to the same Tailscale account. Then pick the Mac in the menu at the top of Recordings to start and stop its recordings, read and play its conversations, and listen live if the Mac allows it.`,
  },
  {
    question: "Is there an iPad or Android version?",
    answer: `No. The app is made for iPhone and needs ${IPHONE_APP.os}. There is no iPad, Android or Windows version. On a Mac, use VoiceToText for Mac, which needs ${APP_REQUIREMENTS.os}.`,
  },
];

const RELATED: RelatedLink[] = [
  {
    href: "/",
    title: "VoiceToText for Mac",
    description: "Dictate into any Mac app with Option+Space, on-device by default. Free and open source.",
  },
  {
    href: "/meeting-recording",
    title: "Record meetings on a Mac",
    description: "Record your microphone and a call’s audio from any app, with no bot joining, and transcribe it on the Mac.",
  },
  {
    href: "/offline-speech-to-text-mac",
    title: "Offline speech to text on Mac",
    description: "What stays on the Mac, how to set up local models, and where cloud features begin.",
  },
];

function schemas() {
  const { published, modified } = page(PATH);

  const webPage = {
    "@context": "https://schema.org",
    "@type": "WebPage",
    "@id": `${PAGE_URL}#webpage`,
    name: TITLE,
    headline: H1,
    description: DESCRIPTION,
    url: PAGE_URL,
    datePublished: published,
    dateModified: modified,
    inLanguage: "en",
    isPartOf: { "@id": WEBSITE_ID },
    about: { "@id": IPHONE_APP_ID },
    mainEntity: { "@id": IPHONE_APP_ID },
    author: { "@id": PERSON_ID },
    breadcrumb: { "@id": `${PAGE_URL}#breadcrumb` },
    primaryImageOfPage: {
      "@type": "ImageObject",
      url: `${PAGE_URL}/opengraph-image`,
      width: 1200,
      height: 630,
    },
  };

  return {
    breadcrumb: breadcrumbJsonLd(PATH, BREADCRUMB),
    webPage,
    faqPage: faqPageJsonLd(PATH, FAQ),
  };
}

export function IPhonePage() {
  const { breadcrumb, webPage, faqPage } = schemas();

  return (
    <>
      <JsonLd data={webPage} />
      <JsonLd data={breadcrumb} />
      <JsonLd data={iphoneAppJsonLd} />
      <JsonLd data={faqPage} />
      <JsonLd data={personJsonLd} />

      <Nav linkPrefix="/" current={PATH} />
      <main id="main" tabIndex={-1}>
        <article className={styles.article}>
          <header className={styles.hero} id="top" aria-labelledby="page-title">
            <div className={`container ${styles.heroInner} ${own.heroGrid}`}>
              <div className={own.heroCopy}>
                <Breadcrumbs current={BREADCRUMB} />
                <p className={styles.eyebrow}>
                  <span className={styles.eyebrowDot} aria-hidden="true" />
                  iPhone app · 6 min
                </p>
                <h1 className={styles.title} id="page-title">{H1}</h1>
                <p className={styles.lead}>
                  {IPHONE_APP.storeName} records what’s said in the room, or a file you import, and transcribes it
                  on the phone. No account, no upload, and free. It also works as a remote for VoiceToText on your
                  Mac.
                </p>
                {/* `hero__ctas` is the hook StickyCta watches to know the hero CTA has scrolled away. */}
                <div className={`hero__ctas ${styles.heroActions}`}>
                  <AppStoreButton placement="iphone_page_hero" />
                  <Link className="btn btn--secondary btn--lg" href="/#download">
                    <span>Get the Mac app</span>
                    <Icon name="arrow-right" />
                  </Link>
                </div>
                <div className={own.scan}>
                  <AppStoreQr className={own.qr} />
                  <div>
                    <p className={own.scanTitle}>Scan with your iPhone</p>
                    <p>Point the camera here to open the App Store on your phone.</p>
                  </div>
                </div>
                <Byline path={PATH} />
                <ul className={styles.heroPoints} role="list">
                  {HERO_POINTS.map((point) => <li key={point}>{point}</li>)}
                </ul>
              </div>

              <PhoneStage eagerFront />
            </div>
          </header>

          <section className={styles.chapter} id="answer" aria-labelledby="answer-title">
            <div className={`container ${styles.content}`}>
              <div className={styles.summary}>
                <h2 id="answer-title">The short answer</h2>
                <p>
                  Voice to Text for iPhone is a free recorder that writes the transcript on the phone. It uses{" "}
                  {IPHONE_APP.model}, the same model the Mac app uses by default, in {IPHONE_APP.languages}. After
                  a one-time model download of about {IPHONE_APP.approxDownloadMB} MB it works with no internet,
                  and your audio stays on the iPhone. It is not a keyboard: it doesn’t dictate into other apps.
                </p>
              </div>
            </div>
          </section>

          <section className={`${styles.chapter} ${styles.chapterAlt}`} id="features" aria-labelledby="features-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader
                id="features"
                label="What it does"
                title="Record it, transcribe it, find it again."
                intro="Everything below runs on the iPhone except Summary and Action Items, which use your own OpenAI key."
              />
              <CardGrid cards={FEATURES} />
            </div>
          </section>

          <section className={styles.chapter} id="mac-remote" aria-labelledby="mac-remote-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader
                id="mac-remote"
                label="Mac remote"
                title="Control VoiceToText on your Mac from the phone."
                intro="If you also use VoiceToText for Mac, the iPhone app can run its conversation recordings from across the room or across town."
              />
              <div className={styles.prose}>
                <div className={styles.paragraphs}>
                  <p>
                    From the iPhone you can start and stop a conversation recording on the Mac, the same recording
                    of your microphone and system audio you’d start on the Mac itself. You can read the Mac’s
                    conversations with their summaries and action items, play their audio, and listen live while
                    the Mac records, if the Mac allows it. The Mac shows when an iPhone is listening.
                  </p>
                  <p>
                    The two apps connect through your own Tailscale account. Tailscale is built into both apps, so
                    there is nothing else to install, and only devices signed in to that account can connect. The
                    conversations stay on the Mac; audio you play is downloaded to the iPhone.
                  </p>
                </div>
                <aside className={styles.note}>
                  Nothing connects until you turn it on. The Mac makes no Tailscale connection until you switch on
                  Control from iPhone, and the iPhone makes none until you sign in.
                </aside>
              </div>
              <ol className={own.steps} role="list">
                {MAC_STEPS.map((step, index) => (
                  <li className={styles.card} key={step.title}>
                    <span className={styles.cardIndex} aria-hidden="true">{index + 1}</span>
                    <h3>{step.title}</h3>
                    <p>{step.body}</p>
                  </li>
                ))}
              </ol>
            </div>
          </section>

          <section className={`${styles.chapter} ${styles.chapterAlt}`} id="limits" aria-labelledby="limits-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader id="limits" label="Know the limits" title="What the iPhone app doesn’t do." />
              <ul className={own.limits} role="list">
                {LIMITS.map((limit) => <li key={limit}>{limit}</li>)}
              </ul>
            </div>
          </section>

          <section className={styles.chapter} id="iphone-vs-mac" aria-labelledby="iphone-vs-mac-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader id="iphone-vs-mac" label="Side-by-side" title="The iPhone app next to the Mac app." />
              <ComparisonTableView table={IPHONE_VS_MAC} labelledBy="iphone-vs-mac-title" compact />
            </div>
          </section>

          <section className={`${styles.chapter} ${styles.chapterAlt}`} id="privacy" aria-labelledby="privacy-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader id="privacy" label="Privacy" title="Your recordings stay on the phone." />
              <div className={styles.prose}>
                <div className={styles.paragraphs}>
                  <p>
                    The app uses the microphone only while you record. Recordings, imported files and transcripts
                    are kept in the app’s private storage on the iPhone, and the app doesn’t upload them. Like other
                    app data, they are part of your device backup if you back up to iCloud or a computer.
                  </p>
                  <p>
                    Data leaves the phone in three cases, each one you start: the one-time model download from
                    Hugging Face, which carries no audio or text; Summary and Action Items, which send the
                    transcript text to OpenAI on your key; and the Mac remote, which talks to your own Macs over
                    your Tailscale account.
                  </p>
                  <p>
                    The full details are in the <Link href="/privacy#iphone">privacy policy</Link>.
                  </p>
                </div>
                <aside className={styles.note}>
                  The App Store privacy label lists Other Diagnostic Data. That comes from the Tailscale
                  software built into the app, which sends its own connection logs to Tailscale once you sign in
                  for the Mac remote. If you never sign in, it sends nothing.
                </aside>
              </div>
            </div>
          </section>

          <section className={styles.chapter} id="requirements" aria-labelledby="requirements-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader id="requirements" label="Requirements" title="What you need." />
              <dl className={own.specs}>
                <div>
                  <dt>iPhone</dt>
                  <dd>{IPHONE_APP.os}. iPhone only.</dd>
                </div>
                <div>
                  <dt>Storage</dt>
                  <dd>A one-time speech model download of about {IPHONE_APP.approxDownloadMB} MB, plus room for your recordings.</dd>
                </div>
                <div>
                  <dt>Price</dt>
                  <dd>Free, with no account and no in-app purchases.</dd>
                </div>
                <div>
                  <dt>Optional</dt>
                  <dd>
                    An OpenAI API key for Summary and Action Items. A Tailscale account and VoiceToText for Mac{" "}
                    {IPHONE_APP.macRemoteMinVersion} or later for the Mac remote.
                  </dd>
                </div>
                <div>
                  <dt>Source</dt>
                  <dd>
                    Open source under the MIT license, in the same{" "}
                    <ExternalLink
                      className={styles.inlineLink}
                      href={REPO_URL}
                      data-analytics-event="github_outbound"
                      data-analytics-placement="iphone_page_requirements"
                    >
                      GitHub repository
                    </ExternalLink>{" "}
                    as the Mac app.
                  </dd>
                </div>
              </dl>
            </div>
          </section>

          <section className={`${styles.chapter} ${styles.chapterAlt}`} id="faq" aria-labelledby="faq-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader id="faq" label="FAQ" title="Common questions." />
              <FaqList faq={FAQ} />
            </div>
          </section>

          <section className={styles.chapter} aria-labelledby="related-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader id="related" label="On the Mac" title="VoiceToText for Mac." />
              <RelatedGrid related={RELATED} />
            </div>
          </section>

          <section className={styles.finalCta} aria-labelledby="final-cta-title" data-download-cta>
            <div className="container">
              <h2 id="final-cta-title">Try it at your next meeting.</h2>
              <p>
                Free on the App Store for {IPHONE_APP.os}. Download the speech model once, then record and
                transcribe with no internet.
              </p>
              <div className={styles.finalActions}>
                <AppStoreButton placement="iphone_page_bottom" />
                <Link className="btn btn--secondary btn--lg" href="/#download">
                  <span>Get VoiceToText for Mac</span>
                  <Icon name="arrow-right" />
                </Link>
              </div>
            </div>
          </section>
        </article>
      </main>
      <Footer linkPrefix="/" />
      <StickyCta app="iphone" />
      <ScrollEffects />
    </>
  );
}
