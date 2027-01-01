#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/voice-to-text-hotkey-harnesses.XXXXXX")"
trap 'rm -rf "$TMPDIR"' EXIT

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  Tests/HotkeyBehaviorHarness.swift \
  -o "$TMPDIR/hotkey-behavior-harness"
"$TMPDIR/hotkey-behavior-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/MeetingHotkeyPolicy.swift \
  VoiceToText/VoiceToText/Meetings/ConversationWork.swift \
  Tests/MeetingHotkeyPolicyHarness.swift \
  -o "$TMPDIR/meeting-hotkey-policy-harness"
"$TMPDIR/meeting-hotkey-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/SecondShortcutPolicy.swift \
  Tests/SecondShortcutPolicyHarness.swift \
  -o "$TMPDIR/second-shortcut-policy-harness"
"$TMPDIR/second-shortcut-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Dictation/RecordingStartGate.swift \
  Tests/RecordingStartGateHarness.swift \
  -o "$TMPDIR/recording-start-gate-harness"
"$TMPDIR/recording-start-gate-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/RecordingEscapePolicy.swift \
  Tests/RecordingEscapePolicyHarness.swift \
  -o "$TMPDIR/recording-escape-policy-harness"
"$TMPDIR/recording-escape-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/SpeechGate.swift \
  Tests/SpeechGateHarness.swift \
  -o "$TMPDIR/speech-gate-harness"
"$TMPDIR/speech-gate-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/SilenceTrimPlan.swift \
  Tests/SilenceTrimPlanHarness.swift \
  -o "$TMPDIR/silence-trim-plan-harness"
"$TMPDIR/silence-trim-plan-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/AppConstants.swift \
  VoiceToText/VoiceToText/Audio/AudioPreprocessor.swift \
  Tests/AudioPreprocessorHarness.swift \
  -o "$TMPDIR/audio-preprocessor-harness"
"$TMPDIR/audio-preprocessor-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  Tests/TranscriptionFailureHarness.swift \
  -o "$TMPDIR/transcription-failure-harness"
"$TMPDIR/transcription-failure-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/HistoryIndexCodec.swift \
  Tests/FailedRecordingHarness.swift \
  -o "$TMPDIR/failed-recording-harness"
"$TMPDIR/failed-recording-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  VoiceToText/VoiceToText/Engine/MergedModels.swift \
  VoiceToText/VoiceToText/Hotkey/HotkeyBinding.swift \
  VoiceToText/VoiceToText/Hotkey/SecondShortcutPolicy.swift \
  Tests/HotkeyBindingHarness.swift \
  -o "$TMPDIR/hotkey-binding-harness"
"$TMPDIR/hotkey-binding-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/StandaloneModifierHotkeyState.swift \
  Tests/StandaloneModifierHotkeyHarness.swift \
  -o "$TMPDIR/standalone-modifier-hotkey-harness"
"$TMPDIR/standalone-modifier-hotkey-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  VoiceToText/VoiceToText/Hotkey/StandaloneModifierEventCoordinator.swift \
  Tests/StandaloneModifierEventCoordinatorHarness.swift \
  -o "$TMPDIR/standalone-modifier-event-coordinator-harness"
"$TMPDIR/standalone-modifier-event-coordinator-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  VoiceToText/VoiceToText/Engine/MergedModels.swift \
  VoiceToText/VoiceToText/Hotkey/HotkeyBinding.swift \
  VoiceToText/VoiceToText/Hotkey/SecondShortcutPolicy.swift \
  VoiceToText/VoiceToText/Hotkey/SystemShortcuts.swift \
  VoiceToText/VoiceToText/Hotkey/HotkeyCaptureSession.swift \
  Tests/HotkeyCaptureHarness.swift \
  -o "$TMPDIR/hotkey-capture-harness"
"$TMPDIR/hotkey-capture-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  VoiceToText/VoiceToText/Engine/MergedModels.swift \
  VoiceToText/VoiceToText/Hotkey/HotkeyBinding.swift \
  VoiceToText/VoiceToText/Hotkey/SecondShortcutPolicy.swift \
  VoiceToText/VoiceToText/Hotkey/SystemShortcuts.swift \
  VoiceToText/VoiceToText/Hotkey/HotkeyCaptureSession.swift \
  Tests/SystemShortcutsHarness.swift \
  -o "$TMPDIR/system-shortcuts-harness"
"$TMPDIR/system-shortcuts-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  VoiceToText/VoiceToText/Engine/MergedModels.swift \
  VoiceToText/VoiceToText/Hotkey/HotkeyBinding.swift \
  VoiceToText/VoiceToText/Hotkey/SecondShortcutPolicy.swift \
  Tests/HotkeyStoreHarness.swift \
  -o "$TMPDIR/hotkey-store-harness"
