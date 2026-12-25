import AppKit
import Foundation
import Observation
import OSLog

/// Drives meeting recording: start/stop capture (mic + system audio) in the
/// background, then transcribe the finished recording in chunks and save it to
/// History. Independent of the dictation hotkey flow — a meeting never pastes
/// anywhere; it's archived for later.
@Observable
@MainActor
final class MeetingController {
    static let shared = MeetingController()

    enum State: Equatable {
        case idle
        case recording
        case transcribing
        /// Importing an uploaded audio/video file: first decode its audio, then
        /// transcribe it. The sub-phase is carried in `importStage`.
        case importing
        case error(String)
    }

    /// Sub-phase of the `.importing` state. Kept out of `State` (and out of the
    /// `.animation(value: state)` the pane uses) so the frequent extraction
    /// progress ticks update the progress bar without re-animating the card.
    enum ImportStage: Equatable {
        case extracting(Double)
        case transcribing
    }

    private(set) var state: State = .idle {
        didSet {
            updateSleepActivity()
            // Belongs to the card that was showing; a failure that saved
            // something sets it again right after setting the state.
            erroredRecording = nil
            // Every error card, in its own words, for Report a Problem.
            if case .error(let message) = state {
                RecentFailures.shared.record(message)
            }
        }
    }
    /// Only meaningful while `state == .importing`.
    private(set) var importStage: ImportStage = .extracting(0)
    /// File name of the media being imported, so the importing card can name what
    /// it's working on instead of saying "your file". Only set during `.importing`.
    private(set) var importingFileName: String?
    /// Wall-clock seconds since recording began (drives the timer in the UI).
    private(set) var elapsed: TimeInterval = 0
    /// What the recording in progress captures, for everything that says so.
    /// Fixed as it starts, unless its screen video fails along the way. Only
    /// meaningful while a conversation records.
    private(set) var capture: ConversationCapture = .audioOnly
    /// Live mic+system level, 0…1, for the recording indicator.
    /// Rolling smoothed level history (oldest → newest), driving the same
    /// waveform the dictation HUD shows. The newest sample is the current level.
    private(set) var levelHistory: [Double] = Array(repeating: 0, count: levelHistoryCount)

    static let levelHistoryCount = AudioLevel.historyCount
    /// How far the transcription or import under way is.
    let progress = TranscriptionProgress()
    /// How long the recording being transcribed ran, silence included.
    private(set) var transcribingSeconds: TimeInterval = 0
    /// True while "Remove silence" cuts the recording, before transcription
    /// starts reporting chunks.
    private(set) var isRemovingSilence = false
    /// True while a Stop & Save files its recording. `state` is
    /// `.transcribing` then — the recording is over and the controller is
    /// busy — but nothing is being transcribed, so the cards say Saving.
    private(set) var isSavingWithoutTranscript = false
    /// Set briefly after a successful save so the pane can confirm where it
    /// went. A Stop & Save's line ends "Not transcribed yet.", which stops
    /// being true once History transcribes or deletes that recording, so it
    /// goes then.
    var lastSavedSummary: String? {
        guard let lastSaved else { return nil }
        if let id = lastSaved.awaitingTranscript,
           RecordingHistoryStore.shared.entries.first(where: { $0.id == id })?.needsTranscript != true {
            return nil
        }
        return lastSaved.summary
    }

    private struct SavedNotice {
        let summary: String
        /// The History row the summary calls untranscribed; nil when it doesn't.
        let awaitingTranscript: UUID?
    }

    private var lastSaved: SavedNotice?

    /// A recording that reached History although the run ended in `.error`,
    /// so the card can offer to show it — and the quit guard can say, before
    /// quitting, that it was never transcribed.
    struct SavedRecording: Equatable {
        let historyID: UUID
        /// Why it has no transcript; nil when it has one (no speech, or a
        /// transcribed recording whose capture was interrupted).
        let untranscribedReason: String?
    }

    /// Only meaningful while `state` is `.error`; cleared by any change of it.
    private(set) var erroredRecording: SavedRecording?

    /// A recording thrown away with Discard, while its Undo is on the pane.
    /// Equal by `id`: one notice is the same notice however its window runs.
    struct DiscardedRecording: Equatable {
        let id: UUID
        /// How long it ran.
        let duration: TimeInterval
        /// Its Undo window, which the pane's ring drains.
        let countdown: UndoCountdown

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    /// The recording Discard threw away, while it can still be brought back;
    /// nil once it is gone for good.
    private(set) var discarded: DiscardedRecording?

    /// When the recording in progress began, on the `systemUptime` clock.
    /// Only meaningful while recording; the call-end offer tells recordings
    /// apart by it.
    @ObservationIgnored private(set) var recordingStartedAt: TimeInterval?
    /// When the recording last carried sound (`CallEndPolicy.isAudible`), on
    /// the same clock; its start until then. Kept out of observation: it
    /// moves at meter rate, and only the call-end offer reads it, on a clock.
    @ObservationIgnored private(set) var lastAudibleAt: TimeInterval = 0

