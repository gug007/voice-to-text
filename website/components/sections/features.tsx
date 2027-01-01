import Link from "next/link";

import { ExternalLink } from "@/components/ui/external-link";
import { Icon, type IconName } from "@/components/ui/icon";
import { CLOUD_PROVIDERS_OR } from "@/lib/app-facts";
import { REPO_URL } from "@/lib/constants";

import s from "./features.module.css";
import { PrivacyDrawing } from "./privacy-drawing";

type Permission = { name: string; when: string };

// Settings/PermissionCopy.swift, Audio/Permissions.swift, Meetings/MeetingController.swift
const PERMISSIONS: Permission[] = [
  { name: "Microphone", when: "so it can hear you" },
  { name: "Accessibility", when: "for the global shortcut, Esc and pasting — dictation won’t start without it" },
  { name: "Input Monitoring", when: "only if your shortcut is Right Control on its own" },
  { name: "Screen Recording", when: "only for Conversations — it carries the call audio; the screen is recorded only if you choose Screen\u00a0+\u00a0Audio" },
];

type LedgerRow = {
  label: string;
  note: string;
  tag: string;
  /** Only on a row that does happen, with a coloured tag; one that never does gets a cross. */
  icon?: IconName;
};

const LEDGER: LedgerRow[] = [
  {
    icon: "download",
    label: "Model download",
    note: "once per model, from Hugging Face",
    tag: "once",
  },
  {
    icon: "cloud",
    label: "Update check",
    note: "GitHub Releases, at launch and every 24 h; you confirm installs",
    tag: "daily",
  },
  {
    label: "Your audio",
    note: "transcribed on your Mac",
    tag: "never leaves",
  },
  {
    label: "Your transcripts",
    note: "saved in History on your Mac; saving dictations can be switched off",
    tag: "stays local",
  },
  {
    label: "App telemetry",
    note: "no analytics, no crash-reporting SDK",
    tag: "none",
  },
  {
    label: "Accounts & sync",
    note: "no sign-in exists",
    tag: "none",
  },
];

/** What adds a destination, and only when you turn it on. */
const OPT_IN: LedgerRow[] = [
  {
    icon: "cloud",
    label: "Cloud transcription",
    note: `audio to ${CLOUD_PROVIDERS_OR}`,
    tag: "your key",
  },
  {
    icon: "sparkle",
    label: "AI actions, summaries & Ask History",
    note: "transcript text, not audio, to OpenAI",
    tag: "your key",
  },
  {
    icon: "lock",
    label: "Adding an API key",
    note: "one request to verify it with that provider",
    tag: "once",
  },
];

/** `optIn` rows are drawn in the accent, not the "happens" green: they are
    connections you switch on, not ones the app makes by itself. */
function LedgerRows({ rows, optIn = false }: { rows: LedgerRow[]; optIn?: boolean }) {
  const happensClass = optIn ? s.optIn : s.happens;
  return (
    <ul className={s.rows} role="list">
      {rows.map(({ icon, label, note, tag }) => (
        <li key={label} className={`${s.row} ${icon ? happensClass : s.never}`}>
          <span className={s.mark} aria-hidden="true">
            {icon ? <Icon name={icon} size="sm" /> : "×"}
          </span>
          <span className={s.what}>
            <b>{label}</b> <em>{note}</em>
          </span>{" "}
          <span className={s.tag}>{tag}</span>
        </li>
      ))}
    </ul>
  );
}

export function Features() {
  return (
    <section className="section" id="features" aria-labelledby="features-title">
      <div className="wrap">
        <div className="sec-head sec-head--split">
          <p className="kicker kicker--ch">
            <span className="kicker__n" aria-hidden="true">03</span>
            <span>Chapter three · where the audio goes</span>
          </p>
          <h2 id="features-title">Private by architecture,{" "}<br />not by promise.</h2>
          <p className="lede">
            In local mode your voice is turned into text on your own Mac. That is not a policy you have to take
            on faith — it is simply where the code runs, and you can watch the network to confirm it.
          </p>
        </div>

        <figure className={s.figure}>
          <PrivacyDrawing />
          <figcaption className={s.captions}>
            <div>
              <h3>Transcription runs on your Mac</h3>
              <p>
                Parakeet, the default, and Whisper run right here, so your audio never leaves: through FluidAudio
                and WhisperKit on Apple Silicon, transcribe.cpp on Intel. After a single download, each model
                works with the network off.
              </p>
            </div>
            <div>
              <h3>Cloud is opt-in, with your own key</h3>
              <p>
                Audio for a cloud model, or text for AI actions and summaries, goes straight from your Mac to the
                provider. VoiceToText has no servers in between.
              </p>
            </div>
          </figcaption>
        </figure>

        <div className={s.ledger}>
          <p className={s.ledgerTop}>
            <span className={s.led} aria-hidden="true" /> Network activity — local mode
            <span>traffic</span>
          </p>
          <div className={s.always}>
            <LedgerRows rows={LEDGER} />
          </div>
          <div>
            <p className={s.optInHead}>Only if you opt in</p>
            <LedgerRows rows={OPT_IN} optIn />
            <p className={s.ledgerFoot}>
              With local models, no API keys and Control from iPhone off, the first list is complete. Every <span className={s.whole}>opt-in</span> connection listed
              here goes straight from your Mac to the provider you chose, on your own key.
            </p>
          </div>
        </div>

        <article className={s.permissions}>
          <h3>Permissions, and what each is for</h3>
          <ul role="list">
            {PERMISSIONS.map(({ name, when }) => (
              <li key={name}>
                <b>{name}</b> <span>{when}</span>
              </li>
            ))}
          </ul>
        </article>

        <p className={s.proof} id="source">
          Don’t take our word for it: the source is{" "}
          <ExternalLink
            className="link"
            href={REPO_URL}
            data-analytics-event="github_outbound"
            data-analytics-placement="privacy"
          >
            public on GitHub
          </ExternalLink>
          , and you can point <code>Little Snitch</code> at the app and watch it stay quiet while
          you dictate with Parakeet, the default model. The{" "}
          <Link className="link" href="/privacy">privacy policy</Link> lists every connection for both apps and
          this site.
        </p>
      </div>
    </section>
  );
}