"$TMPDIR/hotkey-store-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/LaunchContext.swift \
  Tests/LaunchContextHarness.swift \
  -o "$TMPDIR/launch-context-harness"
"$TMPDIR/launch-context-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/UpdateEligibility.swift \
  Tests/UpdateEligibilityHarness.swift \
  -o "$TMPDIR/update-eligibility-harness"
"$TMPDIR/update-eligibility-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/APIKeyVault.swift \
  Tests/APIKeyVaultHarness.swift \
  -o "$TMPDIR/api-key-vault-harness"
"$TMPDIR/api-key-vault-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Support/OpenAIAPIKey.swift \
  VoiceToText/VoiceToText/Support/APIKeyVault.swift \
  VoiceToText/VoiceToText/Support/KeychainAPIKeyStore.swift \
  VoiceToText/VoiceToText/Support/CodeSigning.swift \
  VoiceToText/VoiceToText/Support/AppLogger.swift \
  VoiceToText/VoiceToText/Engine/CloudSession.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Actions/DictationAction.swift \
  VoiceToText/VoiceToText/Actions/ActionOrdering.swift \
  VoiceToText/VoiceToText/Actions/ActionRunner.swift \
  VoiceToText/VoiceToText/Actions/ActionTrialCopy.swift \
  Tests/ActionRunnerHarness.swift \
  -o "$TMPDIR/action-runner-harness"
"$TMPDIR/action-runner-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Output/TermCorrection.swift \
  VoiceToText/VoiceToText/Output/TranscriptPostProcessor.swift \
  Tests/TranscriptPostProcessorHarness.swift \
  -o "$TMPDIR/transcript-post-processor-harness"
"$TMPDIR/transcript-post-processor-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Output/TermCorrection.swift \
  VoiceToText/VoiceToText/Output/TermCorrectionLearner.swift \
  VoiceToText/VoiceToText/Output/TranscriptPostProcessor.swift \
  Tests/TermCorrectionHarness.swift \
  -o "$TMPDIR/term-correction-harness"
"$TMPDIR/term-correction-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Output/TermCorrection.swift \
  VoiceToText/VoiceToText/Output/OrdinaryWordNote.swift \
  Tests/OrdinaryWordNoteHarness.swift \
  -o "$TMPDIR/ordinary-word-note-harness"
"$TMPDIR/ordinary-word-note-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/Meetings/MeetingTranscriptJoiner.swift \
  Tests/RecordingHistoryHarness.swift \
  -o "$TMPDIR/recording-history-harness"
"$TMPDIR/recording-history-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionEngine.swift \
  VoiceToText/VoiceToText/Output/TermCorrection.swift \
  VoiceToText/VoiceToText/Output/TranscriptPostProcessor.swift \
  VoiceToText/VoiceToText/History/SpeakerRelabeler.swift \
  VoiceToText/VoiceToText/Meetings/TranscriptParagraphs.swift \
  Tests/TranscriptParagraphsHarness.swift \
  -o "$TMPDIR/transcript-paragraphs-harness"
"$TMPDIR/transcript-paragraphs-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/HistoryIndexCodec.swift \
  Tests/HistoryIndexCodecHarness.swift \
  -o "$TMPDIR/history-index-codec-harness"
"$TMPDIR/history-index-codec-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/TranscriptInsightRequest.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/InsightPromptStore.swift \
  Tests/TranscriptInsightHarness.swift \
  -o "$TMPDIR/transcript-insight-harness"
"$TMPDIR/transcript-insight-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/WAVEncoder.swift \
  VoiceToText/VoiceToText/Audio/StreamingWAVWriter.swift \
  Tests/StreamingWAVWriterHarness.swift \
  -o "$TMPDIR/streaming-wav-writer-harness"
"$TMPDIR/streaming-wav-writer-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Meetings/MeetingInterruption.swift \
  Tests/MeetingInterruptionHarness.swift \
  -o "$TMPDIR/meeting-interruption-harness"
"$TMPDIR/meeting-interruption-harness"

swiftc -parse-as-library \
  -target "$(uname -m)-apple-macos15.0" \
  VoiceToText/VoiceToText/Support/AppLogger.swift \
  VoiceToText/VoiceToText/Meetings/ConversationVideo.swift \
  VoiceToText/VoiceToText/Meetings/ScreenVideoWriter.swift \
  Tests/ScreenVideoHarness.swift \
  -o "$TMPDIR/screen-video-harness"
"$TMPDIR/screen-video-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/ConversationVideo.swift \
  VoiceToText/VoiceToText/Meetings/ScreenVideoSource.swift \
  Tests/ScreenVideoSourceHarness.swift \
  -o "$TMPDIR/screen-video-source-harness"
"$TMPDIR/screen-video-source-harness"

