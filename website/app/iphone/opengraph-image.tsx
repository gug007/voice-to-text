import { IPHONE_APP } from "@/lib/app-facts";
import { renderOgImage } from "@/lib/og-image";

export const alt = "Voice to Text for iPhone · free offline transcription on the phone";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

export default function OpengraphImage() {
  return renderOgImage({
    eyebrow: "iPhone app",
    title: "Voice to text on iPhone,",
    titleMuted: "transcribed on the phone.",
    subtitle: `Record or import audio and transcribe it offline with ${IPHONE_APP.model} after a one-time download. Free, with no account.`,
    chips: ["Offline", "No account", "Free", IPHONE_APP.short],
  });
}
