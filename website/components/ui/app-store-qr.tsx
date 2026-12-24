import Image from "next/image";

import type { APP_STORE_URL } from "@/lib/constants";

/** The text public/app-store-qr.svg encodes. The picture cannot follow the
 *  constant, so changing APP_STORE_URL fails the type check here: draw a new code
 *  (dark on white whatever the theme, with 4 blank modules round it, both of which
 *  scanners need), scan it, then update this line. */
export const QR_ENCODES = "https://apps.apple.com/us/app/voice-to-text-offline-ai/id6835456541" satisfies typeof APP_STORE_URL;

/** A file and not inline SVG, so a phone, which never shows it, never loads it. */
export function AppStoreQr({ className }: { className?: string }) {
  return (
    <Image
      className={className}
      src="/app-store-qr.svg"
      width={180}
      height={180}
      alt="QR code that opens Voice to Text on the App Store"
    />
  );
}
