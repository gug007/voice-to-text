import AppKit
import Observation
import OSLog
import SwiftUI

// MARK: - Setting

/// Settings → Conversations → Recording Options → "Suggest recording when a
/// call starts". Off by default: watching which apps use the microphone is
/// something to switch on, not to find switched on.
nonisolated enum CallPromptSetting {
    static let defaultsKey = "conversation.suggestOnCalls"
    static let defaultValue = false

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? defaultValue
    }
}

/// Settings → Conversations → Recording Options → "Offer to stop when the
/// call ends", under the call prompt's switch and shown only while that is
/// on: it rides on the same watching, so it never watches anything itself.
/// On by default — whoever switched the call prompt on asked to hear about
/// calls.
nonisolated enum CallEndPromptSetting {
    static let defaultsKey = "conversation.offerStopWhenCallEnds"
    static let defaultValue = true

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? defaultValue
    }
}

// MARK: - Prompt

/// The question on the conversation card: which app took the microphone, or
/// let go of it, and whether its answer is already under way.
struct CallPrompt: Equatable, Identifiable {
    enum Kind: Equatable {
        /// A call started while nothing records: Not now or Record.
        case callStarted
        /// The call in the recording seems to have ended: Keep Recording or
        /// Stop & Transcribe.
        case callEnded
    }

    let id: UInt64
    var kind: Kind = .callStarted
    let app: CallApp
    /// The app's icon, or nil when LaunchServices can't find the app.
    let icon: NSImage?
    /// Record was pressed. The card holds, Record's slot spinning, until the
    /// conversation is recording — then it becomes the recording card — or
    /// the start fails.
    var isStarting = false

    var title: String {
        switch kind {
        case .callStarted:
            return "\(app.promptLabel) is using the microphone"
        case .callEnded:
            // "The" for a browser: the card that started this asked about
            // "a browser call", and this is that one.
            return app.kind == .browser
                ? "The browser call stopped using the microphone"
                : "\(app.name) stopped using the microphone"
        }
    }

    var caption: String {
        switch kind {
        case .callStarted:
            // What Record would capture, the screen included when that is on.
            return ScreenVideoSources.shared.upcomingPhrase.map {
                "Record this call? \($0.prefix(1).uppercased() + $0.dropFirst()), your mic and the call's audio. No bot joins."
            } ?? "Record this call? Your mic and the call's audio. No bot joins."
        case .callEnded:
            // As the card comes up; from then on it counts down.
            return CallEndCaption(secondsLeft: CallPromptController.endLifetime).text
        }
    }
}

// MARK: - Controller

/// Offers to record a call as it starts: when a known call app starts
/// capturing from the microphone, the conversation card shows "<App> is
/// using the microphone" with Not now and Record. Nothing records without
/// the click, and the card leaves on its own after `lifetime`.
///
/// And offers to stop as it ends: while a conversation records, once the
/// call in it has let go of the microphone and the recording has gone quiet,
/// the recording card becomes "<App> stopped using the microphone" with Keep
/// Recording and Stop & Transcribe — which happens by itself after
/// `endLifetime`, so a recording nobody remembered doesn't run all night,
/// unless someone spoke while the card was up (`CallEndPolicy.timeOut`).
///
/// The watcher says who is on the microphone, `CallPromptPolicy` and
/// `CallEndPolicy` decide whether to ask, and `ConversationHUDPanel` draws
/// `prompt` or `endPrompt` where the conversation card lives.
@Observable
@MainActor
final class CallPromptController {
    static let shared = CallPromptController()

    /// What the conversation card offers while no conversation records.
    private(set) var prompt: CallPrompt?
    /// What the conversation card asks while one records, once its call
    /// seems to have ended.
    private(set) var endPrompt: CallPrompt?
    /// `endPrompt`'s minute, counted in its sentence and drawn in its Stop &
    /// Transcribe. Set with it.
    @ObservationIgnored private(set) var endCountdown: UndoCountdown?

    /// The apps never to offer a recording for, by `CallApp.id`. Changed only
    /// through `setSilenced`.
    private(set) var silencedAppIDs = CallPromptSilence.read(in: .standard)