swiftc -parse-as-library \
  -target "$(uname -m)-apple-macos15.0" \
  VoiceToText/VoiceToText/History/ScreenVideoThumbnails.swift \
  Tests/ScreenVideoThumbnailsHarness.swift \
  -o "$TMPDIR/screen-video-thumbnails-harness"
"$TMPDIR/screen-video-thumbnails-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/TranscriptionTimeEstimate.swift \
  Tests/TranscriptionTimeEstimateHarness.swift \
  -o "$TMPDIR/transcription-time-estimate-harness"
"$TMPDIR/transcription-time-estimate-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/WAVEncoder.swift \
  VoiceToText/VoiceToText/Audio/StreamingWAVWriter.swift \
  VoiceToText/VoiceToText/Support/AppConstants.swift \
  VoiceToText/VoiceToText/Support/AppLogger.swift \
  VoiceToText/VoiceToText/Audio/AudioTrackMix.swift \
  VoiceToText/VoiceToText/Audio/AudioFileExtractor.swift \
  Tests/AudioFileExtractorHarness.swift \
  -o "$TMPDIR/audio-file-extractor-harness"
"$TMPDIR/audio-file-extractor-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/AudioTrackMix.swift \
  Tests/AudioTrackMixHarness.swift \
  -o "$TMPDIR/audio-track-mix-harness"
"$TMPDIR/audio-track-mix-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionEngine.swift \
  VoiceToText/VoiceToText/Engine/DiarizedTranscript.swift \
  Tests/DiarizedTranscriptHarness.swift \
  -o "$TMPDIR/diarized-transcript-harness"
"$TMPDIR/diarized-transcript-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/OpenAIModelCapabilities.swift \
  VoiceToText/VoiceToText/Engine/VocabularyHint.swift \
  VoiceToText/VoiceToText/Engine/OpenAIRequestBuilder.swift \
  Tests/OpenAIRequestBuilderHarness.swift \
  -o "$TMPDIR/openai-request-builder-harness"
"$TMPDIR/openai-request-builder-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/SpokenLanguages.swift \
  VoiceToText/VoiceToText/Audio/WAVEncoder.swift \
  VoiceToText/VoiceToText/Output/TermCorrection.swift \
  VoiceToText/VoiceToText/Output/TranscriptPostProcessor.swift \
  VoiceToText/VoiceToText/History/SpeakerRelabeler.swift \
  VoiceToText/VoiceToText/Meetings/TranscriptParagraphs.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionEngine.swift \
  VoiceToText/VoiceToText/Engine/DiarizedTranscript.swift \
  VoiceToText/VoiceToText/Engine/ScribeLanguage.swift \
  VoiceToText/VoiceToText/Engine/ScribeRequest.swift \
  VoiceToText/VoiceToText/Engine/ScribeTranscript.swift \
  Tests/ScribeRequestHarness.swift \
  -o "$TMPDIR/scribe-request-harness"
"$TMPDIR/scribe-request-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/AppLogger.swift \
  VoiceToText/VoiceToText/Support/SpokenLanguages.swift \
  VoiceToText/VoiceToText/Audio/WAVEncoder.swift \
  VoiceToText/VoiceToText/Output/TermCorrection.swift \
  VoiceToText/VoiceToText/Output/TranscriptPostProcessor.swift \
  VoiceToText/VoiceToText/History/SpeakerRelabeler.swift \
  VoiceToText/VoiceToText/Meetings/TranscriptParagraphs.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionEngine.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Engine/DiarizedTranscript.swift \
  VoiceToText/VoiceToText/Engine/ScribeLanguage.swift \
  VoiceToText/VoiceToText/Engine/ScribeRequest.swift \
  VoiceToText/VoiceToText/Engine/ScribeTranscript.swift \
  VoiceToText/VoiceToText/Engine/CloudSession.swift \
  VoiceToText/VoiceToText/Engine/ElevenLabsTranscriptionEngine.swift \
  Tests/ScribeEngineHarness.swift \
  -o "$TMPDIR/scribe-engine-harness"
# A home of its own: it looks through the caches folder.
mkdir -p "$TMPDIR/scribe-engine-home"
CFFIXED_USER_HOME="$TMPDIR/scribe-engine-home" "$TMPDIR/scribe-engine-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/OpenAIModelCapabilities.swift \
  VoiceToText/VoiceToText/Engine/VocabularyHint.swift \
  VoiceToText/VoiceToText/Engine/OpenAIRequestBuilder.swift \
  VoiceToText/VoiceToText/Audio/AudioChunker.swift \
  VoiceToText/VoiceToText/Audio/WAVEncoder.swift \
  Tests/GroqRequestHarness.swift \
  -o "$TMPDIR/groq-request-harness"
"$TMPDIR/groq-request-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionEngine.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Engine/RealtimeSessionFinish.swift \
  Tests/RealtimeSessionFinishHarness.swift \
  -o "$TMPDIR/realtime-session-finish-harness"
