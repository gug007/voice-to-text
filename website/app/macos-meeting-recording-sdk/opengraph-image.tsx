import { renderOgImage } from "@/lib/og-image";

export const alt =
  "Meeting recording SDK for macOS: ScreenCaptureKit captures call audio and the microphone, shown with Swift from the open-source VoiceToText app";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

export default function OpengraphImage() {
  return renderOgImage({
    eyebrow: "Developer guide",
    title: "Record meetings on macOS.",
    titleMuted: "No third-party SDK.",
    subtitle:
      "ScreenCaptureKit captures call audio and the microphone. Real Swift from an open-source app, MIT licensed.",
    chips: ["ScreenCaptureKit", "macOS 13+ audio · 15+ mic", "Open source"],
  });
}
