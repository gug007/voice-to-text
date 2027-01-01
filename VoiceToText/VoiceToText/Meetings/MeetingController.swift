import AppKit
import Foundation
import Observation
import OSLog

/// Drives meeting recording: start/stop capture (mic + system audio) in the
/// background and file the finished recording in History, where
/// `TranscriptRegenerator` transcribes it while the next one can already
/// record. Imports files too, transcribing those itself. Independent of the
/// dictation hotkey flow — a meeting never pastes anywhere; it's archived for
/// later.
@Observable
@MainActor
final class MeetingController {
    static let shared = MeetingController()

    enum State: Equatable {
        case idle
        case recording
        /// The recording is over and its audio is being filed in History.
        case saving
        /// Importing an uploaded audio/video file: first decode its audio, then
        /// transcribe it. The sub-phase is carried in `importStage`.
        case importing
        case error(String)
    }

    /// Sub-phase of the `.importing` state. Kept out of `State` (and out of the
    /// `.animation(value: state)` the pane uses) so the frequent extraction
    /// progress ticks update the progress bar without re-animating the card.
    enum ImportStage: Equatable {
        /// Something else is being transcribed first.
        case waiting
        case extracting(Double)
        case transcribing
        /// Cancelled, until whatever is running has returned.
        case stopping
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
    var importStage: ImportStage {
        let isStopping = importJob.flatMap { TranscriptRegenerator.shared.queue.phase(of: $0.id) } == .stopping
        return isStopping ? .stopping : runningImportStage
    }
    private var runningImportStage: ImportStage = .waiting
    /// File name of the media being imported, so the importing card can name what
    /// it's working on instead of saying "your file". Only set during `.importing`.
    var importingFileName: String? { importJob?.fileName }
    /// Wall-clock seconds since recording began (drives the timer in the UI).
    private(set) var elapsed: TimeInterval = 0
    /// What the recording in progress captures, for everything that says so.
    /// Fixed as it starts, unless its screen video fails along the way. Only
    /// meaningful while a conversation records.
    private(set) var capture: ConversationCapture = .audioOnly
    /// The microphone the recording started with, which the one macOS uses now
    /// need not be. Only meaningful while a conversation records.
    private(set) var recordedMicrophoneName: String?
    /// Set while the recording gets nothing from its microphone. Only
    /// meaningful while a conversation records.
    private(set) var microphoneLoss: MicrophoneLoss?
    /// Live mic+system level, 0…1, for the recording indicator.
    /// Rolling smoothed level history (oldest → newest), driving the same
    /// waveform the dictation HUD shows. The newest sample is the current level.
    private(set) var levelHistory: [Double] = Array(repeating: 0, count: levelHistoryCount)

    static let levelHistoryCount = AudioLevel.historyCount
    /// How far the import under way is.
    let progress = TranscriptionProgress()
    /// How long the file being imported runs, silence included.
    private(set) var importingSeconds: TimeInterval = 0
    /// True while "Remove silence" cuts the recording, before it is filed or,
    /// for an import, transcribed.
    private(set) var isRemovingSilence = false
    /// Set after a successful save so the pane can confirm where it went, until
    /// it is closed there or the next recording or file starts. Goes once
    /// History deletes the recording.
    var savedNotice: ConversationSavedNotice? {
        guard let lastSaved, !lastSaved.isDismissed else { return nil }
        if let id = lastSaved.conversationID, RecordingHistoryStore.shared.entry(id) == nil { return nil }
        return lastSaved.notice
    }

    /// The same for the iPhone, in one sentence, whatever the pane has closed.
    /// Says "Not transcribed yet." for as long as the recording waits for the
    /// user to transcribe it, which on the pane its row says.
    var lastSavedSummary: String? {
        guard let lastSaved else { return nil }
        let sentence = lastSaved.notice.sentence
        guard let id = lastSaved.conversationID else { return sentence }
        guard let entry = RecordingHistoryStore.shared.entry(id) else { return nil }
        let isWaiting = entry.isSavedForLater && TranscriptRegenerator.shared.queue.phase(of: id) == nil
        return isWaiting ? "\(sentence) Not transcribed yet." : sentence
    }

    private struct SavedNotice {
        let notice: ConversationSavedNotice
        /// The History row of a recorded conversation; nil for an import.
        let conversationID: UUID?
        /// Closed on the pane.
        var isDismissed = false
    }