"$TMPDIR/realtime-session-finish-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/ConversationModelResolver.swift \
  Tests/ConversationModelResolverHarness.swift \
  -o "$TMPDIR/conversation-model-resolver-harness"
"$TMPDIR/conversation-model-resolver-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/OpenAIModelCapabilities.swift \
  VoiceToText/VoiceToText/Engine/VocabularyHint.swift \
  VoiceToText/VoiceToText/Engine/WhisperKitSupport.swift \
  Tests/WhisperKitSupportHarness.swift \
  -o "$TMPDIR/whisperkit-support-harness"
"$TMPDIR/whisperkit-support-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/AppConstants.swift \
  VoiceToText/VoiceToText/Audio/VadTuning.swift \
  VoiceToText/VoiceToText/Audio/SpeechGate.swift \
  VoiceToText/VoiceToText/Audio/VAD.swift \
  VoiceToText/VoiceToText/Audio/SpeechEnergy.swift \
  VoiceToText/VoiceToText/Meetings/MeetingChunkRecovery.swift \
  Tests/MeetingChunkRecoveryHarness.swift \
  -o "$TMPDIR/meeting-chunk-recovery-harness"
"$TMPDIR/meeting-chunk-recovery-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/SpeakerRelabeler.swift \
  Tests/SpeakerRelabelerHarness.swift \
  -o "$TMPDIR/speaker-relabeler-harness"
"$TMPDIR/speaker-relabeler-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/ModelQualityScore.swift \
  Tests/ModelQualityScoreHarness.swift \
  -o "$TMPDIR/model-quality-score-harness"
"$TMPDIR/model-quality-score-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/AudioChunker.swift \
  VoiceToText/VoiceToText/Audio/AudioChunkReader.swift \
  VoiceToText/VoiceToText/Audio/WAVEncoder.swift \
  Tests/AudioChunkReaderHarness.swift \
  -o "$TMPDIR/audio-chunk-reader-harness"
"$TMPDIR/audio-chunk-reader-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/AudioConfigChangePolicy.swift \
  Tests/AudioConfigChangePolicyHarness.swift \
  -o "$TMPDIR/audio-config-change-policy-harness"
"$TMPDIR/audio-config-change-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Dictation/PasteFocusPolicy.swift \
  Tests/PasteFocusPolicyHarness.swift \
  -o "$TMPDIR/paste-focus-policy-harness"
"$TMPDIR/paste-focus-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Dictation/ReviewResumeShortcut.swift \
  Tests/ReviewResumeShortcutHarness.swift \
  -o "$TMPDIR/review-resume-shortcut-harness"
"$TMPDIR/review-resume-shortcut-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/UI/ReviewTextSize.swift \
  VoiceToText/VoiceToText/Dictation/ReviewResumeShortcut.swift \
  Tests/ReviewTextSizeHarness.swift \
  -o "$TMPDIR/review-text-size-harness"
"$TMPDIR/review-text-size-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Dictation/MicFirstPolicy.swift \
  Tests/MicFirstPolicyHarness.swift \
  -o "$TMPDIR/mic-first-policy-harness"
"$TMPDIR/mic-first-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Dictation/ReviewPolicy.swift \
  Tests/ReviewPolicyHarness.swift \
  -o "$TMPDIR/review-policy-harness"
"$TMPDIR/review-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/ClippingDetector.swift \
  Tests/ClippingDetectorHarness.swift \
  -o "$TMPDIR/clipping-detector-harness"
"$TMPDIR/clipping-detector-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/AudioLevel.swift \
  VoiceToText/VoiceToText/Audio/ClippingDetector.swift \
  VoiceToText/VoiceToText/Audio/MicrophoneSelection.swift \
  VoiceToText/VoiceToText/Audio/MicrophoneCheckMeter.swift \
  Tests/MicrophoneCheckHarness.swift \
  -o "$TMPDIR/microphone-check-harness"
"$TMPDIR/microphone-check-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Dictation/ResumeContext.swift \
  Tests/ResumeContextHarness.swift \
  -o "$TMPDIR/resume-context-harness"
"$TMPDIR/resume-context-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  VoiceToText/VoiceToText/Dictation/StrayTap.swift \
  Tests/StrayTapHarness.swift \
  -o "$TMPDIR/stray-tap-harness"
"$TMPDIR/stray-tap-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Hotkey/HotkeyActionPolicy.swift \
  VoiceToText/VoiceToText/Dictation/ReviewPolicy.swift \
  VoiceToText/VoiceToText/Settings/FirstRunSetup.swift \
  Tests/FirstRunSetupHarness.swift \
  -o "$TMPDIR/first-run-setup-harness"
"$TMPDIR/first-run-setup-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/DesignSystem/UndoCountdownTimeline.swift \
  Tests/UndoCountdownHarness.swift \
  -o "$TMPDIR/undo-countdown-harness"
