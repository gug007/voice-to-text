"use client";

import { useEffect, useRef, useState, useSyncExternalStore } from "react";

import { HudPill } from "@/components/ui/hud-pill";
import { WindowDots } from "@/components/ui/window-dots";

import s from "./hero-stage.module.css";

const TRANSCRIPT = "Ship the release notes on Thursday, then ping design for the final screenshots.";

const TICK_MS = 300;

type Phase = "idle" | "rec" | "transcribing" | "pasted";

// Ticks spent in each phase: ~9 s per loop.
const SCHEDULE: ReadonlyArray<readonly [Phase, number]> = [
  ["idle", 5],
  ["rec", 12],
  ["transcribing", 3],
  ["pasted", 10],
];

type Cycle = { step: number; ticks: number };

const INITIAL: Cycle = { step: 1, ticks: 0 };
// Under reduced motion the stage rests on the result: the text pasted in place.
const SETTLED: Cycle = { step: SCHEDULE.findIndex(([phase]) => phase === "pasted"), ticks: 0 };

function advance({ step, ticks }: Cycle): Cycle {
  if (ticks + 1 < SCHEDULE[step][1]) return { step, ticks: ticks + 1 };
  return { step: (step + 1) % SCHEDULE.length, ticks: 0 };
}

const STEPS: ReadonlyArray<{ label: string; phases: readonly Phase[] }> = [
  { label: "Press ⌥Space", phases: ["idle"] },
  { label: "Speak", phases: ["rec", "transcribing"] },
  { label: "Pasted at your cursor", phases: ["pasted"] },
];

const MENUS = ["File", "Edit", "View", "Mailbox", "Message", "Format", "Window", "Help"];

// The wallpaper: the page's sound wave as four large, soft swells, back to front.
const WALL = { width: 1100, height: 456 };
const WALL_STEP = 20;

function swellPath(y: number, height: number, length: number, phase: number): string {
  const points: string[] = [];
  // starts and ends outside the picture, so the outline's sides never show
  for (let x = -WALL_STEP; x <= WALL.width + WALL_STEP; x += WALL_STEP) {
    const drift = 0.72 + 0.28 * Math.sin(x / 260 + phase);
    points.push(`${x} ${(y + height * Math.sin((x / length) * 2 * Math.PI + phase) * drift).toFixed(1)}`);
  }
  return `M${points.join("L")}V${WALL.height + 40}H${-WALL_STEP}z`;
}

const SWELLS = [
  { y: 150, height: 74, length: 1180, phase: 2.5, opacity: 0.13 },
  { y: 236, height: 84, length: 980, phase: 0.7, opacity: 0.11 },
  { y: 322, height: 66, length: 1120, phase: 3.7, opacity: 0.1 },
  { y: 398, height: 46, length: 860, phase: 1.5, opacity: 0.09 },
].map(({ y, height, length, phase, opacity }, i) => ({
  id: `hero-swell-${i}`,
  d: swellPath(y, height, length, phase),
  top: y - height,
  bottom: y + height + 150,
  opacity,
}));

const REDUCED_MOTION_QUERY = "(prefers-reduced-motion: reduce)";

function subscribeReducedMotion(notify: () => void): () => void {
  const media = window.matchMedia(REDUCED_MOTION_QUERY);
  media.addEventListener("change", notify);
  return () => media.removeEventListener("change", notify);
}

function Wallpaper() {
  return (
    <svg
      className={s.wallpaper}
      viewBox={`0 0 ${WALL.width} ${WALL.height}`}
      preserveAspectRatio="xMidYMid slice"
    >
      <defs>
        {SWELLS.map(({ id, top, bottom, opacity }) => (
          <linearGradient key={id} id={id} gradientUnits="userSpaceOnUse" x1="0" y1={top} x2="0" y2={bottom}>
            <stop offset="0" stopColor="#fff" stopOpacity={opacity} />
            <stop offset="1" stopColor="#fff" stopOpacity="0" />
          </linearGradient>
        ))}
      </defs>
      {SWELLS.map(({ id, d }) => (
        <path key={id} d={d} fill={`url(#${id})`} />
      ))}
    </svg>
  );
}

