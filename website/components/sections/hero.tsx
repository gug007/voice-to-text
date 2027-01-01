import { HeroStage } from "@/components/hero-stage";
import { AppStoreButton, GET_IPHONE_APP } from "@/components/ui/app-store-button";
import { DownloadButton, SendToMacButton } from "@/components/ui/download-button";
import { ExternalLink } from "@/components/ui/external-link";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { Icon } from "@/components/ui/icon";
import { WaveBars } from "@/components/ui/wave-bars";
import { APP_NEEDS, APP_REQUIREMENTS } from "@/lib/app-facts";
import { DEMO_SECONDS } from "@/lib/demo-take";
import type { LatestRelease } from "@/lib/release";

import s from "./hero.module.css";

const DEMO_LABEL = `Watch the ${DEMO_SECONDS}-second demo`;

/** "2026-09-22" → "Sep 22, 2026": short enough to keep the release line on one row on a phone. */
function shortDate(iso: string): string {
  return new Intl.DateTimeFormat("en-US", { year: "numeric", month: "short", day: "numeric", timeZone: "UTC" }).format(
    new Date(`${iso}T00:00:00Z`),
  );
}

/** Both sets of buttons are in the HTML and CSS shows one, from the `data-device`
 *  that themeInitScript puts on <html> before first paint. An iPhone therefore
 *  never sees the buttons change, and everyone else, crawlers and visitors
 *  without JavaScript included, gets the Mac download. `.hero__cta` stays on the
 *  outer box, which is always visible: the sticky bar measures it. */
function HeroCta() {
  return (
    <div className="hero__cta">
      <div className={s.ctaMac}>
        <DownloadButton placement="home_hero" />
        <a className="btn btn--ghost btn--lg" href="#watch">
          <span>{DEMO_LABEL}</span>
        </a>
      </div>
      <div className={s.ctaIPhone}>
        <AppStoreButton placement="home_hero" label={GET_IPHONE_APP} />
        <SendToMacButton placement="home_hero" variant="ghost" label="Send the Mac app to your Mac" />
        <p className={s.ctaNote}>
          The iPhone app records and transcribes. It doesn’t type into other apps.
        </p>
        <a className={s.ctaDemo} href="#watch">
          {DEMO_LABEL}
        </a>
      </div>
    </div>
  );
}

/** The five things a visitor checks before downloading. Only the last one is a link. */
function Facts() {
  return (
    <ul className={s.facts} role="list">
      <li>
        <b>Free</b>
        <span>Source on GitHub</span>
      </li>
      <li>
        <b>Offline by default</b>
        <span>After one download</span>
      </li>
      <li>
        <b>No account</b>
        <span>No app telemetry</span>
      </li>
      <li className={s.factWide}>
        <b>macOS {parseInt(APP_REQUIREMENTS.minMacOS, 10)}+</b>
        <span>{APP_REQUIREMENTS.processor}, signed &amp; notarized</span>
      </li>
      <li>
        <a href="#iphone">
          <b>
            <u>Also on iPhone</u>
            <Icon name="arrow-right" />
          </b>
          <span>Free on the App Store</span>
        </a>
      </li>
    </ul>
  );
}

export function Hero({ release }: { release: LatestRelease }) {
  return (
    <section className="hero hero--stage" id="top" aria-labelledby="hero-title">
      <div className="hero__top">
        <WaveBars />
        <div className="hero__content">
          <h1 id="hero-title" className="hero__title">
            <span className="hero__keep">Voice to text</span> <span className="hero__keep">for Mac.</span>{" "}
            <br />
            <span className="hero__title-accent">Speak. It types. Anywhere.</span>
          </h1>
          <p className="hero__sub">
            Press <HotkeyCombo /> in any app, speak, and your words are pasted at your cursor. Record a call or
            drop in a file to get a transcript, plus optional AI summaries and action items.
          </p>
          <HeroCta />
          <p className={s.needs}>{APP_NEEDS}</p>
          <p className="hero__release">
            <span>{release.tag}</span>
            <span aria-hidden="true">&middot;</span>
            <span>
              Released <time dateTime={release.publishedAt}>{shortDate(release.publishedAt)}</time>
            </span>
            <span aria-hidden="true">&middot;</span>
            <ExternalLink
              className="link"
              href={release.url}
              data-analytics-event="github_outbound"
              data-analytics-placement="home_hero_release"
            >
              Release notes
            </ExternalLink>
          </p>
        </div>
      </div>

      <div className={s.below}>
        <HeroStage />
        <Facts />
      </div>
    </section>
  );
}