"$TMPDIR/undo-countdown-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Dictation/DictationTakePolicy.swift \
  Tests/DictationTakePolicyHarness.swift \
  -o "$TMPDIR/dictation-take-policy-harness"
"$TMPDIR/dictation-take-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Dictation/DictationTakePolicy.swift \
  VoiceToText/VoiceToText/Dictation/FailureCardCopy.swift \
  Tests/FailureCardCopyHarness.swift \
  -o "$TMPDIR/failure-card-copy-harness"
"$TMPDIR/failure-card-copy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Dictation/DictationTakePolicy.swift \
  VoiceToText/VoiceToText/Dictation/DictationRescue.swift \
  Tests/DictationRescueHarness.swift \
  -o "$TMPDIR/dictation-rescue-harness"
"$TMPDIR/dictation-rescue-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Support/CloudCreditStatus.swift \
  Tests/CloudCreditStatusHarness.swift \
  -o "$TMPDIR/cloud-credit-status-harness"
"$TMPDIR/cloud-credit-status-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Support/CloudKeyChecks.swift \
  Tests/CloudKeyChecksHarness.swift \
  -o "$TMPDIR/cloud-key-checks-harness"
"$TMPDIR/cloud-key-checks-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Dictation/DictationTakePolicy.swift \
  VoiceToText/VoiceToText/Support/SpokenLanguages.swift \
  Tests/SpokenLanguagesHarness.swift \
  -o "$TMPDIR/spoken-languages-harness"
"$TMPDIR/spoken-languages-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/ParakeetSupport.swift \
  Tests/ParakeetSupportHarness.swift \
  -o "$TMPDIR/parakeet-support-harness"
"$TMPDIR/parakeet-support-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/VocabularySpelling.swift \
  Tests/VocabularySpellingHarness.swift \
  -o "$TMPDIR/vocabulary-spelling-harness"
"$TMPDIR/vocabulary-spelling-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/TranscriptInsightRequest.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/SpeakerRelabeler.swift \
  VoiceToText/VoiceToText/History/HistorySearch.swift \
  VoiceToText/VoiceToText/Remote/SearchSnippet.swift \
  Tests/HistorySearchHarness.swift \
  -o "$TMPDIR/history-search-harness"
"$TMPDIR/history-search-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptMatches.swift \
  Tests/TranscriptMatchesHarness.swift \
  -o "$TMPDIR/transcript-matches-harness"
"$TMPDIR/transcript-matches-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/ClearAllQuestion.swift \
  Tests/ClearAllQuestionHarness.swift \
  -o "$TMPDIR/clear-all-question-harness"
"$TMPDIR/clear-all-question-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/History/RegenerationFailure.swift \
  Tests/RegenerationFailureHarness.swift \
  -o "$TMPDIR/regeneration-failure-harness"
"$TMPDIR/regeneration-failure-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/HistorySelection.swift \
  Tests/HistorySelectionHarness.swift \
  -o "$TMPDIR/history-selection-harness"
"$TMPDIR/history-selection-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/HistoryKeyboardSelection.swift \
  Tests/HistoryKeyboardSelectionHarness.swift \
  -o "$TMPDIR/history-keyboard-selection-harness"
"$TMPDIR/history-keyboard-selection-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/SpeakerRelabeler.swift \
  VoiceToText/VoiceToText/History/ImportedFileName.swift \
  VoiceToText/VoiceToText/History/TranscriptExport.swift \
  Tests/TranscriptExportHarness.swift \
  -o "$TMPDIR/transcript-export-harness"
"$TMPDIR/transcript-export-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/UpdateEligibility.swift \
  VoiceToText/VoiceToText/Support/UpdateCheckPolicy.swift \
  Tests/UpdateCheckPolicyHarness.swift \
  -o "$TMPDIR/update-check-policy-harness"
"$TMPDIR/update-check-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/UpdateEligibility.swift \
  VoiceToText/VoiceToText/Support/InstallLocationPolicy.swift \
  Tests/InstallLocationPolicyHarness.swift \
  -o "$TMPDIR/install-location-policy-harness"
"$TMPDIR/install-location-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/BundleInstaller.swift \
  Tests/BundleInstallerHarness.swift \
  -o "$TMPDIR/bundle-installer-harness"
"$TMPDIR/bundle-installer-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/ScheduledInstallPolicy.swift \
  Tests/ScheduledInstallPolicyHarness.swift \
  -o "$TMPDIR/scheduled-install-policy-harness"
"$TMPDIR/scheduled-install-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/StarPromptPolicy.swift \
  Tests/StarPromptPolicyHarness.swift \
  -o "$TMPDIR/star-prompt-policy-harness"
