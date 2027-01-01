import { useSyncExternalStore } from "react";

const subscribe = () => () => {};

/* A .dmg is useless on a phone, a PC or an iPad, so those visitors get a way to
 * move the link to their Mac instead. iPadOS reports itself as a Mac, but no Mac
 * has a multi-touch screen. Crawlers keep the real download link. */
function canInstallHere(): boolean {
  const ua = navigator.userAgent;
  if (/bot|crawl|spider|slurp|lighthouse/i.test(ua)) return true;
  const platform =
    (navigator as Navigator & { userAgentData?: { platform?: string } }).userAgentData?.platform ??
    navigator.platform ??
    "";
  const mac = /mac/i.test(platform) || /Macintosh/.test(ua);
  return mac && navigator.maxTouchPoints <= 1;
}

/** Read on the client. The server answer, yes, renders first, so the page
 *  hydrates without a mismatch. */
export function useCanInstallHere(): boolean {
  return useSyncExternalStore(subscribe, canInstallHere, () => true);
}

/** An iPhone can install the iPhone app, which an iPad or an Android phone can't. The server answer is no. */
export function useIsIPhone(): boolean {
  return useSyncExternalStore(subscribe, () => /iPhone/.test(navigator.userAgent), () => false);
}
