import type { ReactNode } from "react";

import { ExternalLink } from "@/components/ui/external-link";
import { Glyph, type GlyphName } from "@/components/ui/glyph";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { BUILT_IN_ACTIONS } from "@/lib/app-facts";
import { INTEGRATION_URL } from "@/lib/constants";
import { REGENERATE_MODEL_COUNT } from "@/lib/seo-meeting";
import { countWord } from "@/lib/seo";

type App = {
  name: string;
  /** Two-character monogram shown in the tile. */
  mark: string;
};

// 23 apps plus the closing "anywhere ⌘V pastes" tile: 24 fills whole rows of
// 6 and 4, the grid's two column counts (phones flow the tiles as pills).
const APPS: App[] = [
  { name: "Slack", mark: "Sl" },
  { name: "Mail", mark: "Ma" },
  { name: "Notes", mark: "No" },
  { name: "Notion", mark: "Nt" },
  { name: "Obsidian", mark: "Ob" },
  { name: "Bear", mark: "Be" },
  { name: "Pages", mark: "Pa" },
  { name: "Google Docs", mark: "GD" },
  { name: "Microsoft Word", mark: "W" },
  { name: "Messages", mark: "Ms" },
  { name: "Gmail", mark: "Gm" },
  { name: "Outlook", mark: "Ou" },
  { name: "WhatsApp", mark: "Wa" },
  { name: "Discord", mark: "Dc" },
  { name: "Linear", mark: "Li" },
  { name: "Safari", mark: "Sf" },
  { name: "Chrome", mark: "Cr" },
  { name: "ChatGPT", mark: "GP" },
  { name: "Claude.ai", mark: "Cl" },
  { name: "Cursor", mark: "Cu" },
  { name: "VS Code", mark: "VS" },
  { name: "Xcode", mark: "Xc" },
  { name: "Terminal", mark: ">_" },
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
    body: "Your conversations, favorites and latest 200 dictations stay on your Mac. Search transcripts, summaries, action items and speaker names.",
  },
  {
    glyph: "versions",
    title: "Regenerate, keep both",
    body: `Re-run any saved recording with another of the ${REGENERATE_MODEL_COUNT} models that transcribe recordings. Each version stays side by side.`,
  },
  {
    glyph: "sparkles",
    title: "AI actions",
    body: `${BUILT_IN_ACTIONS.slice(0, 3).join(", ")} and ${countWord(BUILT_IN_ACTIONS.length - 3).toLowerCase()} more, plus your own — ⌘1–⌘9 in the review panel. Off until you switch them on in Settings → Actions and add an OpenAI key.`,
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

export function Everywhere() {
  return (
    <section className="section" id="everywhere" aria-labelledby="everywhere-title">
      <div className="wrap">
        <div className="sec-head">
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

        <ul className="apps apps--tiles" role="list">
          {APPS.map(({ name, mark }) => (
            <li className="app" key={name}>
              <span className="app__i" aria-hidden="true">{mark}</span>
              {name}
            </li>
          ))}
          <li className="app app--any">
            <span className="app__i" aria-hidden="true">⌘V</span>
            Any text field
          </li>
        </ul>
        <p className="apps__foot">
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