"$TMPDIR/star-prompt-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/CallApp.swift \
  VoiceToText/VoiceToText/Meetings/CallPromptPolicy.swift \
  VoiceToText/VoiceToText/Meetings/CallPromptSilence.swift \
  Tests/CallPromptPolicyHarness.swift \
  -o "$TMPDIR/call-prompt-policy-harness"
"$TMPDIR/call-prompt-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/API/ExternalAPIProtocol.swift \
  VoiceToText/VoiceToText/Output/TermCorrection.swift \
  Tests/ExternalAPIProtocolHarness.swift \
  -o "$TMPDIR/external-api-protocol-harness"
"$TMPDIR/external-api-protocol-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/MicrophoneSelection.swift \
  Tests/MicrophoneSelectionHarness.swift \
  -o "$TMPDIR/microphone-selection-harness"
"$TMPDIR/microphone-selection-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/MicrophoneSelection.swift \
  VoiceToText/VoiceToText/Audio/HeadsetSoundWarning.swift \
  Tests/HeadsetSoundWarningHarness.swift \
  -o "$TMPDIR/headset-sound-warning-harness"
"$TMPDIR/headset-sound-warning-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Audio/CaptureRingCursor.swift \
  Tests/CaptureRingCursorHarness.swift \
  -o "$TMPDIR/capture-ring-cursor-harness"
"$TMPDIR/capture-ring-cursor-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/ModelDownloadLedger.swift \
  Tests/ModelDownloadLedgerHarness.swift \
  -o "$TMPDIR/model-download-ledger-harness"
"$TMPDIR/model-download-ledger-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/ModelDownloadFailure.swift \
  Tests/ModelDownloadFailureHarness.swift \
  -o "$TMPDIR/model-download-failure-harness"
"$TMPDIR/model-download-failure-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/ProviderKeyNeed.swift \
  Tests/ProviderKeyNeedHarness.swift \
  -o "$TMPDIR/provider-key-need-harness"
"$TMPDIR/provider-key-need-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/HistoryIndexCodec.swift \
  VoiceToText/VoiceToText/Remote/RemoteProtocol.swift \
  VoiceToText/VoiceToText/Remote/SearchSnippet.swift \
  VoiceToText/VoiceToText/Remote/TailnetStatus.swift \
  VoiceToText/VoiceToText/Remote/LiveAudioWire.swift \
  VoiceToText/VoiceToText/Remote/LiveAudioHub.swift \
  VoiceToText/VoiceToText/Remote/RemoteHTTP.swift \
  Tests/RemoteProtocolHarness.swift \
  -o "$TMPDIR/remote-protocol-harness"
"$TMPDIR/remote-protocol-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Remote/SearchSnippet.swift \
  Tests/SearchSnippetHarness.swift \
  -o "$TMPDIR/search-snippet-harness"
"$TMPDIR/search-snippet-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Remote/LiveAudioWire.swift \
  VoiceToText/VoiceToText/Remote/LiveAudioHub.swift \
  Tests/LiveAudioHarness.swift \
  -o "$TMPDIR/live-audio-harness"
"$TMPDIR/live-audio-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/DesignSystem/Tokens.swift \
  VoiceToText/VoiceToText/UI/HUDLayout.swift \
  VoiceToText/VoiceToText/UI/ReviewTextSize.swift \
  VoiceToText/VoiceToText/Dictation/ReviewResumeShortcut.swift \
  Tests/HUDLayoutHarness.swift \
  -o "$TMPDIR/hud-layout-harness"
"$TMPDIR/hud-layout-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/DesignSystem/Tokens.swift \
  VoiceToText/VoiceToText/DesignSystem/Motion.swift \
  VoiceToText/VoiceToText/DesignSystem/GlassSurface.swift \
  VoiceToText/VoiceToText/Actions/DictationAction.swift \
  VoiceToText/VoiceToText/UI/HUDActionChipRow.swift \
  Tests/HUDActionChipHarness.swift \
  -o "$TMPDIR/hud-action-chip-harness"
"$TMPDIR/hud-action-chip-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/CallApp.swift \
  VoiceToText/VoiceToText/Meetings/CallEndPolicy.swift \
  Tests/CallEndPolicyHarness.swift \
  -o "$TMPDIR/call-end-policy-harness"
"$TMPDIR/call-end-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/ConversationDiscardPolicy.swift \
  Tests/ConversationDiscardPolicyHarness.swift \
  -o "$TMPDIR/conversation-discard-policy-harness"
"$TMPDIR/conversation-discard-policy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/ConversationDiscardPolicy.swift \
  VoiceToText/VoiceToText/Meetings/ConversationQuitCopy.swift \
  Tests/ConversationQuitCopyHarness.swift \
  -o "$TMPDIR/conversation-quit-copy-harness"