    /// How long an unanswered prompt stays. The pointer resting on the card
    /// holds it (`setHovering`), as it holds the dictation card's Undo.
    static let lifetime: TimeInterval = 15
    /// How long an unanswered end prompt waits before it stops the
    /// recording and transcribes it. Held the same way.
    static let endLifetime: TimeInterval = 60
    /// How soon the policy is asked again while a prompt is up or waits —
    /// the watcher only speaks when the microphone changes. A clock rather
    /// than observation because one of the things a prompt waits for, a
    /// dictation over the local API, has nothing to observe, and one clock
    /// covers every reason alike. It reads no HAL state: only the app's own.
    private static let recheckInterval: Duration = .seconds(1)

    @ObservationIgnored private var policy = CallPromptPolicy()
    @ObservationIgnored private var endPolicy = CallEndPolicy()
    /// The recording Record started, by its start, and the app it was for:
    /// the one call the end prompt follows in that recording.
    @ObservationIgnored private var recordedCall: (startedAt: TimeInterval, app: CallApp)?
    @ObservationIgnored private let watcher = MicrophoneClientWatcher()
    @ObservationIgnored private var isWatching = false
    /// The watcher's first snapshot after starting is the baseline: calls
    /// already going then are not asked about.
    @ObservationIgnored private var awaitsBaseline = false
    @ObservationIgnored private var onMic: [CallApp] = []
    @ObservationIgnored private var countdown: UndoCountdown?
    @ObservationIgnored private var recheck: Task<Void, Never>?
    @ObservationIgnored private var promptCount: UInt64 = 0

    private init() {}

    // MARK: Setting

    /// Starts or stops the watching to match the setting. Called at launch
    /// and by the Conversations pane, the settings' only writer, on each
    /// switch — the end prompt's included, which takes effect at once.
    /// Watches nothing while the call prompt is off.
    func applySetting() {
        let isOn = CallPromptSetting.isOn
        guard isOn != isWatching else {
            // Only the end prompt's switch, if anything, changed.
            if isWatching, !awaitsBaseline {
                reevaluateEnd()
                scheduleRecheck()
            }
            return
        }
        isWatching = isOn
        if isOn {
            awaitsBaseline = true
            watcher.start { client in
                CallApp.identify(bundleID: client.bundleID, hostBundleID: client.hostBundleID) != nil
            } onChange: { clients in
                Task { @MainActor in CallPromptController.shared.microphoneClientsChanged(clients) }
            }
            AppLog.audio.info("Call prompt: watching the microphone for calls")
        } else {
            watcher.stop()
            policy = CallPromptPolicy()
            endPolicy = CallEndPolicy()
            onMic = []
            recheck?.cancel()
            recheck = nil
            // A Record already pressed finishes what it started.
            if prompt?.isStarting != true { closePrompt() }
            closeEndPrompt()
            AppLog.audio.info("Call prompt: stopped watching the microphone")
        }
    }

    /// Never for <app> on the card, and the app's switch in Recording
    /// Options. Takes effect at once: silencing an app closes its prompt;
    /// switching one back on starts with its next call.
    func setSilenced(_ silenced: Bool, for app: CallApp) {
        if silenced {
            silencedAppIDs.insert(app.id)
        } else {
            silencedAppIDs.remove(app.id)
        }
        CallPromptSilence.write(silencedAppIDs, in: .standard)
        AppLog.audio.info("Call prompt: \(silenced ? "silenced" : "back on", privacy: .public) for \(app.name, privacy: .public)")
        reevaluate()
    }

    // MARK: Deciding

    /// The call apps' processes on the microphone — the watcher only reports
    /// those, and only when the set changes.
    private func microphoneClientsChanged(_ clients: [MicrophoneClientWatcher.Client]) {
        // A snapshot from before the setting went off.
        guard isWatching else { return }
        var apps: [CallApp] = []
        for client in clients {
            guard let app = CallApp.identify(bundleID: client.bundleID, hostBundleID: client.hostBundleID),
                  !apps.contains(app) else { continue }
            apps.append(app)
        }
        // The processes too: which helper captures is what tells a catalog
        // entry that has gone stale from one that works.
        let described = clients.map { "\($0.bundleID ?? "pid \($0.pid)") in \($0.hostBundleID ?? "no app")" }
        AppLog.audio.info("Call apps on the microphone: \(described.isEmpty ? "none" : described.joined(separator: "; "), privacy: .public)")
        onMic = apps

        if awaitsBaseline {
            awaitsBaseline = false
            policy.adoptBaseline(onMic: apps, now: Self.now)
            // A recording already going still wants to know who is in it.
            reevaluateEnd()
            scheduleRecheck()
            return
        }
        reevaluate()
    }

