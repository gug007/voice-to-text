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
  /**
   * The spoken language, Auto-detect by default (Settings/SpokenLanguageRow.swift, since v0.3.19).
   * Read for dictations, conversations and files. `ModelDescriptor.takesSpokenLanguage`: Whisper and
   * most cloud models use it; Parakeet, Scribe v2 Realtime, GPT Realtime Whisper and GPT-4o Transcribe
   * Realtime don't.
   */
  languageSetting: "Settings → General → Language",
  /**
   * Names and terms sent to the model as a hint (Settings/CorrectionsSettingsView.swift, since v0.3.19).
   * `ModelDescriptor.vocabularyHintKind`: Whisper and most cloud models get them; Parakeet, ElevenLabs,
   * GPT-4o Transcribe Diarize and the two OpenAI live models above don't. Corrections, in the same pane, replace
   * a misheard phrase in the transcript of any model.
   */
  vocabularySetting: "Settings → Corrections → Vocabulary",
  /**
   * Conversations → Recording Options, off by default (Settings/MeetingSettingsView.swift, since v0.3.19).
   * While it is on, “Offer to stop when the call ends” under it is on by default (since v0.3.20).
   */
  suggestRecording: "Suggest recording when a call starts",
  /** History row menu on a transcript with speaker labels (Settings/RecordingRow.swift). */
  nameSpeakers: "Name Speakers…",
} as const;
