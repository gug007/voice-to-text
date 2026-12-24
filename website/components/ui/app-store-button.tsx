import { ExternalLink } from "@/components/ui/external-link";
import { APP_STORE_URL } from "@/lib/constants";

export function AppStoreButton({ placement, label = "Get it on the App Store" }: { placement: string; label?: string }) {
  return (
    <ExternalLink
      className="btn btn--primary btn--lg"
      href={APP_STORE_URL}
      data-analytics-event="app_store_outbound"
      data-analytics-placement={placement}
    >
      <PhoneIcon />
      <span>{label}</span>
    </ExternalLink>
  );
}

function PhoneIcon() {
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
      <rect x="4" y="1.5" width="8" height="13" rx="2" />
      <path d="M7 12.2h2" />
    </svg>
  );
}