    private func reevaluate() {
        guard isWatching else { return }
        switch policy.update(onMic: onMic, silenced: silencedAppIDs, activity: activity, now: Self.now) {
        case .show(let app): show(app)
        case .withdraw: closePrompt()
        case .none: break
        }
        reevaluateEnd()
        scheduleRecheck()
    }

    private func reevaluateEnd() {
        guard isWatching else { return }
        switch endPolicy.update(onMic: onMic, recording: recordingForEndPrompt, now: Self.now) {
        case .show(let app): showEnd(app)
        case .withdraw: closeEndPrompt()
        case .none: break
        }
    }

    /// The recording in progress as `CallEndPolicy` sees it, or nil while
    /// none records — or while the end prompt is switched off.
    private var recordingForEndPrompt: CallEndPolicy.Recording? {
        let meeting = MeetingController.shared
        guard CallEndPromptSetting.isOn,
              meeting.state == .recording,
              let startedAt = meeting.recordingStartedAt else { return nil }
        let trigger = recordedCall.flatMap { $0.startedAt == startedAt ? $0.app : nil }
        return CallEndPolicy.Recording(
            startedAt: startedAt,
            trigger: trigger,
            quietFor: Self.now - meeting.lastAudibleAt
        )
    }

    /// While a prompt is up — a conversation started from the pane takes it
    /// down — or one waits for a dictation or a transcription to finish; and
    /// while the end prompt is up or only waits on its grace and the quiet.
    private func scheduleRecheck() {
        guard policy.shown != nil || policy.hasWaiting || endPolicy.needsRecheck else {
            recheck?.cancel()
            recheck = nil
            return
        }
        guard recheck == nil else { return }
        recheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.recheckInterval)
            guard let self, !Task.isCancelled else { return }
            self.recheck = nil
            self.reevaluate()
        }
    }

    private var activity: CallPromptPolicy.Activity {
        let meeting = MeetingController.shared
        if meeting.state == .recording { return .recordingConversation }
        if meeting.isRecorderBusy { return .conversationBusy }
        if isDictating { return .dictating }
        return .free
    }

    /// The hotkey's dictation from preparing until it is delivered, or one
    /// another app runs over the local API.
    private var isDictating: Bool {
        if ExternalDictationSession.shared.isActive { return true }
        switch DictationController.shared.state {
        case .idle, .error: return false
        case .preparing, .recording, .transcribing, .reviewing, .delivering: return true
        }
    }

    // MARK: Prompt

    private func show(_ app: CallApp) {
        promptCount &+= 1
        countdown?.cancel()
        countdown = UndoCountdown(duration: Self.lifetime) {
            CallPromptController.shared.answer(.timedOut)
        }
        // The card says what Record would film.
        ScreenVideoSources.shared.refresh()
        let prompt = CallPrompt(id: promptCount, app: app, icon: Self.icon(for: app))
        self.prompt = prompt
        AppLog.audio.info("Call prompt: offering to record \(app.name, privacy: .public)")
        // The card never takes focus, so VoiceOver would not hear it arrive.
        AccessibilityNotification.Announcement("\(prompt.title). \(prompt.caption)").post()
    }

    /// Record: starts a conversation the way the conversation shortcut does,
    /// permission prompts and all, and on a failure brings up the pane whose
    /// error card explains it.
    func record() {
        guard var current = prompt, !current.isStarting else { return }
        policy.answer(.record)
        countdown?.cancel()
        countdown = nil
        current.isStarting = true
        prompt = current
        AppLog.audio.info("Call prompt: recording \(current.app.name, privacy: .public)")
        Task { @MainActor in
            let meeting = MeetingController.shared
            await meeting.startFromAnotherApp()
            // This recording is this app's call: the end prompt follows it
            // alone.
            if meeting.state == .recording, let startedAt = meeting.recordingStartedAt {
                self.recordedCall = (startedAt, current.app)
            }
            // Recording by now, and the card already the recording card — or
            // the start failed. A prompt for a different call may have taken
            // the card in the meantime; that one stays.
            if self.prompt?.id == current.id { self.prompt = nil }
            self.reevaluate()
        }
    }

    func notNow() {
        answer(.notNow)
    }

    /// Never for <app>: closes the card and silences the app for good, or
    /// until its switch in Recording Options is turned back on.
    func never() {
        guard let app = prompt?.app, prompt?.isStarting == false else { return }
        answer(.never)
        setSilenced(true, for: app)
    }

    /// The pointer on the card holds its countdown; leaving resumes it.
    func setHovering(_ hovering: Bool) {
        countdown?.setPaused(hovering)
        endCountdown?.setPaused(hovering)
    }

    private func answer(_ answer: CallPromptPolicy.Answer) {
        guard let current = prompt, !current.isStarting else { return }
        policy.answer(answer)
        closePrompt()
        AppLog.audio.info("Call prompt: \(String(describing: answer), privacy: .public) for \(current.app.name, privacy: .public)")
        // Another call may be waiting its turn.
        reevaluate()
    }

    private func closePrompt() {
        countdown?.cancel()
        countdown = nil
        prompt = nil
    }

    // MARK: End prompt

    private func showEnd(_ app: CallApp) {
        promptCount &+= 1
        endCountdown?.cancel()
        endCountdown = UndoCountdown(duration: Self.endLifetime) {
            CallPromptController.shared.answerEnd(.timedOut)
        }
        let prompt = CallPrompt(id: promptCount, kind: .callEnded, app: app, icon: Self.icon(for: app))
        endPrompt = prompt
        AppLog.audio.info("Call prompt: \(app.name, privacy: .public) left the microphone; offering to stop the recording")
        AccessibilityNotification.Announcement("\(prompt.title). \(prompt.caption)").post()
    }

    /// Keep Recording: the question goes for the rest of this recording.
    func keepRecording() {
        answerEnd(.keepRecording)
    }

    /// Stop & Transcribe, as the card's own Stop does elsewhere.
    func stopRecording() {
        answerEnd(.stop)
    }

    private enum EndAnswer {
        case keepRecording
        case stop
        case timedOut
    }

    private func answerEnd(_ answer: EndAnswer) {
        guard let current = endPrompt else { return }
        if answer == .timedOut,
           endPolicy.timeOut(recording: recordingForEndPrompt, now: Self.now) == .withdraw {
            AppLog.audio.info("Call prompt: timed out after \(current.app.name, privacy: .public) left the microphone, but the room is talking again; recording goes on")
            closeEndPrompt()
            scheduleRecheck()
            return
        }
        // A no-op after a timeout, which `timeOut` has settled already.
        endPolicy.settle()
        AppLog.audio.info("Call prompt: \(String(describing: answer), privacy: .public) after \(current.app.name, privacy: .public) left the microphone")
        switch answer {
        case .keepRecording:
            closeEndPrompt()
        case .stop, .timedOut:
            endCountdown?.cancel()
            endCountdown = nil
            Task { @MainActor in
                // Let go in the same turn as the stop leaves `.recording`, so
                // the card goes straight from the question to Transcribing.
                if self.endPrompt?.id == current.id { self.endPrompt = nil }
                let meeting = MeetingController.shared
                guard meeting.state == .recording else { return }
                await meeting.stopFromAnotherApp()
            }
        }
        scheduleRecheck()
    }

    private func closeEndPrompt() {
        endCountdown?.cancel()
        endCountdown = nil
        endPrompt = nil
    }

    /// The app's own icon, from the first of its bundle IDs installed here —
    /// FaceTime's, not its daemon's.
    static func icon(for app: CallApp) -> NSImage? {
        for bundleID in app.bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        return nil
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}
