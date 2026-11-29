import { transcriptionAppConfig } from "@/components/seo/file-transcription-page-data";
import { landingMetadata, SeoLandingPage } from "@/components/seo/seo-landing";

export const metadata = landingMetadata(transcriptionAppConfig, {
  title: "A free transcription app for Mac: audio and video, on-device",
  description:
    "Drop an MP3, M4A, WAV, MP4 or MOV file into VoiceToText and get the transcript on your Mac. No account, no minute cap, open source.",
});

export default function TranscriptionAppMacPage() {
  return <SeoLandingPage config={transcriptionAppConfig} />;
}
