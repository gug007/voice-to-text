// The home page's #demo take: one source for the clip, its timings, the
// chapters and the caption line under it. components/demo-player.tsx reads it
// and lib/seo.ts builds the VideoObject from it, so the page and the JSON-LD
// cannot drift apart. To swap in a new take, see DEMO-TAKE.md.
//
// Every time is in seconds of the clip as it plays (after any speed-up),
// measured frame by frame from public/product-demo.mp4.

export type DemoKeyLabel = "Start" | "Finish" | "Paste";
export type DemoCueMode = "key" | "voice" | "done";

type Span = { start: number; end: number };
type DemoKeyPress = { at: number; label: DemoKeyLabel };
/** `name` is the accessible name when the visible label alone doesn't say it. */
type DemoChapter = Span & { label: string; name?: string };
/** A caption cue. `text` may contain "⌥Space", which renders as a key chip.
 *  A voice cue has no text: it shows the spoken words as karaoke. */
type DemoCue = Span & { mode: DemoCueMode; text?: string };

type Take = {
  src: string;
  poster: { webp: string; jpg: string };
  width: number;
  height: number;
  duration: number;
  /** How much faster than real time the clip plays (1 = real time), as
   *  measured from the HUD clock. */
  speed: number;
  spoken: string;
  /** Where the voice is audible in the HUD's waveform: the karaoke window. */
  speech: { start: number; end: number };
  /** Optional per-word start times for a take where they were measured. When
   *  absent, words are spread across `speech` weighted by length. */
  wordTimes?: readonly number[];
  /** The ⌥Space press that starts, the recording visibly running, the review
   *  card appearing, and the paste. */
  marks: { press: number; recStart: number; finish: number; reviewStart: number; pasteAt: number };
  /** The app the text is pasted into, for the captions, the lede and the JSON-LD. */
  app: string;
  /** The VideoObject's uploadDate: the day this take was shot. */
  uploadDate: string;
};

export const DEMO_TAKE: Take = {
  src: "/product-demo.mp4",
  poster: { webp: "/product-demo-poster.webp", jpg: "/product-demo-poster.jpg" },
  width: 1920,
  height: 1310,
  duration: 14.2,
  speed: 1,
  spoken: "Add a dark mode toggle to the settings page and make sure it remembers the user's choice.",
  speech: { start: 1.9, end: 6.55 },
  marks: { press: 1.0, recStart: 1.3, finish: 7.7, reviewStart: 9.45, pasteAt: 11.9 },
  app: "TextEdit",
  uploadDate: "2026-11-30T00:00:00+04:00",
};

const { marks, duration, speed, app } = DEMO_TAKE;

/** Whole seconds, for the copy, the clock and the JSON-LD. */
export const DEMO_SECONDS = Math.round(duration);

/** "1.7× speed" for the kicker; "played at 1.7× speed" for running prose. */
export const DEMO_SPEED_LABEL = speed === 1 ? "real time" : `${speed}× speed`;
export const DEMO_SPEED_PHRASE = speed === 1 ? "in real time" : `played at ${DEMO_SPEED_LABEL}`;

/** The key badge shows for this long after each press. */
const KEY_BADGE_SECONDS = 0.9;

const DEMO_KEYS: readonly DemoKeyPress[] = [
  { at: marks.press, label: "Start" },
  { at: marks.finish, label: "Finish" },
  { at: marks.pasteAt, label: "Paste" },
];

export const DEMO_CHAPTERS: readonly DemoChapter[] = [
  { label: "⌥Space", name: "the key press", start: 0, end: marks.recStart },
  { label: "Speak", start: marks.recStart, end: marks.reviewStart },
  { label: "Review", start: marks.reviewStart, end: marks.pasteAt },
  { label: "Pasted", start: marks.pasteAt, end: duration },
];

// "⌥Space starts recording." stays up until just before the first word.
const voiceFrom = Math.min(marks.recStart + 0.5, DEMO_TAKE.speech.start);

export const DEMO_CUES: readonly DemoCue[] = [
  { start: 0, end: marks.press, mode: "key", text: `The cursor is in a ${app} document. Press ⌥Space.` },
  { start: marks.press, end: voiceFrom, mode: "key", text: "⌥Space starts recording." },
  { start: voiceFrom, end: marks.reviewStart, mode: "voice" },
  { start: marks.reviewStart, end: marks.pasteAt, mode: "key", text: "The review card shows the text. ⌥Space pastes it." },
  { start: marks.pasteAt, end: duration, mode: "done", text: `Pasted at the cursor in ${app}.` },
];

/** The cue that rests under the poster frame: the voice cue, fully lit. */
export const REST_CUE_INDEX = DEMO_CUES.findIndex((cue) => cue.mode === "voice");

export const DEMO_WORDS: readonly string[] = DEMO_TAKE.spoken.split(" ");

function spreadWordTimes(words: readonly string[], start: number, end: number): number[] {
  const weights = words.map((word) => word.length + 2);
  const total = weights.reduce((sum, w) => sum + w, 0);
  let acc = 0;
  return weights.map((w) => {
    const t = start + (acc / total) * (end - start);
    acc += w;
    return t;
  });
}

const DEMO_WORD_TIMES: readonly number[] =
  DEMO_TAKE.wordTimes && DEMO_TAKE.wordTimes.length === DEMO_WORDS.length
    ? DEMO_TAKE.wordTimes
    : spreadWordTimes(DEMO_WORDS, DEMO_TAKE.speech.start, DEMO_TAKE.speech.end);

/** How many words have been said by time `t`. */
export function spokenCount(t: number): number {
  if (t >= DEMO_TAKE.speech.end) return DEMO_WORDS.length;
  let n = 0;
  while (n < DEMO_WORD_TIMES.length && t >= DEMO_WORD_TIMES[n]) n++;
  return n;
}

/** The span `t` falls in; past the end, the last one. */
function spanIndexAt(spans: readonly Span[], t: number): number {
  const i = spans.findIndex((span) => t >= span.start && t < span.end);
  return i === -1 ? spans.length - 1 : i;
}

export const cueIndexAt = (t: number) => spanIndexAt(DEMO_CUES, t);
export const chapterIndexAt = (t: number) => spanIndexAt(DEMO_CHAPTERS, t);

export function keyAt(t: number): DemoKeyLabel | null {
  return DEMO_KEYS.find((k) => t >= k.at && t < k.at + KEY_BADGE_SECONDS)?.label ?? null;
}

/** "0:04" style, whole seconds. */
export function formatClock(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}

/** The VideoObject's name and description (lib/seo.ts). */
export const DEMO_VIDEO_NAME = `VoiceToText for Mac — one dictation in ${app}, start to paste`;
export const DEMO_VIDEO_DESCRIPTION =
  `A silent ${DEMO_SECONDS}-second screen recording, ${DEMO_SPEED_PHRASE}: ` +
  `VoiceToText dictates a to-do into a ${app} document. ` +
  `Press ⌥Space, speak, check the text in the review card, and press ⌥Space again to paste it at the cursor.`;

/** ISO 8601 duration for JSON-LD, rounded to the second ("PT13S"). */
export const DEMO_ISO_DURATION = `PT${DEMO_SECONDS}S`;
