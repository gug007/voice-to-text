import { meetingRecordingSdkConfig } from "@/components/seo/developer-guide-page-data";
import { landingMetadata, SeoLandingPage } from "@/components/seo/seo-landing";

export const metadata = landingMetadata(meetingRecordingSdkConfig, {
  title: "Meeting recording SDK for macOS? ScreenCaptureKit is built in",
  description:
    "Record a call's audio and the mic on a Mac with Apple's own APIs: permissions, mixing, writing to disk and interruptions, with Swift from an open-source app.",
});

export default function MacosMeetingRecordingSdkPage() {
  return <SeoLandingPage config={meetingRecordingSdkConfig} />;
}
