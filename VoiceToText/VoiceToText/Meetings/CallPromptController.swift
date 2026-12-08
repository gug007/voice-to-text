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

// MARK: - Prompt

/// The offer on the conversation card: which app took the microphone, and
/// whether Record has been pressed and the conversation is on its way.
struct CallPrompt: Equatable, Identifiable {
    let id: UInt64
    let app: CallApp
    /// The app's icon, or nil when LaunchServices can't find the app.
    let icon: NSImage?
    /// Record was pressed. The card holds, Record's slot spinning, until the
    /// conversation is recording — then it becomes the recording card — or
    /// the start fails.
    var isStarting = false

    var title: String { "\(app.promptLabel) is using the microphone" }
    /// What Record would capture, the screen included when that is on.
    static var caption: String {
        ConversationVideoSetting.isOn
            ? "Record this call? Your screen, mic and the call's audio. No bot joins."
            : "Record this call? Your mic and the call's audio. No bot joins."
    }
}

// MARK: - Controller

/// Offers to record a call as it starts: when a known call app starts
/// capturing from the microphone, the conversation card shows "<App> is
/// using the microphone" with Not now and Record. Nothing records without
/// the click, and the card leaves on its own after `lifetime`.
///
/// The watcher says who is on the microphone, `CallPromptPolicy` decides
/// whether to ask, and `ConversationHUDPanel` draws `prompt` where the
/// conversation card lives — the card Record turns into.
@Observable
@MainActor
final class CallPromptController {
    static let shared = CallPromptController()

    /// What the conversation card offers while no conversation records.
    private(set) var prompt: CallPrompt?

    /// How long an unanswered prompt stays. The pointer resting on the card
    /// holds it (`setHovering`), as it holds the dictation card's Undo.
    static let lifetime: TimeInterval = 15
    /// How soon the policy is asked again while a prompt is up or waits —
    /// the watcher only speaks when the microphone changes. A clock rather
    /// than observation because one of the things a prompt waits for, a
    /// dictation over the local API, has nothing to observe, and one clock
    /// covers every reason alike. It reads no HAL state: only the app's own.
    private static let recheckInterval: Duration = .seconds(1)

    @ObservationIgnored private var policy = CallPromptPolicy()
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
    /// and by the Conversations pane, the setting's only writer, on each
    /// switch. Watches nothing while it is off.
    func applySetting() {
        let isOn = CallPromptSetting.isOn
        guard isOn != isWatching else { return }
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
            onMic = []
            recheck?.cancel()
            recheck = nil
            // A Record already pressed finishes what it started.
            if prompt?.isStarting != true { closePrompt() }
            AppLog.audio.info("Call prompt: stopped watching the microphone")
        }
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
            return
        }
        reevaluate()
    }

    private func reevaluate() {
        guard isWatching else { return }
        switch policy.update(onMic: onMic, activity: activity, now: Self.now) {
        case .show(let app): show(app)
        case .withdraw: closePrompt()
        case .none: break
        }
        scheduleRecheck()
    }

    /// While a prompt is up — a conversation started from the pane takes it
    /// down — or one waits for a dictation or a transcription to finish.
    private func scheduleRecheck() {
        guard policy.shown != nil || policy.hasWaiting else {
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
        if meeting.isBusy { return .conversationBusy }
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
        let prompt = CallPrompt(id: promptCount, app: app, icon: Self.icon(for: app))
        self.prompt = prompt
        AppLog.audio.info("Call prompt: offering to record \(app.name, privacy: .public)")
        // The card never takes focus, so VoiceOver would not hear it arrive.
        AccessibilityNotification.Announcement("\(prompt.title). \(CallPrompt.caption)").post()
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
            await MeetingController.shared.startFromAnotherApp()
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

    /// The pointer on the card holds its countdown; leaving resumes it.
    func setHovering(_ hovering: Bool) {
        countdown?.setPaused(hovering)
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

    /// The app's own icon, from the first of its bundle IDs installed here —
    /// FaceTime's, not its daemon's.
    private static func icon(for app: CallApp) -> NSImage? {
        for bundleID in app.bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        return nil
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}
