/** Button and menu titles as the Mac app prints them; the site quotes these, so a rename is one edit. */
export const APP_LABELS = {
  /** Conversations pane and menu bar (Settings/MeetingSettingsView.swift, UI/MenuBarItem.swift). */
  startConversation: "Start Conversation",
  /** Conversations pane and menu bar import (Settings/MeetingSettingsView.swift, UI/MenuBarItem.swift). */
  transcribeFile: "Transcribe File…",
  /** History row menu for a transcribed recording (Settings/RecordingRow.swift). */
  transcribeAgain: "Transcribe Again With…",
  /** The same menu item on a recording with no transcript yet, e.g. one recovered after a crash. */
  transcribeUntranscribed: "Transcribe With…",
} as const;