function MenuBar() {
  return (
    <div className={s.menubar}>
      <span className={s.menus}>
        <b>Mail</b>
        {MENUS.map((menu) => (
          <span key={menu}>{menu}</span>
        ))}
      </span>
      <span className={s.status}>
        {/* the app's own item: the `waveform` symbol */}
        <svg className={s.appIcon} width="17" height="16" viewBox="0 0 17 16">
          <path strokeWidth="1.7" d="M1.5 7v2M4.3 4.8v6.4M7.1 2v12M9.9 5.2v5.6M12.7 3.4v9.2M15.5 6.8v2.4" />
        </svg>
        <svg width="26" height="13" viewBox="0 0 26 13">
          <rect x=".75" y=".75" width="21.5" height="11.5" rx="3.4" strokeWidth="1.1" opacity=".6" />
          <rect x="2.6" y="2.6" width="14.5" height="7.8" rx="1.8" fill="currentColor" stroke="none" />
          <path d="M24.3 4.9v3.2" opacity=".6" />
        </svg>
        <svg width="17" height="13" viewBox="0 0 17 13">
          <path d="M1.4 4.6a10 10 0 0 1 14.2 0M4 7.4a6.3 6.3 0 0 1 9 0" />
          <circle cx="8.5" cy="10.8" r="1.1" fill="currentColor" stroke="none" />
        </svg>
        <svg width="16" height="14" viewBox="0 0 16 14">
          <rect x=".9" y=".9" width="14.2" height="5" rx="2.5" strokeWidth="1.3" />
          <circle cx="12.4" cy="3.4" r="1.5" fill="currentColor" stroke="none" />
          <rect x=".9" y="8.1" width="14.2" height="5" rx="2.5" strokeWidth="1.3" />
          <circle cx="3.6" cy="10.6" r="1.5" fill="currentColor" stroke="none" />
        </svg>
        <span>Wed 9:41 AM</span>
      </span>
    </div>
  );
}

/**
 * Hero product stage: a Mac desktop with a Mail compose window and the app's
 * floating HUD, cycling record → transcribe → paste. The review panel is left
 * out on purpose (the owner's call), though the app shows it by default.
 * Decorative and aria-hidden; the story section below says the same in text.
 * The desktop has a fixed height in every phase, so nothing around it moves.
 */
export function HeroStage() {
  const reducedMotion = useSyncExternalStore(
    subscribeReducedMotion,
    () => window.matchMedia(REDUCED_MOTION_QUERY).matches,
    () => false,
  );
  const [cycle, setCycle] = useState<Cycle>(INITIAL);
  const [onScreen, setOnScreen] = useState(true);
  const rootRef = useRef<HTMLDivElement>(null);

  // Stop ticking while the stage is scrolled away; CSS loops pause through
  // `data-pause-offscreen`, this pauses the state machine the same way.
  useEffect(() => {
    const el = rootRef.current;
    if (!el || typeof IntersectionObserver === "undefined") return;
    const io = new IntersectionObserver(([entry]) => setOnScreen(entry.isIntersecting), { rootMargin: "120px 0px" });
    io.observe(el);
    return () => io.disconnect();
  }, []);

  useEffect(() => {
    if (reducedMotion || !onScreen) return;
    const id = window.setInterval(() => {
      if (!document.hidden) setCycle(advance);
    }, TICK_MS);
    return () => window.clearInterval(id);
  }, [reducedMotion, onScreen]);

  const { step, ticks } = reducedMotion ? SETTLED : cycle;
  const phase = SCHEDULE[step][0];
  const seconds = phase === "rec" ? Math.floor((ticks * TICK_MS) / 1000) : 3;
  const activeStep = STEPS.findIndex(({ phases }) => phases.includes(phase));
  const hudHidden = phase === "idle" || phase === "pasted";

  return (
    <div className={s.stage} data-phase={phase} data-pause-offscreen aria-hidden="true" ref={rootRef}>
      <div className={`daylight ${s.desktop}`}>
        <Wallpaper />
        <MenuBar />
        <div className={s.window}>
          <div className={s.titlebar}>
            <WindowDots />
            <span className={s.title}>New Message</span>
          </div>
          <div className={s.row}>
            <span>To:</span>
            <b>Design team</b>
          </div>
          <div className={s.row}>
            <span>Subject:</span>
            <b>Thursday release</b>
          </div>
          <div className={s.body}>
            {phase === "pasted" ? <span className={s.pasted}>{TRANSCRIPT}</span> : null}
            <span className={`caret ${s.caret}`} />
          </div>
        </div>

        <div className={s.pill} data-hidden={hudHidden || undefined}>
          <HudPill clock={`0:0${seconds}`} transcribing={phase === "transcribing"} />
        </div>
      </div>

      <ol className={s.steps}>
        {STEPS.map(({ label }, i) => (
          <li key={label} className={s.step} data-state={i === activeStep ? "active" : i < activeStep ? "done" : undefined}>
            <b>{i + 1}</b>
            {label}
          </li>
        ))}
      </ol>
    </div>
  );
}
