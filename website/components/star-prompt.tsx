"use client";

import { useEffect, useState } from "react";

import { ExternalLink } from "@/components/ui/external-link";
import { Glyph } from "@/components/ui/glyph";
import { REPO_URL } from "@/lib/constants";

const VISIBLE_MS = 10_000;
const TITLE = "Download started";
const ASK = "While you wait, a GitHub star helps others find it.";

const listeners = new Set<() => void>();

/** Called by DownloadButton on a DMG click. It never touches the click itself. */
export function showStarPrompt() {
  listeners.forEach((listener) => listener());
}

/** Asks for a GitHub star while the DMG downloads. Mounted once in the root
 *  layout, so every download button on a page shares this one note. */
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
        {open ? `${TITLE}. ${ASK}` : ""}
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
            <span>{ASK}</span>
          </p>
          <ExternalLink
            className="btn btn--primary btn--sm star-prompt__star"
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
          <button type="button" className="star-prompt__close" aria-label="Dismiss star request" onClick={close}>
            &times;
          </button>
        </div>
      ) : null}
    </>
  );
}