"$TMPDIR/conversation-quit-copy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/ConversationSavedNotice.swift \
  Tests/ConversationSavedNoticeHarness.swift \
  -o "$TMPDIR/conversation-saved-notice-harness"
"$TMPDIR/conversation-saved-notice-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/ConversationTrouble.swift \
  Tests/ConversationTroubleHarness.swift \
  -o "$TMPDIR/conversation-trouble-harness"
"$TMPDIR/conversation-trouble-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Meetings/MicrophoneContinuity.swift \
  Tests/MicrophoneContinuityHarness.swift \
  -o "$TMPDIR/microphone-continuity-harness"
"$TMPDIR/microphone-continuity-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/HistoryPlayback.swift \
  Tests/HistoryPlaybackHarness.swift \
  -o "$TMPDIR/history-playback-harness"
"$TMPDIR/history-playback-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/PlaybackMemory.swift \
  Tests/PlaybackMemoryHarness.swift \
  -o "$TMPDIR/playback-memory-harness"
"$TMPDIR/playback-memory-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/HistoryFilter.swift \
  Tests/HistoryFilterHarness.swift \
  -o "$TMPDIR/history-filter-harness"
"$TMPDIR/history-filter-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/HistoryFilter.swift \
  VoiceToText/VoiceToText/History/UntranscribedBadge.swift \
  Tests/UntranscribedBadgeHarness.swift \
  -o "$TMPDIR/untranscribed-badge-harness"
"$TMPDIR/untranscribed-badge-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/HistoryDayCalendar.swift \
  Tests/HistoryDayCalendarHarness.swift \
  -o "$TMPDIR/history-day-calendar-harness"
"$TMPDIR/history-day-calendar-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  VoiceToText/VoiceToText/History/SpeakerRelabeler.swift \
  VoiceToText/VoiceToText/History/HistoryQuestion.swift \
  Tests/HistoryQuestionHarness.swift \
  -o "$TMPDIR/history-question-harness"
"$TMPDIR/history-question-harness"

swiftc -parse-as-library \
  Mobile/VoiceToTextMobile/Model/RecordingInterruption.swift \
  Tests/RecordingInterruptionHarness.swift \
  -o "$TMPDIR/recording-interruption-harness"
"$TMPDIR/recording-interruption-harness"

swiftc -parse-as-library \
  Mobile/VoiceToTextMobile/Model/MicrophoneInput.swift \
  Tests/MicrophoneInputHarness.swift \
  -o "$TMPDIR/microphone-input-harness"
"$TMPDIR/microphone-input-harness"

swiftc -parse-as-library \
  Mobile/VoiceToTextMobile/Model/SharedFile.swift \
  Tests/SharedFileHarness.swift \
  -o "$TMPDIR/shared-file-harness"
"$TMPDIR/shared-file-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptInsight.swift \
  VoiceToText/VoiceToText/History/RecordingHistoryEntry.swift \
  Mobile/VoiceToTextMobile/Model/PendingWork.swift \
  Tests/PendingWorkHarness.swift \
  -o "$TMPDIR/pending-work-harness"
"$TMPDIR/pending-work-harness"

swiftc -parse-as-library \
  Mobile/VoiceToTextMobile/Model/ModelBackup.swift \
  Tests/ModelBackupHarness.swift \
  -o "$TMPDIR/model-backup-harness"
"$TMPDIR/model-backup-harness"

swiftc -parse-as-library \
  Mobile/VoiceToTextMobile/Model/MacAudioCache.swift \
  Tests/MacAudioCacheHarness.swift \
  -o "$TMPDIR/mac-audio-cache-harness"
"$TMPDIR/mac-audio-cache-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/ReleaseNotes.swift \
  Tests/ReleaseNotesHarness.swift \
  -o "$TMPDIR/release-notes-harness"
"$TMPDIR/release-notes-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/ProblemReport.swift \
  VoiceToText/VoiceToText/Support/RecentFailures.swift \
  Tests/ProblemReportHarness.swift \
  -o "$TMPDIR/problem-report-harness"
"$TMPDIR/problem-report-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Settings/SettingsIndex.swift \
  Tests/SettingsIndexHarness.swift \
  -o "$TMPDIR/settings-index-harness"
"$TMPDIR/settings-index-harness"

sed '/^enum ModelReadiness/,$d' VoiceToText/VoiceToText/Engine/ModelRegistry.swift > "$TMPDIR/ModelCatalog.swift"
swiftc -parse-as-library \
  "$TMPDIR/ModelCatalog.swift" \
  VoiceToText/VoiceToText/Engine/MergedModels.swift \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/ConversationModelResolver.swift \
  VoiceToText/VoiceToText/Engine/ModelQualityScore.swift \
  VoiceToText/VoiceToText/Engine/ModelRetirement.swift \
  VoiceToText/VoiceToText/Engine/ClosingModelCopy.swift \
  VoiceToText/VoiceToText/Engine/ScribeLanguage.swift \
  VoiceToText/VoiceToText/Support/SpokenLanguages.swift \
  Tests/ModelRetirementHarness.swift \
  -o "$TMPDIR/model-retirement-harness"
