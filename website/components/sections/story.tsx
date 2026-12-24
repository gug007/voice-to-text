import type { CSSProperties, ReactNode } from "react";
import Link from "next/link";

import { Glyph } from "@/components/ui/glyph";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { HudPill } from "@/components/ui/hud-pill";
import { Icon } from "@/components/ui/icon";
import { WindowDots } from "@/components/ui/window-dots";
import { BUILT_IN_ACTIONS } from "@/lib/app-facts";
import { GUIDE_PATH, SAMPLE_DICTATION } from "@/lib/constants";

import styles from "./story.module.css";

/* ---------- The five drawings. Decorative: the panels say it all in words. ---------- */

function SlackWindow({ pasted = false }: { pasted?: boolean }) {
  return (
    <div className={styles.window}>
      <div className={styles.titlebar}>
        <WindowDots />
        <span className={styles.title}>#design — Slack</span>
      </div>
      <div className={styles.channel}>
        <div className={styles.message}>
          <span className={styles.avatar}>R</span>
          <span>
            <b>Rui</b>
            Notes first, or design first?
          </span>
        </div>
        <div className={styles.composer} data-pasted={pasted || undefined}>
          {pasted ? (
            <span className={styles.pasted}>
              <span>{SAMPLE_DICTATION}</span>
              <span className={`caret ${styles.caret}`} />
            </span>
          ) : (
            <>
              <span className={`caret ${styles.caret}`} />
              <span className={styles.placeholder}>Message #design</span>
            </>
          )}
          <span className={styles.send} />
        </div>
      </div>
    </div>
  );
}

type Key = { width: number; label?: string; corner?: string; pressed?: boolean };

const letters = (row: string): Key[] => Array.from(row, (label) => ({ width: 1, label }));

/** A Mac keyboard from the Tab row down, widths in key units. The drawing is
 *  cropped at Option and at the space bar, so the keys left of it stay blank. */
const KEY_ROWS: readonly (readonly Key[])[] = [
  [{ width: 1.5 }, ...letters("QWERTYUIOP[]")],
  [{ width: 1.75 }, ...letters("ASDFGHJKL;’")],
  [{ width: 2.25 }, ...letters("ZXCVBNM,./")],
  [
    { width: 1 },
    { width: 1 },
    { width: 1, label: "⌥", pressed: true },
    { width: 1.25, corner: "⌘" },
    { width: 5, label: "Space", pressed: true },
    { width: 1.25, corner: "⌘" },
    { width: 1, corner: "⌥" },
  ],
];

function Keyboard() {
  return (
    <div className={styles.keyboard}>
      {KEY_ROWS.map((row, y) => (
        <div key={y} className={styles.keyRow}>
          {row.map(({ width, label, corner, pressed }, x) => (
            <span
              key={x}
              className={styles.key}
              data-pressed={pressed || undefined}
              style={{ "--w": width } as CSSProperties}
            >
              {label}
              {corner ? <span className={styles.corner}>{corner}</span> : null}
            </span>
          ))}
        </div>
      ))}
    </div>
  );
}

function Speaking() {
  return (
    <div className={styles.speaking}>
      <p>“{SAMPLE_DICTATION}”</p>
      <HudPill clock="0:04" />
    </div>
  );
}

function ReviewCard() {
  return (
    <div className={styles.review}>
      <p>
        {SAMPLE_DICTATION}
        <span className={`caret ${styles.caret}`} />
      </p>
      <div className={styles.actions}>
        {BUILT_IN_ACTIONS.slice(0, 3).map((action, i) => (
          <span key={action} className={i === 2 ? styles.roomy : undefined}>
            {action} <em>⌘{i + 1}</em>
          </span>
        ))}
      </div>
      <div className={styles.buttons}>
        <span className={styles.cancel}>
          Cancel <em>esc</em>
        </span>
        <span className={`${styles.copy} ${styles.roomy}`}>
          <Glyph name="versions" />
        </span>
        <span>
          <Icon name="mic" className={styles.roomy} />
          Resume <em>⌘R</em>
        </span>
        <span className={styles.paste}>
          Paste <em>⌥Space</em>
        </span>
      </div>
    </div>
  );
}