    private let recorder = MeetingRecorder()
    /// Films the screen, for a recording that does; nil for audio only.
    private var screenVideo: ScreenVideoRecorder?
    private var elapsedTask: Task<Void, Never>?
    private var workingURL: URL?
    /// Held true while a start, stop or discard is mid-flight across its
    /// awaits, so they are mutually exclusive even though `state` only flips
    /// at specific points. Mutated only on the main actor.
    private var transitioning = false
    /// Held while a conversation records, transcribes or imports, so idle
    /// system sleep can't stop the capture mid-meeting or stall a long
    /// transcription after the user has walked away. See `updateSleepActivity`.
    @ObservationIgnored private var sleepActivity: NSObjectProtocol?
    /// The discarded recording's files, once its stop has finalized them and
    /// parked them where launch recovery won't file them; nil inside when
    /// nothing of it could be kept.
    @ObservationIgnored private var discardedTake: Task<HeldTake?, Never>?

    private init() {
        // Quitting takes the Undo down with the pane, so the discard is final.
        // Synchronous: a task would not run before the process exits.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                try? FileManager.default.removeItem(at: MeetingController.discardedDirectory)
            }
        }
    }

    var isBusy: Bool {
        if transitioning { return true }
        switch state {
        case .recording, .transcribing, .importing: return true
        case .idle, .error: return false
        }
    }

    // MARK: - Conversation shortcut

    /// Registers the optional conversation shortcut and keeps it in step with
    /// the store. Mirrors `DictationController.installHotkey()`. Call once at
    /// launch — a nil binding (the default) simply registers nothing.
    func installHotkey() {
        registerCurrentHotkey()
        HotkeyStore.shared.onMeetingChange = { [weak self] in
            Task { @MainActor in self?.registerCurrentHotkey() }
        }
    }

    func retryHotkeyRegistrationIfNeeded() {
        guard HotkeyStore.shared.meetingBinding != nil,
              !HotkeyManager.shared.isMeetingRegistered else { return }
        registerCurrentHotkey()
    }

    private func registerCurrentHotkey() {
        guard let binding = HotkeyStore.shared.meetingBinding else {
            HotkeyManager.shared.unregisterMeeting()
            return
        }
        HotkeyManager.shared.registerMeeting(binding: binding) { [weak self] in
            Task { @MainActor in self?.handleHotkeyPress() }
        }
    }

    var hotkeyState: MeetingHotkeyState {
        if transitioning { return .busy }
        switch state {
        case .idle, .error: return .idle
        case .recording: return .recording
        case .transcribing, .importing: return .busy
        }
    }

    /// One press of the conversation shortcut (or of the menu bar's matching
    /// row), routed through the same policy so the two can't diverge.
    func handleHotkeyPress() {
        switch MeetingHotkeyPolicy.action(state: hotkeyState) {
        case .start:
            AppLog.audio.info("Conversation shortcut: starting recording")
            Task { @MainActor in await startFromAnotherApp() }
        case .stopAndTranscribe:
            AppLog.audio.info("Conversation shortcut: stopping and transcribing")
            Task { @MainActor in await stopFromAnotherApp() }
        case .none:
            AppLog.audio.info("Conversation shortcut ignored while busy")
        }
    }

    // MARK: - Start

    /// A start asked for from outside the pane — the conversation shortcut,
    /// the menu bar, the call prompt's Record. It can fail on a permission or
    /// recorder error, and the user is in another app with nothing but the
    /// menu bar glyph to go on, so a failure surfaces the pane, where the
    /// error card explains it.
    func startFromAnotherApp() async {
        await start()
        if case .error = state {
            WindowOpener.shared.showMain(section: .meetings)
        }
    }

    /// A stop asked for from outside the pane — the shortcut, the card, the
    /// menu bar, the end prompt. Same reason as a failed start: a
    /// conversation that couldn't be transcribed (or saved) would otherwise
    /// only say so on a pane nobody is looking at.
    func stopFromAnotherApp(transcribe: Bool = true) async {
        if transcribe {
            await stop()
        } else {
            await stopAndSave()
        }
        if case .error = state {
            WindowOpener.shared.showMain(section: .meetings)
        }
    }

    /// Start, pressed on the pane. With one window to record and none to hand,
    /// macOS's picker asks for it first; closing the picker starts nothing.
    func startFromPane() async {
        let sources = ScreenVideoSources.shared
        sources.refresh()
        if ConversationVideoSetting.isOn, ScreenCapturePermission.isGranted, sources.source.needsWindow {
            guard await sources.pickWindow() else { return }
        }
        await start()
    }

    /// `promptForPermissions` false fails with the same error card instead of
    /// asking: the iPhone's Start can't answer a dialog on the Mac, and an
    /// unanswered microphone prompt would leave the request hanging.
    func start(promptForPermissions: Bool = true) async {
        // An update is being swapped in and the app is about to quit into it.
        guard !isBusy, !AppUpdater.shared.isFinishingInstall else { return }
        transitioning = true
        defer { transitioning = false }
        lastSaved = nil
        // A new recording takes the card the Undo is on.
        finalizeDiscard()

        let micGranted = promptForPermissions ? await MicPermission.request() : MicPermission.isGranted
        guard micGranted else {
            state = .error("Microphone access is required. Enable it in System Settings → Privacy & Security → Microphone.")
            return
        }
        guard ScreenCapturePermission.isGranted || (promptForPermissions && ScreenCapturePermission.request()) else {
            state = .error("Screen Recording permission is required to capture other participants' audio. Enable VoiceToText in System Settings → Privacy & Security → Screen Recording, then try again.")
            return
        }

        let url = Self.makeWorkingURL()
        workingURL = url
        capture = .upcoming
        let recordsScreen = capture.recordsScreen
        recorder.onLevel = { [weak self] level in self?.pushLevel(level) }
        recorder.onStopWithError = { [weak self] error in self?.handleStreamError(error) }

        // Alongside the audio, so that neither waits for the other.
        async let video = recordsScreen ? startScreenVideo(for: url) : nil
        do {
            try await recorder.start(outputURL: url)
        } catch {
            await video?.discard()
            discardWorkingFile()
            state = .error("Couldn't start recording: \(error.localizedDescription)")
            return
        }
        screenVideo = await video
        if let screenVideo { recorder.attach(video: screenVideo) }

        let start = Date()
        elapsed = 0
        resetLevels()
        let uptime = ProcessInfo.processInfo.systemUptime
        recordingStartedAt = uptime
        lastAudibleAt = uptime
        state = .recording
        startElapsedTicker(from: start)
        AppLog.audio.info("Meeting recording running")
    }

    /// Starts filming the chosen screen or window for the recording at `url`.
    /// Returns nil when it couldn't, which `capture` then says: the conversation records without
    /// its video rather than not at all.
    private func startScreenVideo(for url: URL) async -> ScreenVideoRecorder? {
        do {
            return try await ScreenVideoRecorder.start(
                url: Self.videoURL(besideAudio: url),
                subject: ScreenVideoSources.shared.subject(startedOn: HUDPanelPlacement.focusedDisplayID()),
                audioSampleRate: Int(AudioConfig.targetSampleRate),
                // Neither says anything once that recording has been filed or
                // thrown away.
                onEndedEarly: { [weak self] error in
                    guard let self, self.workingURL == url else { return }
                    self.capture = .screenFailed(reason: ScreenVideoError.reason(for: error))
                },
                onWindowHidden: { [weak self] isHidden in
                    guard let self, self.workingURL == url else { return }
                    let hidden = ConversationCapture.screenFailed(reason: ScreenVideoError.reason(for: ScreenVideoError.windowHidden))
                    if isHidden {
                        self.capture = hidden
                    } else if self.capture == hidden {
                        self.capture = .screenAndAudio
                    }
                }
            )
        } catch {
            AppLog.audio.error("Recording without screen video: \(String(describing: error), privacy: .public)")
            capture = .screenFailed(reason: ScreenVideoError.reason(for: error))
            return nil
        }
    }

    // MARK: - Stop & transcribe

    func stop() async {
        guard beginStopping() else { return }
        await finishStopping(interruption: nil)
    }

    /// Stop & Save: ends the recording and files its audio in History without
    /// transcribing it. The row waits there marked saved for later, with the
    /// Transcribe buttons a failed one gets and none of its warning.
    func stopAndSave() async {
        guard beginStopping(savingOnly: true) else { return }
        await finishStopping(interruption: nil, transcribe: false)
    }

    /// The synchronous half of a stop, shared by the user's Stop and an
    /// interruption. Flips out of `.recording` before any await so whichever
    /// comes second — a Stop/Discard racing a stream error, or the reverse —
    /// sees a non-`.recording` state and bails. Returns false if not recording.
    private func beginStopping(savingOnly: Bool = false) -> Bool {
        guard case .recording = state, !transitioning else { return false }
        transitioning = true
        stopElapsedTicker()
        resetLevels()
        // Clear any chunk counts from a prior transcription before showing the
        // card, so the brief stopCapture teardown can't flash a stale "3/3".
        progress.reset()
        transcribingSeconds = elapsed
        // Before the state, so the card that appears already says Saving.
        isSavingWithoutTranscript = savingOnly
        state = .transcribing
        return true
    }

    /// Finalizes, transcribes and archives what was captured. `interruption` is
    /// the error that ended the recording when the user didn't; the card then
    /// says why it stopped and that the audio up to that point was kept.
    /// `transcribe` false (Stop & Save) archives it untranscribed.
    private func finishStopping(interruption: Error?, transcribe: Bool = true) async {
        defer {
            transitioning = false
            isSavingWithoutTranscript = false
        }
        let result = await recorder.stop()
        // After the audio, whose last words are its soundtrack's too.
        let videoURL = await screenVideo?.stop()
        screenVideo = nil
        guard let result, MeetingInterruption.shouldSalvage(capturedSeconds: result.duration) else {
            // nil also means finalize and the header repair both failed (the disk
            // erroring as the file closed), yet the file can hold the whole
            // conversation. Leave that for launch-time recovery, never delete it.
            let onDisk = result == nil ? workingURL.map(Self.wavDuration(at:)) ?? 0 : 0
            if MeetingInterruption.shouldSalvage(capturedSeconds: onDisk) {
                workingURL = nil
                state = .error(MeetingInterruption.unfinishedMessage(
                    interruption: interruption,
                    capturedSeconds: onDisk
                ))
                return
            }
            discardWorkingFile()
            state = .error(interruption.map {
                MeetingInterruption.message(
                    for: $0,
                    capturedSeconds: result?.duration ?? 0,
                    transcriptionIssue: nil
                )
            } ?? "The conversation was too short to save.")
            return
        }
        // The recorder finalized the file at the same working URL.
        let archived = await archive(
            url: result.url,
            duration: result.duration,
            video: videoURL,
            videoOutcome: ScreenVideoOutcome(capture: capture, hasVideo: videoURL != nil),
            transcribe: transcribe
        )
        workingURL = nil
        guard let interruption else {
            finish(archived)
            return
        }
        state = .error(MeetingInterruption.message(
            for: interruption,
            capturedSeconds: result.duration,
            transcriptionIssue: archived.issue
        ))
        erroredRecording = archived.saved
    }

    // MARK: - Import a file

    /// Transcribes an uploaded audio or video file and archives it to History as
    /// a conversation. Decodes the file's audio into a working WAV first (so a
    /// video is treated exactly like a recorded conversation), then runs the same
    /// transcribe-and-save path as `stop()`.
    func importMedia(url: URL) async {
        guard !isBusy, !AppUpdater.shared.isFinishingInstall else { return }
        transitioning = true
        defer { transitioning = false }
        lastSaved = nil
        finalizeDiscard()

        let name = url.lastPathComponent
        let working = Self.makeWorkingURL()
        workingURL = working
        importStage = .extracting(0)
        importingFileName = name
        // The name is the importing card's subject; every exit below has either
        // folded it into its message or has no card left to label.
        defer { importingFileName = nil }
        state = .importing

        do {
            try await AudioFileExtractor.extractToWAV(
                source: url,
                destination: working,
                onProgress: { fraction in
                    Task { @MainActor [weak self] in
                        // Ignore a late progress hop that lands after we've moved
                        // on to the transcribe stage (or finished entirely).
                        guard let self,
                              case .importing = self.state,
                              case .extracting = self.importStage else { return }
                        self.importStage = .extracting(fraction)
                    }
                }
            )
        } catch {
            discardWorkingFile()
            state = .error("Couldn't import “\(name)” — \(error.localizedDescription)")
            return
        }

        let duration = Self.wavDuration(at: working)
        guard duration >= 1.0 else {
            discardWorkingFile()
            state = .error("“\(name)” is too short to transcribe.")
            return
        }

        importStage = .transcribing
        let archived = await archive(
            url: working,
            duration: duration,
            sourceLabel: name
        )
        workingURL = nil
        finish(archived, fileName: name)
    }

    /// Surfaces a pre-flight import failure — a drop we can't accept at all — in
    /// the pane's usual error slot, so a rejected file says why instead of
    /// vanishing. Ignored while busy: a drag that lands mid-recording must not
    /// disturb the state machine, and the drop already bounces back visibly.
    func rejectImport(_ message: String) {
        guard !isBusy else { return }
        lastSaved = nil
        state = .error(message)
    }

    // MARK: - Transcribe & archive (shared by stop, Stop & Save and import)

    /// What `archive` did: the transcription `issue` (nil = clean), a success
    /// `summary`, and the History row it filed, if the store took it.
    private struct Archived {
        let issue: MeetingTranscriptionIssue?
        let summary: String?
        let saved: SavedRecording?
        /// True when it was filed without a transcript on purpose (Stop & Save).
        var awaitsTranscript = false
    }

    /// Transcribes the WAV at `url` with the active model and files it into
    /// History as a conversation. Never throws — on any failure the audio is
    /// still archived, as a row marked untranscribed with the reason, so a long
    /// recording is never lost over a transcription hiccup and can be
    /// transcribed again from History. `sourceLabel` names the uploaded file
    /// when this came from an import, so the confirmation says which file
    /// landed rather than just how long it was. Drives `progress` as it goes. With "Remove silence" on, the file is cut
    /// first, and both the transcript and the History row get the cut audio;
    /// with "Keep original" too, the untouched file is filed with the row.
    ///
    /// `transcribe` false is Stop & Save: no engine is loaded and nothing is
    /// uploaded; the audio (silence still removed, when that is on) is filed
    /// as a row saved for later, which is a success, not an issue.
    ///
    /// `video` is the conversation's screen video, filed with the row as it
    /// was recorded: "Remove silence" cuts only the audio.
    private func archive(
        url: URL,
        duration: Double,
        video: URL? = nil,
        videoOutcome: ScreenVideoOutcome = .notRequested,
        sourceLabel: String? = nil,
        transcribe: Bool = true
    ) async -> Archived {
        progress.reset()
        transcribingSeconds = duration
        defer { progress.reset() }

        var url = url
        var duration = duration
        var untrimmedDuration: Double?
        var original: (fileURL: URL, durationSeconds: Double)?
        if ConversationSilenceTrimmer.isEnabled {
            isRemovingSilence = true
            if let trim = await ConversationSilenceTrimmer.trim(
                url: url,
                keepingOriginal: ConversationSilenceTrimmer.keepsOriginal
            ) {
                if trim.keptOriginal { original = (url, trim.originalSeconds) }
                url = trim.trimmedURL
                duration = trim.keptSeconds
                untrimmedDuration = trim.originalSeconds
            }
            isRemovingSilence = false
        }

        let transcript: String
        // Recorded on the row whether or not it could be used, so the row
        // names the model the conversation was meant for.
        let model = ModelRegistry.shared.conversationModel
        var issue: MeetingTranscriptionIssue?
        if !transcribe {
            transcript = RecordingHistoryEntry.placeholderTranscript
        } else if let model,
           let engine = await ModelRegistry.shared.prepareBackgroundEngine(id: model.id) {
            do {
                let text = try await MeetingTranscriber.transcribe(
                    url: url,
                    engine: engine,
                    corrections: TermCorrectionStore.shared.corrections,
                    onProgress: { [progress] done, total in progress.note(completed: done, total: total) },
                    onFixes: { TermCorrectionStore.shared.noteFixes($0) }
                )
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    transcript = "(No speech detected.)"
                    issue = .noSpeech
                } else {
                    transcript = text
                }
            } catch {
                AppLog.audio.error("Conversation transcription failed: \(error.localizedDescription, privacy: .public)")
                transcript = RecordingHistoryEntry.placeholderTranscript
                issue = .failed(error, provider: model.backend.cloudProvider?.displayName)
            }
        } else {
            transcript = RecordingHistoryEntry.placeholderTranscript
            issue = Self.unavailableModelIssue(model)
        }

        let status: RecordingHistoryEntry.Status? = transcribe
            ? issue?.historyReason.map { .init(kind: .failed, message: $0) }
            : .savedForLater
        let id = RecordingHistoryStore.shared.ingest(
            fileURL: url,
            transcript: transcript,
            durationSeconds: duration,
            model: model,
            source: .meeting,
            status: status,
            original: original,
            video: video
        )
        // Not filed: the original stays in MeetingsTemp for launch recovery,
        // as an unfiled recording always has; the trimmed copy is redundant.
        if id == nil, original != nil {
            try? FileManager.default.removeItem(at: url)
        }
        let saved = id.map { SavedRecording(historyID: $0, untranscribedReason: status?.message) }
        guard issue == nil else { return Archived(issue: issue, summary: nil, saved: saved) }
        let summary: String
        let originalNote = original == nil ? "" : ", original kept"
        switch (sourceLabel, untrimmedDuration) {
        case let (name?, untrimmed?):
            summary = "Transcribed “\(name)” (\(duration.formattedClock), silence removed from \(untrimmed.formattedClock)\(originalNote)) — saved to History."
        case let (name?, nil):
            summary = "Transcribed “\(name)” (\(duration.formattedClock)) — saved to History."
        case let (nil, untrimmed?):
            summary = "Saved a \(duration.formattedClock) recording to History (silence removed from \(untrimmed.formattedClock)\(originalNote))."
        case (nil, nil):
            summary = "Saved a \(duration.formattedClock) recording to History."
        }
        let notes = [videoOutcome.note, transcribe ? nil : "Not transcribed yet."].compactMap { $0 }
        return Archived(
            issue: nil,
            summary: ([summary] + notes).joined(separator: " "),
            saved: saved,
            awaitsTranscript: !transcribe
        )
    }

    /// Why no engine came back for `model`, as specifically as the registry
    /// can tell: no model, a cloud model without its key, or the error its
    /// last load attempt left in `readiness`.
    private static func unavailableModelIssue(_ model: ModelDescriptor?) -> MeetingTranscriptionIssue {
        guard let model else {
            return .noModel(named: nil, missingKeyFor: nil, loadFailure: nil)
        }
        let provider = model.backend.cloudProvider
        var loadFailure: String?
        if case .failed(let reason) = ModelRegistry.shared.readiness(for: model.id) {
            loadFailure = reason
        }
        return .noModel(
            named: model.displayName,
            missingKeyFor: provider.flatMap { $0.hasAPIKey ? nil : $0 },
            loadFailure: loadFailure
        )
    }

    /// Settles the state machine after a stop or import finishes. `fileName`
    /// names an imported file in a failure message.
    private func finish(_ archived: Archived, fileName: String? = nil) {
        if let issue = archived.issue {
            state = .error(issue.message(fileName: fileName))
            erroredRecording = archived.saved
        } else {
            lastSaved = archived.summary.map {
                SavedNotice(summary: $0, awaitingTranscript: archived.awaitsTranscript ? archived.saved?.historyID : nil)
            }
            state = .idle
        }
    }

    /// Duration of a finalized mono 16-bit WAV from its byte length — avoids
    /// re-decoding just to learn how long the extracted audio is.
    private static func wavDuration(at url: URL) -> Double {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let sampleBytes = max(0, size - WAVEncoder.headerSize)
        return Double(sampleBytes / 2) / AudioConfig.targetSampleRate
    }

    // MARK: - Discard

    /// The discarded recording's files, parked in `discardedDirectory`, or
    /// where they were if they couldn't be moved.
    private struct HeldTake {
        let audio: URL
        let duration: Double
        let video: URL?
        let videoOutcome: ScreenVideoOutcome
    }

    /// Discard: the recording stops at once and is thrown away — but only
    /// after `ConversationDiscardPolicy.undoSeconds`, during which the pane
    /// offers Undo. Meanwhile the audio (and screen video) is finalized as a
    /// stop would, and parked out of launch recovery's reach, so a quit or a
    /// crash in the window doesn't bring it back as a recovered recording.
    ///
    /// Flips out of `.recording` before any await, as `cancel()` does, and
    /// holds `transitioning` until the files are settled, so no new recording
    /// can start on the recorder still finishing this one. An Undo pressed
    /// before then waits for them (`undoDiscard`).
    func discard() async {
        guard case .recording = state, !transitioning else { return }
        // Under a second: nothing that short is worth saving, so nothing is
        // worth an Undo either.
        guard MeetingInterruption.shouldSalvage(capturedSeconds: elapsed) else { return await cancel() }
        transitioning = true
        defer { transitioning = false }
        stopElapsedTicker()
        let length = elapsed
        resetLevels()
        elapsed = 0
        let take = Task { @MainActor in await self.parkDiscardedTake() }
        let id = UUID()
        let countdown = UndoCountdown(duration: ConversationDiscardPolicy.undoSeconds) { [weak self] in
            guard let self, self.discarded?.id == id else { return }
            self.finalizeDiscard()
        }
        discardedTake = take
        discarded = DiscardedRecording(id: id, duration: length, countdown: countdown)
        state = .idle
        AppLog.audio.info("Meeting recording discarded; held for Undo")
        _ = await take.value
    }

    /// Undo on the discard notice: files the recording the way Stop & Save
    /// does — in History, untranscribed, its row offering Transcribe —
    /// rather than reopening a recording whose capture has already stopped.
    /// Nothing the user had just thrown away is uploaded or transcribed
    /// without a second say, and the row's Transcribe is one click away.
    func undoDiscard() async {
        guard let notice = discarded, let take = discardedTake else { return }
        switch state {
        case .idle, .error: break
        case .recording, .transcribing, .importing: return
        }
        clearDiscard()
        lastSaved = nil
        AppLog.audio.info("Discarded meeting recording restored")

        // The Saving card Stop & Save shows, holding the recording's length.
        // `.transcribing` before the await, so nothing can start meanwhile.
        elapsed = notice.duration
        progress.reset()
        isSavingWithoutTranscript = true
        state = .transcribing
        defer { isSavingWithoutTranscript = false }

        // Usually in hand already; a long screen video can take a moment.
        guard let held = await take.value else {
            state = .error("The discarded recording couldn't be brought back: nothing of it was kept.")
            return
        }
        // Back where an unfiled recording waits, so one History can't take
        // is left to launch recovery, like any other.
        let audio = Self.move(held.audio, to: Self.meetingsTempDirectory) ?? held.audio
        let video = held.video.map { Self.move($0, to: Self.meetingsTempDirectory) ?? $0 }
        workingURL = audio
        let archived = await archive(
            url: audio,
            duration: held.duration,
            video: video,
            videoOutcome: held.videoOutcome,
            transcribe: false
        )
        workingURL = nil
        finish(archived)
    }

    /// Lets the discarded recording go for good: its notice comes down and
    /// its files are deleted. Runs when the Undo window lapses, and early
    /// when a new recording or import takes the card. A no-op when nothing
    /// is held.
    private func finalizeDiscard() {
        guard let take = clearDiscard() else { return }
        AppLog.audio.info("Discarded meeting recording deleted")
        Task {
            guard let held = await take.value else { return }
            try? FileManager.default.removeItem(at: held.audio)
            if let video = held.video { try? FileManager.default.removeItem(at: video) }
        }
    }

    /// Takes the discard notice down with its Undo window closed, for Undo
    /// and for the end of the window alike. Returns the files it held, now
    /// the caller's to file or delete; nil when nothing is held.
    @discardableResult
    private func clearDiscard() -> Task<HeldTake?, Never>? {
        discarded?.countdown.cancel()
        discarded = nil
        defer { discardedTake = nil }
        return discardedTake
    }

    /// The stop half of a discard: finalizes what was captured, as a stop
    /// would, and parks it in `discardedDirectory` for the Undo window. A
    /// file the disk wouldn't let close is kept all the same
    /// (`unclosedWorkingFile`), and one that won't move is held where it is,
    /// out of the Undo's reach only by a crash (launch recovery would file
    /// it). Nil, with the working files deleted, only when nothing worth
    /// an Undo came of it.
    private func parkDiscardedTake() async -> HeldTake? {
        let result = await recorder.stop()
        // After the audio, whose last words are its soundtrack's too.
        let videoURL = await screenVideo?.stop()
        screenVideo = nil
        // Read once the video has stopped: its failure can still change it.
        let outcome = ScreenVideoOutcome(capture: capture, hasVideo: videoURL != nil)
        guard let captured = result.map({ (url: $0.url, duration: $0.duration) }) ?? unclosedWorkingFile() else {
            discardWorkingFile()
            return nil
        }
        workingURL = nil
        let directory = Self.discardedDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let audio = Self.move(captured.url, to: directory) ?? captured.url
        let video = videoURL.map { Self.move($0, to: directory) ?? $0 }
        return HeldTake(audio: audio, duration: captured.duration, video: video, videoOutcome: outcome)
    }

    /// The working file a failed stop left behind (finalize and the header
    /// repair both failed: the disk), and how much it holds, when that is
    /// worth an Undo. `finishStopping` keeps such a file for launch recovery
    /// rather than delete it; here the header gets one more try first.
    private func unclosedWorkingFile() -> (url: URL, duration: Double)? {
        guard let url = workingURL else { return nil }
        _ = StreamingWAVWriter.repairHeaderInPlace(at: url)
        let duration = Self.wavDuration(at: url)
        return MeetingInterruption.shouldSalvage(capturedSeconds: duration) ? (url, duration) : nil
    }

    /// Moves `url` into `directory` under its own name; nil if it couldn't.
    /// Already there, it stays put.
    private static func move(_ url: URL, to directory: URL) -> URL? {
        let destination = directory.appendingPathComponent(url.lastPathComponent, isDirectory: false)
        guard destination.standardizedFileURL != url.standardizedFileURL else { return url }
        do {
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        } catch {
            AppLog.audio.error("Couldn't move \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Cancel / errors

    /// Throws the recording away at once, with none of Discard's Undo: Discard
    /// on a take under a second, and the scripted remote check
    /// (`debugRemoteStopCancels`), which must leave nothing behind.
    func cancel() async {
        guard case .recording = state, !transitioning else { return }
        transitioning = true
        defer { transitioning = false }
        stopElapsedTicker()
        // Flip out of .recording synchronously, before the await, so a racing
        // stop() sees a non-.recording state and bails — no spurious "too short
        // to save" error and no concurrent recorder teardown.
        resetLevels()
        elapsed = 0
        state = .idle
        await recorder.cancel()
        await screenVideo?.discard()
        screenVideo = nil
        discardWorkingFile()
        AppLog.audio.info("Meeting recording cancelled")
    }

    func dismissError() {
        if case .error = state { state = .idle }
    }

    // MARK: - Quit

    /// Brings the conversation work in flight to a saved end so the app can
    /// quit: a recording goes through the normal stop → transcribe → archive
    /// path, and a transcription or import already under way is waited out.
    /// Returns once nothing is busy.
    func finishForQuit() async {
        while isBusy, !Task.isCancelled {
            if case .recording = state, !transitioning {
                await stop()
            } else {
                // A start, stop, discard or import is mid-flight and settles the
                // state itself; wait for it rather than race it.
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// The stream stopped on its own or the disk write failed. Saves and
    /// transcribes everything captured so far through the normal stop path —
    /// the conversation up to this point is exactly what the user wants back.
    /// No-op if the user already pressed Stop or Discard.
    private func handleStreamError(_ error: Error) {
        guard beginStopping() else { return }
        AppLog.audio.error("Meeting recording interrupted, saving what was captured: \(error.localizedDescription, privacy: .public)")
        Task { @MainActor in
            await finishStopping(interruption: error)
            // Always an error card — the recording stopped without the user —
            // and the user may be in another app, believing it still records.
            if case .error = state {
                WindowOpener.shared.showMain(section: .meetings)
            }
        }
    }

    // MARK: - Helpers

    /// Follows `state` rather than each path in and out of it, so every exit
    /// (Stop, Discard, an interruption, an import finishing or failing) lets
    /// the Mac sleep again, and no future exit can forget to.
    private func updateSleepActivity() {
        let working: Bool
        switch state {
        case .recording, .transcribing, .importing: working = true
        case .idle, .error: working = false
        }
        if working, sleepActivity == nil {
            sleepActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled],
                reason: "Recording or transcribing a conversation"
            )
        } else if !working, let activity = sleepActivity {
            ProcessInfo.processInfo.endActivity(activity)
            sleepActivity = nil
        }
    }

    private func discardWorkingFile() {
        if let url = workingURL {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: Self.videoURL(besideAudio: url))
        }
        workingURL = nil
    }

    /// Smooths the incoming level the same way the dictation HUD does and pushes
    /// it onto the rolling history that drives the waveform.
    private func pushLevel(_ level: Double) {
        let smoothed = AudioLevel.smoothed(previous: levelHistory.last ?? 0, raw: level)
        if CallEndPolicy.isAudible(smoothed) {
            lastAudibleAt = ProcessInfo.processInfo.systemUptime
        }
        var history = levelHistory
        history.removeFirst()
        history.append(smoothed)
        levelHistory = history
    }

    private func resetLevels() {
        levelHistory = Array(repeating: 0, count: Self.levelHistoryCount)
    }

    private func startElapsedTicker(from start: Date) {
        elapsedTask?.cancel()
        elapsedTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.state == .recording else { return }
                self.elapsed = Date().timeIntervalSince(start)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func stopElapsedTicker() {
        elapsedTask?.cancel()
        elapsedTask = nil
    }

    private static var meetingsTempDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("VoiceToText/MeetingsTemp", isDirectory: true)
    }

    /// Where a discarded recording waits out its Undo. Launch recovery
    /// deletes it rather than filing what is in it: a discard the app quit
    /// or crashed during is final.
    private static var discardedDirectory: URL {
        meetingsTempDirectory.appendingPathComponent("Discarded", isDirectory: true)
    }

    private static func makeWorkingURL() -> URL {
        let dir = meetingsTempDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(UUID().uuidString).wav", isDirectory: false)
    }

    /// Where a recording's screen video is written: beside its audio, under the
    /// same name, which is how launch recovery knows they belong together.
    private static func videoURL(besideAudio url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension(RecordingHistoryEntry.videoExtension)
    }

    /// Reclaims meeting recordings stranded in the temp directory by a crash,
    /// force quit, or power loss (mid-recording or mid-transcribe). Repairs the
    /// WAV header from the bytes on disk and files the audio into History,
    /// marked untranscribed so its row offers to transcribe it; deletes
    /// anything too short to matter. Call once at launch. Without it, an
    /// interrupted meeting is both lost (header still says 0 bytes) and leaked
    /// (never reclaimed).
    /// The entry is dated when the recording began (the WAV was created at
    /// start), not when it was found, so it files beside that day's work.
    /// A screen video left beside the audio is filed with it, if it plays.
    static func recoverOrphanedTempFiles() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: meetingsTempDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .creationDateKey]
        ) else { return }
        // Silence-removal copies, never recordings of their own: the original
        // each was cut from is still here as a `.wav`, whole.
        try? fm.removeItem(at: meetingsTempDirectory.appendingPathComponent(
            ConversationSilenceTrimmer.scratchFolderName,
            isDirectory: true
        ))
        // Discarded, and never brought back before the app went away.
        try? fm.removeItem(at: discardedDirectory)
        let videos = Set(files.filter { $0.pathExtension == RecordingHistoryEntry.videoExtension }.map(\.lastPathComponent))
        for url in files where url.pathExtension == "wav" {
            let recordedAt = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            let repaired = StreamingWAVWriter.repairHeaderInPlace(at: url)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let duration = Double(max(0, size - 44) / 2) / AudioConfig.targetSampleRate
            let videoURL = videoURL(besideAudio: url)
            guard repaired, duration >= 1.0 else {
                try? fm.removeItem(at: url)
                try? fm.removeItem(at: videoURL)
                continue
            }
            let file = { (video: URL?) in
                _ = RecordingHistoryStore.shared.ingest(
                    fileURL: url,
                    transcript: RecordingHistoryEntry.placeholderTranscript,
                    durationSeconds: duration,
                    model: nil,
                    source: .meeting,
                    createdAt: recordedAt,
                    status: .init(kind: .failed, message: "Recovered after VoiceToText quit before transcribing it."),
                    video: video
                )
            }
            guard videos.contains(videoURL.lastPathComponent) else {
                file(nil)
                continue
            }
            // Only a video waits to be filed: opening one takes a moment.
            Task {
                if await ScreenVideoWriter.isPlayable(videoURL) {
                    file(videoURL)
                } else {
                    try? FileManager.default.removeItem(at: videoURL)
                    file(nil)
                }
            }
        }
        // A video whose audio is already in History, or gone.
        for url in files where videos.contains(url.lastPathComponent) {
            let audio = url.deletingPathExtension().appendingPathExtension("wav")
            if !files.contains(where: { $0.lastPathComponent == audio.lastPathComponent }) {
                try? fm.removeItem(at: url)
            }
        }
    }
}
