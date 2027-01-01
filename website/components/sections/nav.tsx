import Image from "next/image";
import Link from "next/link";

import { DMG_URL, GUIDE_PATH } from "@/lib/constants";
import { navCurrent } from "@/lib/nav-current";
import { DownloadButton } from "@/components/ui/download-button";
import { GitHubStarButton } from "@/components/github-star-button";
import { MobileNav } from "@/components/mobile-nav";
import { ThemeToggle } from "@/components/theme-toggle";

/* The desktop bar has no room for a tenth item: measured at 1181-1440px, adding
 * one drops the gap between the link row and the right-hand cluster from 51px to
 * 17px and pushes that cluster 49px past the page grid. The drawer has the room,
 * so a `drawerOnly` link lives there alone, under the label the bar would have
 * used. The drawer is also what phone visitors see, hence the iPhone link. */
const onBar = <T extends object>(links: readonly T[]) => links.filter((link) => !("drawerOnly" in link));

/* Listed in the order the sections appear in the document, so the nav reads as
 * a table of contents rather than jumping the visitor back and forth. */
const HASH_LINKS = [
  { href: "#demo", label: "Demo" },
  { href: "#how-it-works", label: "How it works" },
  { href: "#features", label: "Privacy" },
  { href: "#models", label: "Models" },
] as const;

/* One label set for both navs — MobileNav renders these same arrays, so the
 * desktop bar and the mobile drawer cannot drift into two site maps. */
const ROUTE_LINKS = [
  { href: "/iphone", label: "iPhone app", drawerOnly: true },
  { href: GUIDE_PATH, label: "Guide" },
  { href: "/offline-speech-to-text-mac", label: "Offline" },
  { href: "/meeting-recording", label: "Meetings" },
  { href: "/compare", label: "Compare" },
  { href: "/voice-to-text-for-coding", label: "Coding", drawerOnly: true },
] as const;

type NavProps = {
  /**
   * Prefix applied to in-page hash links. Empty on the home page (so links stay
   * same-document); "/" on sub-pages so the same anchors resolve to the home page.
   */
  linkPrefix?: string;
  /** Current route path; marks the matching nav item with aria-current="page". */
  current?: string;
  /** Path of the section this page belongs to, e.g. "/compare"; marks its nav item with aria-current="true". */
  parent?: string;
};

export function Nav({ linkPrefix = "", current, parent }: NavProps) {
  return (
    <header className="nav" id="nav" data-scrolled="false">
      <div className="wrap nav__in">
        <a className="brand" href={`${linkPrefix}#top`} aria-label="VoiceToText home">
          {/* Eager, not preloaded: the 26px mark is never the LCP element. */}
          <Image className="brand__mark" src="/app-icon.png" width={26} height={26} alt="" loading="eager" />
          <span>VoiceToText</span>
        </a>
        <nav className="nav__links nav__primary" aria-label="Sections">
          {HASH_LINKS.map(({ href, label }) => (
            <a key={href} href={`${linkPrefix}${href}`}>{label}</a>
          ))}
          {onBar(ROUTE_LINKS).map(({ href, label }) => (
            <Link key={href} href={href} aria-current={navCurrent(href, current, parent)}>
              {label}
            </Link>
          ))}
          <GitHubStarButton placement="desktop_nav" />
        </nav>
        <div className="nav__right">
          {/* No-JS chrome only: the noscript block in app/layout.tsx swaps this in
              below 1181px, where the hamburger cannot open without JavaScript. */}
          <nav className="nav__fallback" aria-label="Quick links">
            <Link href={GUIDE_PATH}>Guide</Link>
            <Link href="/meeting-recording">Meetings</Link>
            <a
              className="btn btn--primary btn--sm"
              href={DMG_URL}
              data-analytics-event="download_click"
              data-analytics-placement="nav_fallback"
            >
              Download free
            </a>
          </nav>
          <MobileNav
            current={current}
            parent={parent}
            links={HASH_LINKS}
            routes={ROUTE_LINKS}
            linkPrefix={linkPrefix}
          />
          <ThemeToggle />
          {/* Also the only CTA an iPad sees between 641 and 1180px, so it gets
              the "Send to your Mac" swap too. */}
          <DownloadButton
            placement="desktop_nav"
            size="md"
            className="btn--sm"
            icon={false}
            label={<>Download for Mac <span className="btn__k">free</span></>}
          />
        </div>
      </div>
    </header>
  );
}
