"use client";

import { Fragment, useCallback, useEffect, useRef, useState, type CSSProperties, type MouseEvent } from "react";

import { trackAnalyticsEvent } from "@/components/analytics-events";
import styles from "@/components/demo.module.css";
import { Glyph } from "@/components/ui/glyph";
import { HotkeyCombo } from "@/components/ui/hotkey-combo";
import { Icon } from "@/components/ui/icon";
import {
  DEMO_CHAPTERS,
  DEMO_CUES,
  DEMO_SECONDS,
  DEMO_TAKE,
  DEMO_WORDS,
  REST_CUE_INDEX,
  chapterIndexAt,
  cueIndexAt,
  formatClock,
  keyAt,
  spokenCount,
  type DemoCueMode,
  type DemoKeyLabel,
} from "@/lib/demo-take";

/** The values the markup depends on. Per-frame values (chapter fills) bypass
 *  React and go straight to CSS custom properties. */
type Coarse = {
  cue: number;
  chapter: number;
  key: DemoKeyLabel | null;
  second: number;
  spoken: number;
};

const REST: Coarse = { cue: REST_CUE_INDEX, chapter: -1, key: null, second: 0, spoken: DEMO_WORDS.length };
/** What a phone zooms in on in each chapter (demo.module.css). At rest, the poster shows the review card. */
const CHAPTER_VIEWS = ["document", "recording", "review", "document"] as const;
const TOTAL = formatClock(DEMO_SECONDS);
/** The caption that needs the most room: the CSS reserves its height. */
const LONGEST_CUE = DEMO_CUES.reduce((longest, cue) => {
  const text = cue.text ?? DEMO_TAKE.spoken;
  return text.length > longest.length ? text : longest;
}, "");

const clamp01 = (x: number) => Math.max(0, Math.min(1, x));

function coarseAt(t: number): Coarse {
  const cue = cueIndexAt(t);
  return {
    cue,
    chapter: chapterIndexAt(t),
    key: keyAt(t),
    second: Math.floor(t),
    spoken: DEMO_CUES[cue].mode === "voice" ? spokenCount(t) : 0,
  };
}

function sameCoarse(a: Coarse, b: Coarse): boolean {
  return a.cue === b.cue && a.chapter === b.chapter && a.key === b.key && a.second === b.second && a.spoken === b.spoken;
}

function shouldNotAutoplay(): boolean {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return true;
  const connection = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection;
  return connection?.saveData === true;
}

/** A caption line's text, with each "⌥Space" drawn as a key chip. */
function CueText({ text }: { text: string }) {
  const parts = text.split("⌥Space");
  return (
    <>
      {parts.map((part, i) => (
        <Fragment key={i}>
          {i > 0 && <HotkeyCombo />}
          {part}
        </Fragment>
      ))}
    </>
  );
}

function CueIcon({ mode }: { mode: DemoCueMode }) {
  if (mode === "voice") return <Icon name="mic" />;
  if (mode === "done") return <Glyph name="checkmark" />;
  return <Icon name="keyboard" />;
}

/**
 * The home page's demo: the silent take with no native controls, a keycap
 * badge at each ⌥Space, and under it a chapter bar and a caption line that says
 * what is happening and what was said. Rests on the poster (the review card)
 * with the spoken sentence lit until it plays; plays muted once half of it is
 * on screen, unless the visitor prefers reduced motion or saves data.
 */
