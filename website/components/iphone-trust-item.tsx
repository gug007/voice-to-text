"use client";

import type { ReactNode } from "react";

import { ExternalLink } from "@/components/ui/external-link";
import { APP_STORE_URL } from "@/lib/constants";
import { onIPhone, useDeviceCheck } from "@/lib/platform";

/** The hero's "Also on iPhone" item. Everywhere it jumps to the #iphone
 *  section; on an iPhone, where the app installs right away, it moves to the
 *  front of the list (`data-first`, globals.css) and opens the App Store.
 *  Server HTML is the in-page link, so it works without JavaScript. */
export function IPhoneTrustItem({ tick }: { tick: ReactNode }) {
  const iphone = useDeviceCheck(onIPhone, false);

  return (
    <li data-first={iphone ? "" : undefined}>
      {tick}
      {iphone ? (
        <ExternalLink
          href={APP_STORE_URL}
          data-analytics-event="app_store_outbound"
          data-analytics-placement="home_hero_trust"
        >
          Also on iPhone
        </ExternalLink>
      ) : (
        <a href="#iphone">Also on iPhone</a>
      )}
    </li>
  );
}
