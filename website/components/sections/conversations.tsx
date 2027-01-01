import Link from "next/link";
import type { CSSProperties, ReactNode } from "react";

import { ConversationMockup } from "@/components/ui/conversation-mockup";
import { APP_LABELS, DIARIZE_MODEL, DIARIZE_MODEL_CLOSES, SPEAKER_MODEL } from "@/lib/app-facts";
import { MEETING_PATH } from "@/lib/seo";
import { REGENERATE_MODEL_COUNT, priceAnHour } from "@/lib/seo-meeting";

import s from "./conversations.module.css";

type Step = {
  title: string;
  body: ReactNode;
  note?: string;
};

const STEPS: Step[] = [
  {
    title: "Start it however you like.",
    body: (
      <>
        Press <em>{APP_LABELS.startConversation}</em> in Conversations, use the menu bar, or set an optional Conversation
        shortcut that works from any app. VoiceToText records your microphone and the call audio your Mac plays,
        so it works with Zoom, Google Meet, Teams, FaceTime, Webex or Discord. No bot joins the call.
      </>
    ),
    note: "Needs Microphone and Screen Recording permission. Screen Recording is how macOS shares call audio — the screen itself is recorded only if you choose Screen\u00a0+\u00a0Audio.",
  },
  {
    title: "Or drop in a file.",
    body: (
      <>
        Choose <em>{APP_LABELS.transcribeFile}</em> or drag one audio or video file onto the pane — MP3, M4A, WAV, AIFF, MP4, MOV
        and the other formats macOS can read.
      </>
    ),
  },
  {
    title: "Transcribed when you stop.",
    body: (
      <>
        On your Mac by default, with its own model setting, so calls can use a different model from dictation.
        Calls over 12 minutes are transcribed in parts of about 10 minutes, each cut at the quietest nearby
        moment. To see who said what, choose {SPEAKER_MODEL.name} for Conversations, or transcribe a saved recording
        again with it: it labels each speaker, and you rename “Speaker 1” to a real name.
      </>
    ),
    note: `Speaker labels need a cloud model. ${SPEAKER_MODEL.name} runs on your ElevenLabs key and costs ${priceAnHour(SPEAKER_MODEL)}; the audio goes to ElevenLabs. ${DIARIZE_MODEL.name} also works until OpenAI closes it on ${DIARIZE_MODEL_CLOSES}.`,
  },
  {
    title: "Summary, action items, or your own prompt.",
    body: (
      <>
        One click writes a summary, or a checklist of action items with an owner and a due date where someone
        actually said them. Tick them off, or copy them as a Markdown checklist. Or type your own instruction,
        like “Rewrite this as meeting minutes” — each recording keeps up to three of those as tabs.
      </>
    ),
    note: "Optional, and off until you add an OpenAI key. The transcript text, not the audio, is sent to OpenAI on your key.",
  },
  {
    title: "Kept in History, on your Mac.",
    body: (
      <>
        Search across transcripts, summaries, action items and speaker names. Star favorites, play the audio
        back, or regenerate a transcript with any of the {REGENERATE_MODEL_COUNT} models that transcribe recordings and keep both versions.
        Audio streams to disk as you record, so if the Mac crashes the call is waiting in History at next
        launch, ready to transcribe.
      </>
    ),
  },
];

/* The two level strips beside the headline: one call on one timeline, so while
   one side talks the other is a row of dots. Drawn once per build from a seeded
   generator, so the server and the browser agree on every bar. */
type Side = "you" | "them";
type Bar = { level: number; loud: boolean };

const BAR_COUNT = 56;
const TURNS: ReadonlyArray<{ side: Side; from: number; to: number }> = [
  { side: "you", from: 0, to: 13 },
  { side: "them", from: 13, to: 25 },
  { side: "you", from: 25, to: 38 },
  { side: "them", from: 38, to: 44 },
  { side: "them", from: 44, to: BAR_COUNT },
];

function levels(side: Side, seed: number): Bar[] {
  let state = seed;
  const random = () => (state = (state * 16807) % 2147483647) / 2147483647;

  return Array.from({ length: BAR_COUNT }, (_, i) => {
    const turn = TURNS.find(({ from, to }) => i >= from && i < to);
    if (turn?.side !== side) return { level: 7 + random() * 4, loud: false };
    // a phrase swells and falls away; the noise on top keeps it from looking drawn
    const swell = Math.sin(Math.PI * (0.1 + (0.82 * (i - turn.from)) / (turn.to - turn.from)));
    return { level: 24 + 74 * swell ** 0.7 * (0.45 + 0.55 * random()), loud: true };
  });
}

const STRIPS: ReadonlyArray<{ label: string; bars: Bar[] }> = [
  { label: "Your voice", bars: levels("you", 11) },
  { label: "Everyone you hear", bars: levels("them", 2029) },
];

type BarVars = CSSProperties & Record<"--level" | "--i", string | number>;
const STRIP_VARS = { "--count": BAR_COUNT } as CSSProperties;

function LevelStrips() {
  return (
    <div className={s.strips} style={STRIP_VARS} aria-hidden="true" data-pause-offscreen>
      {STRIPS.map(({ label, bars }) => (
        <div key={label} className={s.strip}>
          <span className={s.stripLabel}>{label}</span>
          <div className={s.bars}>
            {bars.map(({ level, loud }, i) => (
              <i
                key={i}
                data-loud={loud || undefined}
                style={{ "--level": `${level.toFixed(0)}%`, "--i": i } as BarVars}
              />
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}

export function Conversations() {
  return (
    <section className="section ink" id="conversations" aria-labelledby="conversations-title">
      <div className="wrap">
        <div className={s.opener}>
          <div className="sec-head sec-head--chapter">
            <p className="kicker kicker--ch">
              <span className="kicker__n" aria-hidden="true">02</span>
              <span>Chapter two · calls and recordings</span>
            </p>
            <h2 id="conversations-title">Record the call.{" "}<br />Keep what was decided.</h2>
            <p className="lede">
              Conversations records both sides of a call — your voice and everyone you hear — and turns it into a
              transcript when you stop. It runs on your Mac by default, and nothing joins the meeting.
            </p>
          </div>
          <LevelStrips />
        </div>

        <div className={s.rig}>
          <div className={s.stage}>
            <ConversationMockup paper />
          </div>

          <div>
            <ol className={s.steps}>
              {STEPS.map(({ title, body, note }, i) => (
                <li key={title} className={s.step}>
                  <span className={s.stepN} aria-hidden="true">{String(i + 1).padStart(2, "0")}</span>
                  <div>
                    <h3>{title}</h3>
                    <p>{body}</p>
                    {note ? <p className={s.stepNote}>{note}</p> : null}
                  </div>
                </li>
              ))}
            </ol>

            <p className={s.more}>
              <Link className="link" href={MEETING_PATH}>
                How meeting recording works
              </Link>
              {" "}— permissions, file formats, speaker labels and exactly what is sent where.
            </p>
          </div>
        </div>
      </div>
    </section>
  );
}