type Beat = {
  title: ReactNode;
  /** Completes "More about step N, …" for a screen reader. */
  topic: string;
  art: ReactNode;
  body: string;
  more: string;
  note: string;
};

const BEATS: readonly Beat[] = [
  {
    title: "You’re already in the app.",
    topic: "the app you are in",
    art: <SlackWindow />,
    body: "You don’t switch to VoiceToText to use it. It waits in the background while you work in Slack, Mail, Cursor or a browser.",
    more: "It keeps running in the Dock and the menu bar (hide the Dock icon to run from the menu bar alone), and works in anything with a text field, a browser address bar included.",
    note: "Nothing to launch first, and no per-app setup.",
  },
  {
    title: (
      <>
        Press <HotkeyCombo />.
      </>
    ),
    topic: "the shortcut",
    art: <Keyboard />,
    body: "One global shortcut starts a take, and the same one stops it.",
    more: "It toggles by default; switch it to hold-to-record if you prefer push to talk. Rebind it to any key with a modifier, a lone F-key, or Right Control on its own, which also needs Input Monitoring.",
    note: "In the review panel, pressing the shortcut again pastes.",
  },
  {
    title: "Say what you mean.",
    topic: "speaking",
    art: <Speaking />,
    body: "A small HUD floats over your work with a live level meter and a timer. Esc cancels at any point.",
    more: "Pick Small, Medium or Large in Settings. Speak in full sentences, casual or technical; punctuation is inferred.",
    note: "With a local model the audio never leaves your Mac. Text appears while you speak only with the Large HUD and a streaming cloud model.",
  },
  {
    title: "Read it before anyone else does.",
    topic: "the review",
    art: <ReviewCard />,
    body: "The transcript opens in a review panel. Fix a name, cut a sentence, or press ⌘R to resume and add another take at the caret.",
    more: "Optional AI actions such as Clean transcript, Fix grammar, and Improve prompt run with ⌘1–⌘9 on your own OpenAI key, and Undo steps back through them; they stay off until you turn them on.",
    note: "In a hurry? Turn review off and it pastes right away.",
  },
  {
    title: "It pastes where your cursor was.",
    topic: "the paste",
    art: <SlackWindow pasted />,
    body: "⌥Space or Return pastes the text into the field you were in: the composer, the terminal, the address bar.",
    more: "VoiceToText saves your clipboard, pastes with ⌘V, then puts the clipboard back. macOS calls the permission for that Accessibility; it is also what lets the global shortcut and Esc work anywhere. It is not keylogging.",
    note: "Back to work — you never left the app you were in.",
  },
];

export function Story() {
  return (
    <section className="section section--band" id="how-it-works" aria-labelledby="story-title">
      <div className="wrap">
        <div className="sec-head sec-head--split">
          <p className="kicker kicker--ch">
            <span className="kicker__n" aria-hidden="true">
              01
            </span>
            <span>Chapter one · dictation, in five beats</span>
          </p>
          <h2 id="story-title">What happens when you speak.</h2>
          <p className="lede">
            One sentence, from the moment you press the key to the moment it appears in the field you were already
            typing in. Nothing is staged <span className={styles.keep}>off-screen</span> — this is the whole loop.
          </p>
        </div>

        <ol className={styles.board} data-pause-offscreen>
          {BEATS.map(({ title, topic, art, body, more, note }, i) => (
            <li key={topic} className={styles.panel}>
              <div className={styles.art} aria-hidden="true">
                {art}
              </div>
              <div className={styles.step}>
                <h3>
                  <span className={styles.number} aria-hidden="true">
                    {i + 1}
                  </span>{" "}
                  <span>{title}</span>
                </h3>
                <p>{body}</p>
              </div>
              <details className={styles.more}>
                <summary>
                  More
                  <span className="sr-only">{` about step ${i + 1}, ${topic}`}</span>
                  <Icon name="chevron-down" />
                </summary>
                <p>{more}</p>
                <p className={styles.note}>{note}</p>
              </details>
            </li>
          ))}
        </ol>

        <p className={styles.guide}>
          <Link className="link" href={GUIDE_PATH}>
            Every setting is explained in the Mac setup guide
          </Link>
          .
        </p>
      </div>
    </section>
  );
}
