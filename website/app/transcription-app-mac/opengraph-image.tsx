import { renderOgImage } from "@/lib/og-image";

export const alt =
  "A free transcription app for Mac: VoiceToText transcribes audio and video files on-device, with no account or minute cap";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

export default function OpengraphImage() {
  return renderOgImage({
    eyebrow: "Transcription app for Mac",
    title: "Transcribe files free.",
    titleMuted: "On your Mac.",
    subtitle:
      "Drop in an audio or video file and get the text with an on-device model. Cloud models are optional, on your own key.",
    chips: ["Audio and video", "On-device by default", "Open source"],
  });
}
