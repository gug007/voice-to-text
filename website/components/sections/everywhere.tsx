import { Fragment, type ReactNode } from "react";

import { ExternalLink } from "@/components/ui/external-link";
import { Glyph, type GlyphName } from "@/components/ui/glyph";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { BUILT_IN_ACTIONS } from "@/lib/app-facts";
import { INTEGRATION_URL, SAMPLE_DICTATION } from "@/lib/constants";
import { REGENERATE_MODEL_COUNT } from "@/lib/seo-meeting";
import { countWord } from "@/lib/seo";

import s from "./everywhere.module.css";

const APPS = [
  "Slack", "Mail", "Notes", "Notion", "Obsidian", "Bear", "Pages", "Google Docs", "Microsoft Word",
  "Messages", "Gmail", "Outlook", "WhatsApp", "Discord", "Linear", "Safari", "Chrome", "ChatGPT",
  "Claude.ai", "Cursor", "VS Code", "Xcode", "Terminal",
];

type BuiltIn = {
  glyph: GlyphName;
  title: string;
  body: ReactNode;
};

const BUILT_INS: BuiltIn[] = [
  {
    glyph: "search",
    title: "History, searchable",
    body: "Your conversations, favorites and latest 200 dictations stay on your Mac, plus the text of up to 1,000 older ones. Search transcripts, summaries, action items and speaker names.",
  },
  {
    glyph: "versions",
    title: "Regenerate, keep both",
    body: `Re-run any recording that still has its audio with another of the ${REGENERATE_MODEL_COUNT} models that transcribe recordings. Each version stays side by side.`,
  },
  {
    glyph: "sparkles",
    title: "AI actions",
    body: `${BUILT_IN_ACTIONS.slice(0, 3).join(", ")} and ${countWord(BUILT_IN_ACTIONS.length - 3).toLowerCase()} more, plus your own — ⌘1–⌘9 in the review panel. Off until you switch them on in Settings\u00a0→\u00a0Actions and add an OpenAI key.`,
  },
  {
    glyph: "terminal",
    title: "Automation",
    body: (
      <>
        <code>open -g voicetotext://toggle</code> starts or stops dictation from Raycast, Shortcuts, Stream Deck
        or a script.{" "}
        <ExternalLink
          className="link"
          href={INTEGRATION_URL}
          data-analytics-event="github_outbound"
          data-analytics-placement="everywhere_automation"
        >
          URL commands
        </ExternalLink>
      </>
    ),
  },
  {
    glyph: "menubar",
    title: "Menu bar and Dock",
    body: "Start dictation or a recording from the menu bar. Hide the Dock icon to run menu-bar-only; it opens at login unless you turn that off.",
  },
  {
    glyph: "headphones",
    title: "Survives mic switches",
    body: "If AirPods or another mic reconnects mid-dictation, capture restarts on its own. If it can’t, what you said is still transcribed.",
  },
  {
    glyph: "update",
    title: "One-click updates",
    body: "Checks GitHub Releases at launch and once a day. You confirm each install, or skip that version.",
  },
  {
    glyph: "contrast",
    title: "Light, Dark or System",
    body: "Follow macOS or pick one. The recording HUD follows too.",
  },
];

/** One dictated line, with the cursor where the paste left it. */
function Said({ children }: { children: string }) {
  return <span className={s.said}>{children}<i className={`caret caret--still ${s.caret}`} /></span>;
}

function TitleBar({ children }: { children: string }) {
  return <div className={s.bar}><i /><i /><i /><span className={s.title}>{children}</span></div>;
}

function TerminalWindow() {
  return (
    <div className={`ink ${s.win}`} aria-hidden="true">
      <TitleBar>release-notes</TitleBar>
      <pre className={s.terminal}>
        {"$ git status --short\n M notes.md\n M links.md\n$ git add .\n$ git commit -m \""}
        <Said>Rewrite the release notes in plain words, and fix the two broken links</Said>
        {"\""}
      </pre>
    </div>
  );
}

