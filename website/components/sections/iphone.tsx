import Link from "next/link";

import { AppStoreButton } from "@/components/ui/app-store-button";
import { AppStoreQr } from "@/components/ui/app-store-qr";
import { Glyph, type GlyphName } from "@/components/ui/glyph";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { PhoneStage } from "@/components/ui/phone-stage";
import { IPHONE_APP } from "@/lib/app-facts";

import s from "./iphone.module.css";

type Point = { glyph: GlyphName; title: string; body: string };

const POINTS: Point[] = [
  {
    glyph: "record",
    title: "Transcribed on the phone",
    body: `Record a meeting, a lecture or a note to self, or import an audio or video file. ${IPHONE_APP.model} transcribes it on the iPhone in ${IPHONE_APP.languages}, offline after a one-time download of about ${IPHONE_APP.approxDownloadMB}\u00a0MB. The audio stays on the phone.`,
  },
  {
    glyph: "search",
    title: "Search, play back, share",
    body: `Search every transcript, scrub the waveform, play at ${IPHONE_APP.playbackRange}, and share the text or the audio. Stop & Save keeps a recording to transcribe later.`,
  },
  {
    glyph: "summary",
    title: "Summary and action items",
    body: "Optional, with your own OpenAI key. Only the transcript text is sent, and only when you tap one.",
  },
  {
    glyph: "headphones",
    title: "A remote for your Mac",
    body: "Start or stop a recording on your Mac, read and play its conversations, or listen live while it records if the Mac allows it. They connect through your own Tailscale account, built into both apps.",
  },
];

export function IPhone() {
  return (
    <section className="section section--band" id="iphone" aria-labelledby="iphone-title">
      <div className="wrap">
        <div className={s.rig}>
          <div className={s.copy}>
            <div className="sec-head">
              <p className="kicker">Aside &middot; in your pocket</p>
              <h2 id="iphone-title">Now on iPhone.{" "}<br />Transcribed on the phone.</h2>
              <p className="lede">
                Voice to Text for iPhone records what&rsquo;s said in the room and transcribes it with the same
                Parakeet model the Mac app uses by default. It&rsquo;s free on the App Store, with no account,
                and it doubles as a remote for VoiceToText on your Mac.
              </p>
            </div>

            <ul className={s.points} role="list">
              {POINTS.map(({ glyph, title, body }) => (
                <li key={title} className={s.point}>
                  <span className={s.ico} aria-hidden="true"><Glyph name={glyph} /></span>
                  <div>
                    <h3>{title}</h3>
                    <p>{body}</p>
                  </div>
                </li>
              ))}
            </ul>

            <div className={s.cta}>
              <AppStoreQr className={s.qr} />
              <div className={s.get}>
                <div className={s.scan}>
                  <p className={s.scanTitle}>Scan with your iPhone</p>
                  <p>Point the camera here to open the App Store on your phone.</p>
                </div>
                <AppStoreButton placement="home_iphone" />
                <p className={s.meta}>Free &middot; no account &middot; {IPHONE_APP.short}</p>
              </div>
            </div>
            <p className={s.more}>
              <Link className="link" href="/iphone">More about the iPhone app&nbsp;&rarr;</Link>
            </p>
            <p className={s.note}>
              It doesn&rsquo;t type into other iPhone apps. Dictating with <HotkeyCombo /> is on the Mac only.
            </p>
          </div>

          <PhoneStage />
        </div>
      </div>
    </section>
  );
}