"$TMPDIR/model-retirement-harness"

swiftc -parse-as-library \
  "$TMPDIR/ModelCatalog.swift" \
  VoiceToText/VoiceToText/Engine/MergedModels.swift \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/ConversationModelResolver.swift \
  VoiceToText/VoiceToText/Engine/ModelQualityScore.swift \
  VoiceToText/VoiceToText/Engine/ModelRetirement.swift \
  VoiceToText/VoiceToText/Engine/ScribeLanguage.swift \
  VoiceToText/VoiceToText/Support/SpokenLanguages.swift \
  VoiceToText/VoiceToText/Support/DownloadProgressCopy.swift \
  Tests/ModelsPaneCopyHarness.swift \
  -o "$TMPDIR/models-pane-copy-harness"
"$TMPDIR/models-pane-copy-harness"

# The catalog and the model folders differ between the two slices of the app,
# so this one is built for both; the Intel build runs where Rosetta is.
sed '/^@Observable/,$d' VoiceToText/VoiceToText/Engine/ModelRegistry.swift > "$TMPDIR/ModelCatalogAndReadiness.swift"
MERGED_MODELS_SOURCES=(
  "$TMPDIR/ModelCatalogAndReadiness.swift"
  VoiceToText/VoiceToText/Support/AppLogger.swift
  VoiceToText/VoiceToText/Engine/CloudProvider.swift
  VoiceToText/VoiceToText/Engine/ConversationModelResolver.swift
  VoiceToText/VoiceToText/Engine/Intel/ModelDescriptor+Intel.swift
  VoiceToText/VoiceToText/Engine/Intel/TranscribeCppModel.swift
  VoiceToText/VoiceToText/Engine/MergedModels.swift
  VoiceToText/VoiceToText/Engine/ModelDownloadLedger.swift
  VoiceToText/VoiceToText/Engine/ModelQualityScore.swift
  VoiceToText/VoiceToText/Engine/ModelRetirement.swift
  VoiceToText/VoiceToText/Engine/ModelStorage.swift
  VoiceToText/VoiceToText/Engine/OpenAIModelCapabilities.swift
  VoiceToText/VoiceToText/Engine/ParakeetSupport.swift
  VoiceToText/VoiceToText/Engine/ScribeLanguage.swift
  VoiceToText/VoiceToText/Engine/VocabularyHint.swift
  VoiceToText/VoiceToText/Engine/WhisperKitCopies.swift
  VoiceToText/VoiceToText/Engine/WhisperKitSupport.swift
  VoiceToText/VoiceToText/Support/SpokenLanguages.swift
  Tests/MergedModelsHarness.swift
)
for ARCH in arm64 x86_64; do
  swiftc -parse-as-library -target "$ARCH-apple-macos15.0" \
    "${MERGED_MODELS_SOURCES[@]}" \
    -o "$TMPDIR/merged-models-harness-$ARCH"
  if arch "-$ARCH" /usr/bin/true 2>/dev/null; then
    # A home of its own: it creates and deletes model folders.
    mkdir -p "$TMPDIR/merged-models-home-$ARCH"
    CFFIXED_USER_HOME="$TMPDIR/merged-models-home-$ARCH" "$TMPDIR/merged-models-harness-$ARCH"
  fi
done

swiftc -parse-as-library \
  VoiceToText/VoiceToText/History/TranscriptQueue.swift \
  Tests/TranscriptQueueHarness.swift \
  -o "$TMPDIR/transcript-queue-harness"
"$TMPDIR/transcript-queue-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Dictation/DictationObstacle.swift \
  VoiceToText/VoiceToText/Dictation/DictationTakePolicy.swift \
  VoiceToText/VoiceToText/Dictation/FailureCardCopy.swift \
  VoiceToText/VoiceToText/Engine/CloudProvider.swift \
  VoiceToText/VoiceToText/Engine/TranscriptionFailure.swift \
  VoiceToText/VoiceToText/Settings/PermissionCopy.swift \
  Tests/DictationObstacleHarness.swift \
  -o "$TMPDIR/dictation-obstacle-harness"
"$TMPDIR/dictation-obstacle-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Support/UpdateFailureCopy.swift \
  Tests/UpdateFailureCopyHarness.swift \
  -o "$TMPDIR/update-failure-copy-harness"
"$TMPDIR/update-failure-copy-harness"

swiftc -parse-as-library \
  VoiceToText/VoiceToText/Remote/RemoteClient.swift \
  Tests/RemoteClientHarness.swift \
  -o "$TMPDIR/remote-client-harness"
"$TMPDIR/remote-client-harness"