function ChatWindow() {
  return (
    <div className={s.win} aria-hidden="true">
      <TitleBar>Design team</TitleBar>
      <div className={s.chat}>
        <div className={s.message}>
          <i>K</i>
          <b>Kavi</b>
          <span>What’s left before we send this out?</span>
        </div>
        <div className={s.composer}>
          <Said>{SAMPLE_DICTATION}</Said>
          <span className={s.send}>
            <svg width="17" height="17" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
              <path d="M8 13V3M4 7l4-4 4 4" />
            </svg>
          </span>
        </div>
      </div>
    </div>
  );
}

function SpreadsheetWindow() {
  return (
    <div className={s.win} aria-hidden="true">
      <TitleBar>Launch plan</TitleBar>
      <div className={s.sheet}>
        <span className={s.label} />
        <span className={s.label}>A</span>
        <span className={s.label}>B</span>
        <span className={s.label}>C</span>

        <span className={s.label}>1</span>
        <span className={s.field}>Owner</span>
        <span className={s.field}>Next step</span>
        <span className={s.field}>Due</span>

        <span className={s.label}>2</span>
        <span>Maya</span>
        <span>Check the budget numbers</span>
        <span>Tuesday</span>

        <span className={s.label}>3</span>
        <span>Dev</span>
        <span className={s.cell}><Said>Send the new screenshots to Sam</Said></span>
        <span>Friday</span>

        <span className={s.label}>4</span>
        <span>Sam</span>
        <span />
        <span />
      </div>
    </div>
  );
}

function BrowserWindow() {
  return (
    <div className={s.win} aria-hidden="true">
      <div className={`${s.bar} ${s.browserBar}`}>
        <i /><i /><i />
        <div className={s.address}>
          <Glyph name="search" />
          <Said>quiet cafes near the station open late</Said>
        </div>
      </div>
      <div className={s.page}>
        <div className={s.lines}><i /><i /><i /><i /><i /></div>
        <i className={s.picture} />
      </div>
    </div>
  );
}

const PLACES = [
  { app: "Terminal", spot: "a commit message", Window: TerminalWindow },
  { app: "Chat", spot: "a reply in the composer", Window: ChatWindow },
  { app: "Spreadsheet", spot: "a single cell", Window: SpreadsheetWindow },
  { app: "Browser", spot: "the address bar", Window: BrowserWindow },
];

export function Everywhere() {
  return (
    <section className="section" id="everywhere" aria-labelledby="everywhere-title">
      <div className="wrap">
        <div className="sec-head sec-head--split">
          <p className="kicker kicker--ch">
            <span className="kicker__n" aria-hidden="true">05</span>
            <span>Chapter five · no integrations required</span>
          </p>
          <h2 id="everywhere-title">If you can paste there,{" "}<br />you can dictate there.</h2>
          <p className="lede">
            There is no plugin list and no per-app setup. VoiceToText pastes the text at your cursor with a standard
            ⌘V, then puts your clipboard back the way it was. These are just places people use it.
          </p>
        </div>

        <ul className={s.places} role="list">
          {PLACES.map(({ app, spot, Window }) => (
            <li key={app}>
              <Window />
              <p className={s.caption}><b>{app}</b> {spot}</p>
            </li>
          ))}
        </ul>

        <ul className={s.names} role="list">
          {APPS.map((name, i) => (
            <Fragment key={name}>
              <li>{name}{i < APPS.length - 1 ? "," : null}</li>{" "}
            </Fragment>
          ))}
          <li className={s.any}>and any text field that takes ⌘V.</li>
        </ul>
        <p className={s.rule}>
          <b>Anywhere ⌘V pastes text.</b> Address bars, commit messages, chat composers, spreadsheet cells — press{" "}
          <HotkeyCombo /> and the words land at your cursor. A field that blocks pasting won’t take them.
        </p>

        <div className="builtin">
          <h3 className="builtin__title">Built in, nothing to install</h3>
          <ul className="builtin__grid" role="list">
            {BUILT_INS.map(({ glyph, title, body }) => (
              <li className="builtin__item" key={title}>
                <span className="builtin__ico" aria-hidden="true"><Glyph name={glyph} /></span>
                <h4>{title}</h4>
                <p>{body}</p>
              </li>
            ))}
          </ul>
        </div>
      </div>
    </section>
  );
}
