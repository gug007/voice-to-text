import { useSyncExternalStore } from "react";

const subscribe = () => () => {};

/** A fact about the visitor's device, read on the client. The server answer
 *  renders first, so the page hydrates without a mismatch. */
export function useDeviceCheck(check: () => boolean, onServer: boolean): boolean {
  return useSyncExternalStore(subscribe, check, () => onServer);
}

/* iPadOS reports itself as a Mac, so only a real iPhone matches. */
export function onIPhone(): boolean {
  return /iPhone/.test(navigator.userAgent);
}

/* A .dmg is useless on a phone, a PC or an iPad, so those visitors get a way to
 * move the link to their Mac instead. iPadOS reports itself as a Mac, but no Mac
 * has a multi-touch screen. Crawlers keep the real download link. */
export function canInstallHere(): boolean {
  const ua = navigator.userAgent;
  if (/bot|crawl|spider|slurp|lighthouse/i.test(ua)) return true;
  const platform =
    (navigator as Navigator & { userAgentData?: { platform?: string } }).userAgentData?.platform ??
    navigator.platform ??
    "";
  const mac = /mac/i.test(platform) || /Macintosh/.test(ua);
  return mac && navigator.maxTouchPoints <= 1;
}