    private var lastSaved: SavedNotice?

    /// Closes the pane's confirmation: its ×, and leaving the page.
    func dismissSavedNotice() {
        guard lastSaved?.isDismissed == false else { return }
        lastSaved?.isDismissed = true
    }

    /// A recording that reached History although the run ended in `.error`,
    /// so the card can offer to show it — and the quit guard can say, before
    /// quitting, that an import was never transcribed.
    struct SavedRecording: Equatable {
        /// Why an import has no transcript; nil when it has one (no speech),
        /// and for an interrupted conversation, whose transcript is queued.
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
    /// The model picked when the recording was stopped, until it is filed and
    /// its transcript queued. Removing silence takes a while, and a pick made
    /// meanwhile is for the next one.
    private var modelAtStop: ModelDescriptor?
    /// Held true while a start, stop or discard is mid-flight across its
    /// awaits, so they are mutually exclusive even though `state` only flips
    /// at specific points. Mutated only on the main actor.
    private var transitioning = false
    private struct ImportJob {
        /// Its place in the transcription queue.
        let id: UUID
        let fileName: String
        /// What `cancelImport` stops.
        let task: Task<Void, Never>
    }

    /// The import under way.
    private var importJob: ImportJob?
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
                ElevenLabsTranscriptionEngine.removeUploads()
            }
        }
    }

    private var work: ConversationWork {
        let recorder: ConversationWork.Recorder
        switch state {
        case .idle, .error: recorder = .free
        case .recording: recorder = .recording
        case .saving: recorder = .saving
        case .importing: recorder = .importing
        }
        return ConversationWork(
            recorder: recorder,
            isTransitioning: transitioning,
            hasTranscripts: !TranscriptRegenerator.shared.queue.isEmpty
        )
    }

    /// Whether the recorder can't take a new conversation or file: one is
    /// recording, being saved or being imported, or about to be. A transcript
    /// running for a conversation already in History doesn't count; see
    /// `hasPendingWork`.
    var isRecorderBusy: Bool { work.isRecorderBusy }

    /// Whether anything is left that quitting, an update or sleep would cut
    /// off: the recorder's own work, or a transcript queued or running.
    var hasPendingWork: Bool { work.isPending }

    /// Whether the conversation model has to hold still. Not while one
    /// records: `beginStopping` reads the pick, and it can change until then.
    var holdsConversationModel: Bool { work.holdsModel }

    /// Whether deleting the model `id` would take it from work under way: a
    /// queued transcript, or the conversation still to be handed to it.
    func isUsing(modelID id: String) -> Bool {
        TranscriptRegenerator.shared.queue.uses(modelID: id)
            || modelAtStop?.id == id
            || (isRecorderBusy && ModelRegistry.shared.conversationModel?.id == id)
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

    var hotkeyState: MeetingHotkeyState { work.hotkeyState }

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
    /// conversation that couldn't be saved would otherwise only say so on a
    /// pane nobody is looking at.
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
        guard !isRecorderBusy, !AppUpdater.shared.isFinishingInstall else { return }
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
        microphoneLoss = nil
        recorder.onMicrophoneLoss = { [weak self] loss in self?.microphoneLoss = loss }

        // Alongside the audio, so that neither waits for the other.
        async let video = recordsScreen ? startScreenVideo(for: url) : nil
        do {
            recordedMicrophoneName = try await recorder.start(outputURL: url)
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

    /// Stop & Transcribe: ends the recording, files its audio in History and
    /// queues its transcript there. Returns once it is filed, with the
    /// recorder free for the next conversation.
    func stop() async {
        guard beginStopping() else { return }
        await finishStopping(interruption: nil)
    }

    /// Stop & Save: ends the recording and files its audio in History without
    /// transcribing it. The row waits there marked saved for later, with the
    /// Transcribe buttons a failed one gets and none of its warning.
    func stopAndSave() async {
        guard beginStopping() else { return }
        await finishStopping(interruption: nil, transcribe: false)
    }

    /// The synchronous half of a stop, shared by the user's Stop and an
    /// interruption. Flips out of `.recording` before any await so whichever
    /// comes second — a Stop/Discard racing a stream error, or the reverse —
    /// sees a non-`.recording` state and bails. Returns false if not recording.
    private func beginStopping() -> Bool {
        guard case .recording = state, !transitioning else { return false }
        transitioning = true
        stopElapsedTicker()
        resetLevels()
        ModelRegistry.shared.moveOffClosedModels()
        modelAtStop = ModelRegistry.shared.conversationModel
        state = .saving
        return true
    }

    /// Finalizes and files what was captured, and queues its transcript.
    /// `interruption` is the error that ended the recording when the user
    /// didn't; the card then says why it stopped and that the audio up to that
    /// point was kept. `transcribe` false (Stop & Save) leaves it untranscribed.
    private func finishStopping(interruption: Error?, transcribe: Bool = true) async {
        defer {
            transitioning = false
            modelAtStop = nil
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
                MeetingInterruption.message(for: $0, capturedSeconds: result?.duration ?? 0)
            } ?? "The conversation was too short to save.")
            return
        }
        // The recorder finalized the file at the same working URL.
        let id = await fileConversation(
            url: result.url,
            duration: result.duration,
            video: videoURL,
            videoOutcome: ScreenVideoOutcome(capture: capture, hasVideo: videoURL != nil),
            model: modelAtStop,
            transcribe: transcribe
        )
        guard id != nil, let interruption else { return }
        state = .error(MeetingInterruption.message(for: interruption, capturedSeconds: result.duration))
        erroredRecording = SavedRecording(untranscribedReason: nil)
    }

    // MARK: - Import a file

    /// Transcribes an uploaded audio or video file and archives it to History as
    /// a conversation. Decodes the file's audio into a working WAV first (so a
    /// video is treated exactly like a recorded conversation), then runs the same
    /// transcribe-and-save path as `stop()`.
    func importMedia(url: URL) async {
        guard !isRecorderBusy, !AppUpdater.shared.isFinishingInstall else { return }
        transitioning = true
        defer { transitioning = false }
        lastSaved = nil
        finalizeDiscard()

        // One task, so that Cancel reaches whatever it is doing.
        let id = UUID()
        let work = Task { await runImport(url: url, id: id) }
        runningImportStage = .waiting
        importJob = ImportJob(id: id, fileName: url.lastPathComponent, task: work)
        // The name is the importing card's subject; every exit has either
        // folded it into its message or has no card left to label.
        defer { importJob = nil }
        state = .importing
        await work.value
    }

    /// Cancel on the importing card: the file is dropped, with nothing filed
    /// and its working copies deleted, once whatever is running has returned.
    func cancelImport() {
        guard let importJob else { return }
        TranscriptRegenerator.shared.stop(importJob.id)
        importJob.task.cancel()
    }

    private func runImport(url: URL, id: UUID) async {
        let name = url.lastPathComponent
        ModelRegistry.shared.moveOffClosedModels()
        // Recorded on the row whether or not it could be used, so the row
        // names the model the file was meant for.
        let model = ModelRegistry.shared.conversationModel
        guard await TranscriptRegenerator.shared.waitForImportTurn(id: id, modelID: model?.id) else {
            state = .idle
            return
        }
        defer { TranscriptRegenerator.shared.endImportTurn() }

        let working = Self.makeWorkingURL()
        workingURL = working
        runningImportStage = .extracting(0)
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
                              case .extracting = self.runningImportStage else { return }
                        self.runningImportStage = .extracting(fraction)
                    }
                }
            )
        } catch {
            discardWorkingFile()
            state = Task.isCancelled ? .idle : .error("Couldn't import “\(name)” — \(error.localizedDescription)")
            return
        }

        let duration = Self.wavDuration(at: working)
        guard duration >= 1.0 else {
            discardWorkingFile()
            state = .error("“\(name)” is too short to transcribe.")
            return
        }

        progress.reset()
        importingSeconds = duration
        runningImportStage = .transcribing
        let audio = await removingSilence(from: working, duration: duration)
        let (transcript, issue) = await transcribeImport(at: audio.url, model: model)
        progress.reset()
        // Whatever came back, a cancelled import files nothing.
        guard !Task.isCancelled else {
            try? FileManager.default.removeItem(at: audio.url)
            discardWorkingFile()
            state = .idle
            return
        }

        let status = issue?.historyReason.map { RecordingHistoryEntry.Status(kind: .failed, message: $0) }
        let rowID = file(audio, transcript: transcript, model: model, status: status, sourceFileName: name)
        workingURL = nil
        if let issue {
            state = .error(issue.message(fileName: name))
            if rowID != nil { erroredRecording = SavedRecording(untranscribedReason: status?.message) }
        } else if rowID == nil {
            state = .error("“\(name)” couldn't be saved to History.")
        } else {
            lastSaved = SavedNotice(
                notice: .file(named: name, length: audio.duration.formattedClock, trimNote: audio.trimNote),
                conversationID: nil
            )
            state = .idle
        }
    }

    /// Never throws: a file that couldn't be transcribed is still filed, with
    /// the reason, and can be transcribed again from History.
    private func transcribeImport(
        at url: URL,
        model: ModelDescriptor?
    ) async -> (transcript: String, issue: MeetingTranscriptionIssue?) {
        guard let model, let engine = await ModelRegistry.shared.prepareBackgroundEngine(id: model.id) else {
            return (RecordingHistoryEntry.placeholderTranscript, Self.unavailableModelIssue(model))
        }
        let keySuffix = model.backend.cloudProvider?.apiKeySuffix
        do {
            let text = try await MeetingTranscriber.transcribe(
                url: url,
                engine: engine,
                corrections: TermCorrectionStore.shared.corrections,
                inParagraphs: true,
                onProgress: { [progress] done, total in progress.note(completed: done, total: total) },
                onFixes: { TermCorrectionStore.shared.noteFixes($0) }
            )
            CloudKeyChecks.shared.noteSuccess(provider: model.backend.cloudProvider, keySuffix: keySuffix)
            let stored = RecordingHistoryEntry.storedTranscript(text)
            return (stored.text, stored.isSilent ? .noSpeech : nil)
        } catch {
            if !Task.isCancelled {
                AppLog.audio.error("Import transcription failed: \(error.localizedDescription, privacy: .public)")
            }
            return (
                RecordingHistoryEntry.placeholderTranscript,
                .failed(error, provider: model.backend.cloudProvider?.displayName)
            )
        }
    }

    /// Surfaces a pre-flight import failure — a drop we can't accept at all — in
    /// the pane's usual error slot, so a rejected file says why instead of
    /// vanishing. Ignored while busy: a drag that lands mid-recording must not
    /// disturb the state machine, and the drop already bounces back visibly.
    func rejectImport(_ message: String) {
        guard !isRecorderBusy else { return }
        lastSaved = nil
        state = .error(message)
    }

    // MARK: - Filing (shared by stop, Stop & Save, Undo and import)

    /// A finished recording's audio, as "Remove silence" left it.
    private struct FinishedAudio {
        var url: URL
        var duration: Double
        /// How long it ran before, when silence was removed.
        var untrimmedDuration: Double?
        /// The untouched recording, when "Keep original" kept it.
        var original: (fileURL: URL, durationSeconds: Double)?

        /// "silence removed from 1:02:00, original kept"
        var trimNote: String? {
            untrimmedDuration.map {
                "silence removed from \($0.formattedClock)\(original == nil ? "" : ", original kept")"
            }
        }
    }

    /// With "Remove silence" on, cuts the file first, so both the transcript
    /// and the History row get the cut audio; with "Keep original" too, the
    /// untouched file is filed with the row.
    private func removingSilence(from url: URL, duration: Double) async -> FinishedAudio {
        var audio = FinishedAudio(url: url, duration: duration)
        guard ConversationSilenceTrimmer.isEnabled else { return audio }
        isRemovingSilence = true
        defer { isRemovingSilence = false }
        guard let trim = await ConversationSilenceTrimmer.trim(
            url: url,
            keepingOriginal: ConversationSilenceTrimmer.keepsOriginal
        ) else { return audio }
        if trim.keptOriginal { audio.original = (url, trim.originalSeconds) }
        audio.url = trim.trimmedURL
        audio.duration = trim.keptSeconds
        audio.untrimmedDuration = trim.originalSeconds
        return audio
    }

    /// Files `audio` in History as a conversation. Nil when the store wouldn't
    /// take it: the original then stays in MeetingsTemp for launch recovery,
    /// as an unfiled recording always has, and the trimmed copy goes.
    private func file(
        _ audio: FinishedAudio,
        transcript: String,
        model: ModelDescriptor?,
        status: RecordingHistoryEntry.Status?,
        video: URL? = nil,
        sourceFileName: String? = nil
    ) -> UUID? {
        let id = RecordingHistoryStore.shared.ingest(
            fileURL: audio.url,
            transcript: transcript,
            durationSeconds: audio.duration,
            model: model,
            source: .meeting,
            status: status,
            original: audio.original,
            video: video,
            sourceFileName: sourceFileName
        )
        if id == nil, audio.original != nil {
            try? FileManager.default.removeItem(at: audio.url)
        }
        return id
    }

    /// Files a recorded conversation without a transcript, settles the state,
    /// and with `transcribe` hands the row to the transcription queue. Without
    /// it (Stop & Save, Undo) nothing is loaded or uploaded, and the row waits
    /// marked saved for later. A long recording is never lost over a
    /// transcription hiccup, a crash or a quit: it is in History by then.
    /// Returns the row, or nil with the state saying it couldn't be filed.
    ///
    /// `video` is the conversation's screen video, filed with the row as it
    /// was recorded: "Remove silence" cuts only the audio. `model` is recorded
    /// on the row whether or not it can be used, so the row names the model
    /// the conversation was meant for.
    private func fileConversation(
        url: URL,
        duration: Double,
        video: URL?,
        videoOutcome: ScreenVideoOutcome,
        model: ModelDescriptor?,
        transcribe: Bool
    ) async -> UUID? {
        let audio = await removingSilence(from: url, duration: duration)
        let id = file(
            audio,
            transcript: RecordingHistoryEntry.placeholderTranscript,
            model: model,
            status: transcribe ? TranscriptRegenerator.writeAheadStatus : .savedForLater,
            video: video
        )
        workingURL = nil
        guard let id else {
            state = .error("The recording couldn't be saved to History.")
            return nil
        }
        if transcribe { TranscriptRegenerator.shared.transcribeConversation(id: id, modelID: model?.id) }
        lastSaved = SavedNotice(
            notice: .recording(
                length: audio.duration.formattedClock,
                trimNote: audio.trimNote,
                videoNote: videoOutcome.note
            ),
            conversationID: id
        )
        state = .idle
        return id
    }

    /// Why no engine came back for `model`, as specifically as the registry
    /// can tell: no model, a cloud model without its key, or the error its
    /// last load attempt left in `readiness`.
    static func unavailableModelIssue(_ model: ModelDescriptor?) -> MeetingTranscriptionIssue {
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
        case .recording, .saving, .importing: return
        }
        clearDiscard()
        lastSaved = nil
        AppLog.audio.info("Discarded meeting recording restored")

        // The Saving card a stop shows, holding the recording's length. Before
        // the await, so nothing can start meanwhile.
        elapsed = notice.duration
        state = .saving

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
        ModelRegistry.shared.moveOffClosedModels()
        _ = await fileConversation(
            url: audio,
            duration: held.duration,
            video: video,
            videoOutcome: held.videoOutcome,
            model: ModelRegistry.shared.conversationModel,
            transcribe: false
        )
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
    /// quit: a recording goes through the normal stop, and an import and every
    /// queued transcript, the recording's own included, are waited out.
    /// `transcribe` false (Stop & Save) files the recording without one.
    func finishForQuit(transcribe: Bool = true) async {
        while hasPendingWork, !Task.isCancelled {
            if case .recording = state, !transitioning {
                if transcribe { await stop() } else { await stopAndSave() }
            } else {
                // A start, stop, discard, import or transcript is mid-flight and
                // settles itself; wait for it rather than race it.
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

    /// Follows `state` and the transcription queue rather than each path in
    /// and out of them, so every exit (Stop, Discard, an interruption, an
    /// import finishing or failing) lets the Mac sleep again, and no future
    /// exit can forget to.
    func updateSleepActivity() {
        var work = work
        // Moments long, and nothing would run this again when it ends.
        work.isTransitioning = false
        let working = work.isPending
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
        // Only copies: the recordings they were made of are elsewhere.
        ElevenLabsTranscriptionEngine.removeUploads()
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
                guard !RecordingHistoryStore.shared.reclaimStrandedFiles(audio: url, video: video) else { return }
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
