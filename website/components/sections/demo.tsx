import { DemoPlayer } from "@/components/demo-player";
import { DEMO_SPEED_LABEL, DEMO_SPEED_PHRASE, DEMO_TAKE } from "@/lib/demo-take";

export function Demo() {
  return (
    <section className="section" id="demo" aria-labelledby="demo-title">
      <div className="wrap">
        <div className="sec-head">
          <p className="kicker">Interlude &middot; one take, {DEMO_SPEED_LABEL}</p>
          <h2 id="demo-title">One dictation, start to paste.</h2>
          <p className="lede">
            A screen recording of VoiceToText in {DEMO_TAKE.app}, {DEMO_SPEED_PHRASE}: press ⌥Space,
            speak, check the text, paste. The clip is silent, so the line under it shows what was said.
          </p>
        </div>

        <DemoPlayer />
      </div>
    </section>
  );
}
