import Image from "next/image";
import Link from "next/link";
import type { ReactNode } from "react";

import { APP_REQUIREMENTS, IPHONE_APP, defaultModel } from "@/lib/app-facts";
import { APP_STORE_URL, GUIDE_PATH, RELEASES_URL } from "@/lib/constants";
import { formatDisplayDate } from "@/lib/pages";
import { formatDmgSize, type LatestRelease } from "@/lib/release";
import { DownloadButton } from "@/components/ui/download-button";
import { ExternalLink } from "@/components/ui/external-link";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { Icon } from "@/components/ui/icon";

import s from "./download.module.css";

/* The bars in the app icon, carried on to both edges of the page. One stroked
   path, wide enough for any screen; the stylesheet crops and fades it. */
const WAVE_HEIGHT = 96;
const WAVE_BARS_PER_SIDE = 124;
const WAVE_PITCH = 14.6;
const WAVE_CLEARANCE = 78; // icon centre to the first bar
const WAVE_WIDTH = 2 * Math.ceil(WAVE_CLEARANCE + WAVE_BARS_PER_SIDE * WAVE_PITCH);

function wavePath(): string {
  let path = "";
  for (let i = 0; i < WAVE_BARS_PER_SIDE; i++) {
    for (const side of [-1, 1]) {
      const x = WAVE_WIDTH / 2 + side * (WAVE_CLEARANCE + i * WAVE_PITCH);
      const swell = Math.abs(Math.sin(i * 0.52 + (side < 0 ? 0.9 : 1.7)));
      const phrase = 0.55 + 0.45 * Math.abs(Math.cos(i * 0.23 + side));
      const distance = Math.min(1, i / 45); // quieter away from the icon
      const length = 1 + swell * phrase * 74 * (1 - distance * 0.45);
      path += `M${x.toFixed(1)} ${((WAVE_HEIGHT - length) / 2).toFixed(1)}v${length.toFixed(1)}`;
    }
  }
  return path;
}

const WAVE_PATH = wavePath();

const INSTALL_STEPS: readonly ReactNode[] = [
  <>Open <em>VoiceToText.dmg</em>.</>,
  <>Drag VoiceToText to <em>Applications</em> and open it.</>,
  <>Allow <em>Microphone</em> and <em>Accessibility</em> when macOS asks. The default model downloads once.</>,
  <>Press <HotkeyCombo /> in any app and start talking.</>,
];

export function Download({ release }: { release: LatestRelease }) {
  return (
    <section
      className={`section ink ${s.closer}`}
      id="download"
      aria-labelledby="download-title"
      data-download-cta
    >
      <div className="wrap">
        <div className={s.top}>
          <div className={s.mark}>
            <div className={s.wave} aria-hidden="true">
              <svg viewBox={`0 0 ${WAVE_WIDTH} ${WAVE_HEIGHT}`}>
                <path d={WAVE_PATH} />
              </svg>
            </div>
            <Image className={s.icon} src="/app-icon.png" width={96} height={96} alt="VoiceToText app icon" />
          </div>
          <p className="kicker kicker--ch">
            <span className="kicker__n" aria-hidden="true">06</span>
            <span>Last beat &middot; the install</span>
          </p>
          <h2 id="download-title">Install it in the time it takes to say so.</h2>
          <p className={`lede ${s.lede}`}>
            Free, source on GitHub, signed and notarized. With the default local model, nothing you said left
            your Mac.
          </p>
          <div className={s.cta}>
            <DownloadButton placement="home_download" />
          </div>
          <p className={s.release}>
            <span>{release.tag} &middot;</span>{" "}
            <span>
              released <time dateTime={release.publishedAt}>{formatDisplayDate(release.publishedAt)}</time>
              <span className={s.sep}> &middot;</span>
            </span>{" "}
            <ExternalLink
              className="link"
              href={release.url}
              data-analytics-event="github_outbound"
              data-analytics-placement="home_download_release"
            >
              Release notes
            </ExternalLink>
          </p>
          <p className={s.needs}>
            <span>{APP_REQUIREMENTS.os} &middot;</span> <span>{APP_REQUIREMENTS.processor} &middot;</span>{" "}
            <span>no account &middot;</span> <span>updates install when you confirm them.</span>
          </p>
          <p className={s.needs}>
            <span>{formatDmgSize(release)} download &middot;</span>{" "}
            <span>on first launch the app also fetches</span>{" "}
            <span>its speech model, about {defaultModel().approxDownloadMB} MB, once.</span>
          </p>
        </div>

        <div className={s.install} id="install">
          <div className={s.installHead}>
            <h3>After you download</h3>
            <p>
              Need it step by step? <Link className="link" href={GUIDE_PATH}>Read the Mac setup guide</Link>.
            </p>
          </div>
          <ol className={s.steps} role="list">
            {INSTALL_STEPS.map((step, i) => (
              <li key={i}>
                <b aria-hidden="true">{i + 1}</b>
                <span>{step}</span>
              </li>
            ))}
          </ol>
        </div>

        <div className={s.fine}>
          <p>
            Served from GitHub Releases. If it isn&rsquo;t for you, drag it to the Trash; its downloaded models and
            History stay in ~/Library/Application Support until you delete them.
          </p>
          <div className={s.elsewhere}>
            <ExternalLink
              className={`link ${s.releases}`}
              href={RELEASES_URL}
              data-analytics-event="github_outbound"
              data-analytics-placement="home_download"
            >
              <Icon name="github" />
              <span>All releases on GitHub</span>
            </ExternalLink>
            <p>
              On iPhone?{" "}
              <ExternalLink
                className="link"
                href={APP_STORE_URL}
                data-analytics-event="app_store_outbound"
                data-analytics-placement="home_download"
              >
                Get Voice to Text for iPhone
              </ExternalLink>
              , free on the App Store, {IPHONE_APP.os}.
            </p>
          </div>
        </div>
      </div>
    </section>
  );
}