export function DemoPlayer() {
  const figureRef = useRef<HTMLElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const fillRefs = useRef<(HTMLSpanElement | null)[]>([]);
  const userPausedRef = useRef(false);
  const autoplayAttemptRef = useRef(false);
  const trackedRef = useRef(false);

  const [coarse, setCoarse] = useState<Coarse>(REST);
  const [playing, setPlaying] = useState(false);

  const sync = useCallback((t: number) => {
    DEMO_CHAPTERS.forEach((ch, i) => {
      const p = clamp01((t - ch.start) / (ch.end - ch.start));
      fillRefs.current[i]?.style.setProperty("--p", p.toFixed(4));
    });
    const next = coarseAt(t);
    setCoarse((prev) => (sameCoarse(prev, next) ? prev : next));
  }, []);

  const play = useCallback((autoplay: boolean) => {
    const video = videoRef.current;
    if (!video) return;
    autoplayAttemptRef.current = autoplay;
    video.play().catch(() => {
      // Autoplay blocked or the source failed: stay on the rest state.
    });
  }, []);

  // Media events are the truth for what is on screen.
  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;
    const onPlaying = () => {
      setPlaying(true);
      if (!trackedRef.current) {
        trackedRef.current = true;
        trackAnalyticsEvent("demo_start", {
          placement: "home_demo",
          event_label: "product_video",
          autoplay: autoplayAttemptRef.current,
        });
      }
    };
    const onPause = () => setPlaying(false);
    const onSeeked = () => sync(video.currentTime);
    video.addEventListener("playing", onPlaying);
    video.addEventListener("pause", onPause);
    video.addEventListener("seeked", onSeeked);
    return () => {
      video.removeEventListener("playing", onPlaying);
      video.removeEventListener("pause", onPause);
      video.removeEventListener("seeked", onSeeked);
    };
  }, [sync]);

  // Per-frame work only while playing.
  useEffect(() => {
    if (!playing) return;
    let id = 0;
    const tick = () => {
      const video = videoRef.current;
      if (video) sync(video.currentTime);
      id = requestAnimationFrame(tick);
    };
    id = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(id);
  }, [playing, sync]);

  // Autoplay with half of the figure in view; pause when it leaves.
  useEffect(() => {
    const figure = figureRef.current;
    const video = videoRef.current;
    if (!figure || !video || typeof IntersectionObserver === "undefined") return;
    const io = new IntersectionObserver(
      ([entry]) => {
        if (entry.intersectionRatio >= 0.5) {
          if (video.paused && !userPausedRef.current && !shouldNotAutoplay()) play(true);
        } else if (!video.paused) {
          video.pause();
        }
      },
      { threshold: [0, 0.5] },
    );
    io.observe(figure);
    return () => io.disconnect();
  }, [play]);

  const togglePlay = () => {
    const video = videoRef.current;
    if (!video) return;
    if (video.paused) {
      userPausedRef.current = false;
      play(false);
    } else {
      userPausedRef.current = true;
      video.pause();
    }
  };

  const seekChapter = (index: number, event: MouseEvent<HTMLButtonElement>) => {
    const video = videoRef.current;
    if (!video) return;
    const ch = DEMO_CHAPTERS[index];
    let t = ch.start;
    if (event.detail > 0) {
      const rect = event.currentTarget.getBoundingClientRect();
      const frac = clamp01((event.clientX - rect.left) / rect.width);
      t = ch.start + frac * (ch.end - ch.start);
    }
    t = Math.min(t, DEMO_TAKE.duration - 0.05);
    video.currentTime = t;
    sync(t);
    userPausedRef.current = false;
    if (video.paused) play(false);
  };

  const cue = DEMO_CUES[coarse.cue];

  return (
    <div className={styles.player} id="watch">
      <figure className={styles.frame} ref={figureRef}>
        <video
          ref={videoRef}
          className={styles.video}
          data-view={CHAPTER_VIEWS[coarse.chapter] ?? "review"}
          width={DEMO_TAKE.width}
          height={DEMO_TAKE.height}
          muted
          playsInline
          loop
          preload="metadata"
          poster={DEMO_TAKE.poster.webp}
        >
          <source src={DEMO_TAKE.src} type="video/mp4" />
        </video>
        <div className={`daylight ${styles.badge}`} aria-hidden="true" data-hidden={coarse.key ? undefined : ""}>
          <kbd>⌥</kbd>
          <kbd>Space</kbd>
          <span className={styles.badgeLabel}>{coarse.key ?? "Start"}</span>
        </div>
        <figcaption className="sr-only">
          Silent screen recording of VoiceToText in {DEMO_TAKE.app}: press Option plus Space, say &ldquo;{DEMO_TAKE.spoken}&rdquo;,
          check the text in the review card, and press Option plus Space again to paste it at the cursor.
        </figcaption>
      </figure>

      <div className={styles.bar}>
        <button
          type="button"
          className={styles.play}
          onClick={togglePlay}
          aria-label={playing ? "Pause demo" : "Play demo"}
        >
          <Glyph name={playing ? "pause" : "play"} />
        </button>
        <div className={styles.chapters} role="group" aria-label="Chapters">
          {DEMO_CHAPTERS.map((ch, i) => (
            <button
              key={ch.label}
              type="button"
              className={styles.chapter}
              style={{ "--g": (ch.end - ch.start).toFixed(2) } as CSSProperties}
              aria-label={`Jump to ${ch.name ?? ch.label}`}
              aria-current={coarse.chapter === i ? "step" : undefined}
              onClick={(event) => seekChapter(i, event)}
            >
              <span className={styles.track}>
                <span
                  className={styles.fill}
                  ref={(el) => {
                    fillRefs.current[i] = el;
                  }}
                />
              </span>
              <span className={styles.chapterLabel}>{ch.label}</span>
            </button>
          ))}
        </div>
        <span className={styles.time}>
          {formatClock(coarse.second)} / {TOTAL}
        </span>
      </div>

      <div className={styles.caption} data-mode={cue.mode} data-longest={LONGEST_CUE} aria-hidden="true">
        <div className={styles.line}>
          <span className={styles.cueIcon}>
            <CueIcon mode={cue.mode} />
          </span>
          <p className={styles.cueText}>
            {cue.mode === "voice" ? (
              DEMO_WORDS.map((word, i) => (
                <span key={i} className={styles.word} data-ahead={i < coarse.spoken ? undefined : ""}>
                  {word}
                  {i < DEMO_WORDS.length - 1 ? " " : ""}
                </span>
              ))
            ) : (
              <CueText text={cue.text ?? ""} />
            )}
          </p>
        </div>
      </div>
    </div>
  );
}
