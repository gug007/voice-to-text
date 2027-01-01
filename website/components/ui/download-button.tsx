"use client";

import { useEffect, useRef, useState } from "react";
import type { ReactNode } from "react";

import { DMG_URL, SITE_URL } from "@/lib/constants";
import { useCanInstallHere } from "@/lib/platform";
import { showStarPrompt } from "@/components/star-prompt";
import { Icon } from "@/components/ui/icon";

type DownloadButtonProps = {
  /** Analytics placement, e.g. "home_hero". Sent with both download_click and send_to_mac. */
  placement: string;
  size?: "md" | "lg";
  /** DownloadButton's label names the download only: what it becomes on a phone or a PC keeps its own words. */
  label?: ReactNode;
  className?: string;
  variant?: "primary" | "ghost";
  /** Leading icon. Off only where width is tight, e.g. the desktop nav bar. */
  icon?: boolean;
};

const SHARE_URL = `${SITE_URL}/`;
/* Both fit the phone bar's button on one line. */
const COPIED = "Copied. Open it on your Mac";
const NOT_COPIED = "On your Mac: voicetotext.cc";

function buttonClasses({ variant, size, className }: Pick<DownloadButtonProps, "variant" | "size" | "className">) {
  return ["btn", variant === "ghost" ? "btn--ghost" : "btn--primary", size === "lg" ? "btn--lg" : null, className]
    .filter(Boolean)
    .join(" ");
}

/** The site-wide primary download CTA. Server HTML is always the plain DMG link,
 *  so it works without JavaScript and hydrates without a mismatch; the
 *  "Send to your Mac" variant only replaces it on the client. */
export function DownloadButton({
  placement,
  size = "lg",
  label = "Download for Mac — free",
  className,
  variant = "primary",
  icon = true,
}: DownloadButtonProps) {
  if (useCanInstallHere()) {
    return (
      <a
        className={buttonClasses({ variant, size, className })}
        href={DMG_URL}
        data-analytics-event="download_click"
        data-analytics-placement={placement}
        onClick={showStarPrompt}
      >
        {icon ? <Icon name="download" /> : null}
        <span>{label}</span>
      </a>
    );
  }

  return <SendToMacButton placement={placement} size={size} className={className} variant={variant} icon={icon} />;
}

/** For a visitor whose device can't open a .dmg: shares the home page link, or
 *  copies it where there is no share sheet. */
export function SendToMacButton({
  placement,
  size = "lg",
  label = "Send to your Mac",
  className,
  variant = "primary",
  icon = true,
}: DownloadButtonProps) {
  const [status, setStatus] = useState("");
  const resetTimer = useRef<number | undefined>(undefined);

  useEffect(() => () => window.clearTimeout(resetTimer.current), []);

  const announce = (message: string) => {
    setStatus(message);
    window.clearTimeout(resetTimer.current);
    resetTimer.current = window.setTimeout(() => setStatus(""), 5000);
  };

  const send = async () => {
    if (navigator.share) {
      try {
        await navigator.share({
          title: "VoiceToText — voice to text for Mac",
          text: "Free dictation app for Mac. Open this link on your Mac to download it.",
          url: SHARE_URL,
        });
        return;
      } catch (error) {
        // The visitor closed the share sheet; copying behind their back would be a surprise.
        if (error instanceof DOMException && error.name === "AbortError") return;
      }
    }
    try {
      await navigator.clipboard.writeText(SHARE_URL);
      announce(COPIED);
    } catch {
      announce(NOT_COPIED);
    }
  };

  return (
    <>
      <button
        type="button"
        className={buttonClasses({ variant, size, className })}
        onClick={send}
        data-analytics-event="send_to_mac"
        data-analytics-placement={placement}
      >
        {icon ? <SendIcon /> : null}
        <span className="dl-btn__label">{status || label}</span>
      </button>
      <span className="sr-only" role="status" aria-live="polite">
        {status}
      </span>
    </>
  );
}

function SendIcon() {
  return (
    <svg
      className="icon"
      viewBox="0 0 16 16"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.6"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M8 10V2M5 4.8 8 1.8l3 3" />
      <path d="M5.5 7H4.2A1.2 1.2 0 0 0 3 8.2v4.6A1.2 1.2 0 0 0 4.2 14h7.6a1.2 1.2 0 0 0 1.2-1.2V8.2A1.2 1.2 0 0 0 11.8 7h-1.3" />
    </svg>
  );
}
