import { Icon } from "@/components/ui/icon";
import { CLOUD_PROVIDERS_OR } from "@/lib/app-facts";
import { SAMPLE_DICTATION } from "@/lib/constants";

import s from "./features.module.css";

/* The privacy chapter's lead figure: your Mac, everything that happens inside
   it, and the few connections that cross its edge. It is one piece of HTML with
   real text, so the type stays readable at every width; container queries in
   features.module.css turn the side-by-side layout into a stacked one. */

const ALT =
  "Your microphone, the speech model and the app you type in are all inside your Mac. In local mode your audio and transcripts stay there. " +
  "Two connections cross its edge by default: a daily update check with GitHub, and a model download from Hugging Face, once per model. " +
  `A third, to ${CLOUD_PROVIDERS_OR} on your own key, is off unless you turn it on.`;

/** Bar heights that rise and fall like a spoken sentence. */
const VOICE = [10, 18, 34, 52, 30, 62, 84, 46, 70, 96, 58, 34, 66, 44, 24, 38, 18, 10];
const MARK = [8, 20, 12, 26, 14, 6];

function Bars({ heights, pitch, width, fade = false, className }: {
  heights: number[];
  pitch: number;
  width: number;
  /** Fades the start in, so the sentence reads left to right. */
  fade?: boolean;
  className: string;
}) {
  const tallest = Math.max(...heights);
  const last = heights.length - 1;
  return (
    <svg className={className} viewBox={`0 0 ${last * pitch + width} ${tallest}`} fill="currentColor">
      {heights.map((h, i) => (
        <rect
          key={i}
          x={i * pitch}
          y={(tallest - h) / 2}
          width={width}
          height={h}
          rx={width / 2}
          opacity={fade ? (0.32 + (0.53 * i) / last).toFixed(2) : undefined}
        />
      ))}
    </svg>
  );
}

function Arrow() {
  return (
    <svg className={s.link} viewBox="0 0 28 10">
      <path d="M1 5h26" />
      <path className={s.linkHead} d="M22.500 .500l4.500 4.500-4.500 4.500" />
    </svg>
  );
}

/* The three wires that cross the edge, drawn for the side-by-side layout only.
   x = 0 is the edge itself. Everything they touch inside the Mac sits at a fixed
   distance from it (see .flow), so the drawing never has to scale. */
function CrossingWires() {
  return (
    <svg className={s.wires} viewBox="-460 0 518 508">
      <path d="M-72 87H52M47.500 82.500l4.500 4.500-4.500 4.500" />
      <path d="M52 157H-360a12 12 0 0 0-12 12v27M-376.500 191.500l4.500 4.500 4.500-4.500" />
      <path className={s.dotted} d="M-444 262V400a12 12 0 0 0 12 12H52" />
      <circle cx="-444" cy="262" r="3.500" />
      {/* again where they pass through the dark frame of the screen */}
      <path className={s.onFrame} d="M-56 87h10M-56 157h10" />
      <path className={`${s.onFrame} ${s.dotted}`} d="M-54 412h10" />
    </svg>
  );
}

export function PrivacyDrawing() {
  return (
    <div className={s.draw} role="img" aria-label={ALT}>
      <div className={s.mac}>
        <p className={s.sideHead}>
          <b>Your Mac</b>
          <span className={s.stays}>
            <svg viewBox="0 0 12 12"><path d="M1.500 6.500l3 3.500 6-8" /></svg>
            Audio and transcripts stay on this side in local mode
          </span>
        </p>
        <div className={s.screen}>
          <div className={s.menubar}>
            <b>Mail</b>
            <span>File</span>
            <span>Edit</span>
            <span>View</span>
            <Bars className={s.menuMark} heights={[6, 13, 9, 16, 6]} pitch={4} width={2} />
          </div>
          <div className={s.flow}>
            <div className={`${s.step} ${s.voice}`}>
              <div className={s.stepArt}>
                <span className={s.mic}><Icon name="mic" /></span>
                <Bars className={s.wave} heights={VOICE} pitch={8} width={4.5} fade />
              </div>
              <b>Your voice</b>
              <span>from your microphone</span>
            </div>
            <Arrow />
            <div className={`${s.step} ${s.model}`}>
              <div className={s.stepArt}>
                <div className={s.modelBox}>
                  <Bars className={s.modelMark} heights={MARK} pitch={8} width={2.4} />
                  <b>Parakeet</b>
                  <span>the default</span>
                </div>
              </div>
              <b>Speech model</b>
              <span>runs on this Mac</span>
            </div>
            <Arrow />
            <div className={`${s.step} ${s.app}`}>
              <div className={s.stepArt}>
                <div className={s.window}>
                  <p className={s.windowBar}><i /><i /><i /><span>New Message</span></p>
                  <p className={s.windowText}>
                    {SAMPLE_DICTATION}<i className={`caret caret--still ${s.caret}`} />
                  </p>
                </div>
              </div>
              <b>Your app</b>
              <span>text pasted at your cursor</span>
            </div>
          </div>
        </div>
        <div className={s.base} />
      </div>

      <div className={s.net}>
        <CrossingWires />
        <p className={s.sideHead}><b>The internet</b></p>
        <div className={`${s.conn} ${s.github}`}>
          <span className={s.gate}>Daily</span>
          <b>GitHub</b>
          <span>Update check. You confirm installs.</span>
        </div>
        <div className={`${s.conn} ${s.huggingFace}`}>
          <span className={s.gate}>Once</span>
          <b>Hugging Face</b>
          <span>Model download, once per model.</span>
        </div>
        <div className={`${s.conn} ${s.nothing}`}>
          <b>Nothing else, by default</b>
          <span>No audio, no account, no telemetry.</span>
        </div>
        <div className={`${s.conn} ${s.cloud}`}>
          <span className={s.gate}><i className={s.switch} />Off</span>
          <b>{CLOUD_PROVIDERS_OR}</b>
          <span>
            <span>Audio, if you pick a cloud model.</span>{" "}
            <span>Text, if you use AI actions (OpenAI).</span>
          </span>
        </div>
      </div>
    </div>
  );
}
