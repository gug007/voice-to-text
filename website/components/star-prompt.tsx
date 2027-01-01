"use client";

import Link from "next/link";
import { useEffect, useState } from "react";

import { ExternalLink } from "@/components/ui/external-link";
import { Glyph } from "@/components/ui/glyph";
import { GUIDE_PATH, REPO_URL } from "@/lib/constants";

const VISIBLE_MS = 10_000;
const TITLE = "Download started.";
const NEXT = "Next: open VoiceToText.dmg and drag the app to Applications.";

const listeners = new Set<() => void>();

/** Called by DownloadButton on a DMG click. It never touches the click itself. */
export function showStarPrompt() {
  listeners.forEach((listener) => listener());
}

/** Says what to do next while the DMG downloads, and asks for a GitHub star. Mounted once in the
 *  root layout, so every download button on a page shares this one note. */
export function StarPrompt() {
  const [shows, setShows] = useState(0);
  const [open, setOpen] = useState(false);
  const [held, setHeld] = useState(false);

  useEffect(() => {
    const show = () => {
      setShows((count) => count + 1);
      setOpen(true);
      setHeld(false);
    };
    listeners.add(show);
    return () => {
      listeners.delete(show);
    };
  }, []);

  // `shows` restarts the countdown when another download click arrives while open.
  useEffect(() => {
    if (!open || held) return;
    const timer = window.setTimeout(() => setOpen(false), VISIBLE_MS);
    return () => window.clearTimeout(timer);
  }, [open, held, shows]);

  const close = () => setOpen(false);

  return (
    <>
      <span className="sr-only" role="status" aria-live="polite">
        {open ? `${TITLE} ${NEXT}` : ""}
      </span>
      {/* Not rendered before the first click, so the copy never ships in the server HTML. */}
      {shows > 0 ? (
        <div
          className={`star-prompt${open ? " is-visible" : ""}`}
          onPointerEnter={() => setHeld(true)}
          onPointerLeave={() => setHeld(false)}
          onFocus={() => setHeld(true)}
          onBlur={(event) => {
            if (!event.currentTarget.contains(event.relatedTarget)) setHeld(false);
          }}
          onKeyDown={(event) => {
            if (event.key === "Escape") close();
          }}
        >
          <p className="star-prompt__text">
            <strong>{TITLE}</strong>
            <span>{NEXT}</span>
          </p>
          <div className="star-prompt__actions">
            <Link
              className="btn btn--primary btn--sm"
              href={`${GUIDE_PATH}#quick-start`}
              data-analytics-event="setup_guide_click"
              data-analytics-placement="post_download"
              onClick={close}
            >
              Setup steps
            </Link>
            <ExternalLink
              className="btn btn--ghost btn--sm"
              href={REPO_URL}
              data-analytics-event="github_outbound"
              data-analytics-placement="post_download"
              onClick={close}
            >
              <Glyph name="star" />
              <span>
                Star<span className="sr-only"> on GitHub</span>
              </span>
            </ExternalLink>
          </div>
          <button type="button" className="star-prompt__close" aria-label="Close this note" onClick={close}>
            &times;
          </button>
        </div>
      ) : null}
    </>
  );
}
