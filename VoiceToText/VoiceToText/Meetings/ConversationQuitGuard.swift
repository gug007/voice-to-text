import AppKit
import OSLog

/// Stands between a quit (⌘Q, the menu bar's Quit, logout or restart, an
/// update's relaunch) and a conversation that is still recording, or a
/// transcript still to finish. Quitting a recording used to cut the capture off and bring the audio
/// back on the next launch as an untranscribed placeholder. Now the user
/// chooses: Stop & Transcribe runs the normal stop, waits for the transcript
/// and then quits, Stop & Save files the audio in History without one and then
/// quits, Keep Recording cancels the quit. Once the recording is over, or for
/// an import, Quit Anyway quits at once and leaves the audio for launch-time
/// recovery, or, once it is filed, in History without a transcript. A save
/// that ends without the transcript or the History row it was to make says so
/// before the app quits, and offers to stay.
@MainActor
final class ConversationQuitGuard {
    static let shared = ConversationQuitGuard()
    private init() {}

    /// Set while a deferred quit waits for its answer, so a second quit request
    /// meanwhile can't stack a second set of alerts.
    private var isDeciding = false
    /// Whether the main queue has drained since the pending quit was deferred.
    /// See `reply(to:)`.
    private var mainQueueIsLive = false
    /// A quit withdrawn only until a save finishes. Choosing to keep going in a
    /// later quit prompt clears it, so the app doesn't quit after all.
    private var quitAfterSave = false

    /// `applicationShouldTerminate`'s answer. With no work pending it is
    /// `.terminateNow`, so every other quit (the permission gate's relaunch, an
    /// update's) goes straight through.
    ///
    /// Otherwise the quit is deferred. While it waits, AppKit turns the main run
    /// loop in modal-panel mode, which runs run-loop callouts but drains the
    /// main queue (where all main-actor work runs, the conversation's included)
    /// only if `terminate` wasn't itself called from a main-queue block, such as
    /// an async hop or a main-actor task: a nested run loop never re-enters the
    /// queue it's running on. So the prompt runs as a run-loop callout, and a
    /// probe block on the main queue reports whether the save can progress while
    /// the quit waits. Nothing ever blocks the main thread on the save, and the
    /// reply comes only after it, so `applicationWillTerminate`'s History flush
    /// has nothing to wait for but the IO queue.
    func reply(to sender: NSApplication) -> NSApplication.TerminateReply {
        guard MeetingController.shared.hasPendingWork else { return .terminateNow }
        guard !isDeciding else { return .terminateCancel }
        isDeciding = true
        mainQueueIsLive = false
        DispatchQueue.main.async {
            self.mainQueueIsLive = true
        }
        RunLoop.main.perform(inModes: [.default, .modalPanel]) {
            MainActor.assumeIsolated { self.decide() }
        }
        return .terminateLater
    }

    private enum Choice {
        /// Finish what is in flight, then quit. A recording is stopped first,
        /// and with `transcribe` false filed without a transcript.
        case finish(transcribe: Bool)
        case keepGoing, quitAnyway
    }

    private func decide() {
        let meetings = MeetingController.shared
        // The work may have finished on its own before the prompt could show.
        guard meetings.hasPendingWork else { return answer(true) }
        switch askHowToQuit(Self.moment(meetings)) {
        case .keepGoing:
            quitAfterSave = false
            answer(false)
        case .quitAnyway:
            AppLog.audio.notice("Quitting with a conversation or transcript unfinished")
            answer(true)
        case .finish(let transcribe) where mainQueueIsLive:
            // Only what fails from here on is news to a user who chose this.
            TranscriptRegenerator.shared.dismissFailedConversation()
            saveWithProgress(transcribe: transcribe)
            // Still pending means Quit Now, whose alert already said what
            // becomes of the audio.
            if !meetings.hasPendingWork, let section = sectionToStayIn(transcribed: transcribe) {
                answer(false)
                WindowOpener.shared.showMain(section: section)
                return
            }
            answer(true)
        case .finish(let transcribe):
            // The save can't progress while this quit waits (see `reply(to:)`).
            // Withdraw it, save with the app running, then quit again, which
            // goes straight through once nothing is pending.
            answer(false)
            TranscriptRegenerator.shared.dismissFailedConversation()
            quitAfterSave = true
            Task {
                WindowOpener.shared.showMain(section: .meetings)
                await meetings.finishForQuit(transcribe: transcribe)
                guard quitAfterSave else { return }
                quitAfterSave = false
                if let section = sectionToStayIn(transcribed: transcribe) {
                    WindowOpener.shared.showMain(section: section)
                    return
                }
                NSApp.terminate(nil)
            }
        }
    }

    /// Whether the save kept its promise, and where to stay when it didn't and
    /// the user would rather look at it than quit; nil to go on quitting.
    private func sectionToStayIn(transcribed: Bool) -> SettingsView.Section? {
        // Not in History after all: a disk that failed as the file closed, or
        // a recording too short to keep. The pane has the message.
        if !transcribed, case .error(let message) = MeetingController.shared.state,
           MeetingController.shared.erroredRecording == nil {
            return confirmQuit(
                title: "The conversation wasn't saved to History",
                explanation: message,
                stayTitle: "Don't Quit"
            ) ? nil : .meetings
        }
        return confirmQuitAfterFailedSave() ? nil : .history
    }

    /// The user chose to save and quit, and the save ended without a
    /// transcript — an out-of-credit key, a model that wouldn't load. Quitting
    /// straight through would leave them believing it was transcribed, so say
    /// so first. True to go on quitting, false to stay and look at it.
    private func confirmQuitAfterFailedSave() -> Bool {
        let explanation: String
        if let failed = TranscriptRegenerator.shared.failedConversation {
            explanation = failed.message
        } else if case .error = MeetingController.shared.state,
                  let reason = MeetingController.shared.erroredRecording?.untranscribedReason {
            explanation = "\(reason) Its audio is saved in History, so you can transcribe it later."
        } else {
            return true
        }
        return confirmQuit(
            title: "The conversation couldn't be transcribed",
            explanation: explanation,
            stayTitle: "Show in History"
        )
    }

    private func confirmQuit(title: String, explanation: String, stayTitle: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = explanation
        alert.addButton(withTitle: "Quit")
        // Escape stays in the app, like the other prompts' second button.
        alert.addButton(withTitle: stayTitle).keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func answer(_ terminate: Bool) {
        isDeciding = false
        NSApp.reply(toApplicationShouldTerminate: terminate)
    }

    /// What the prompt can truthfully say is happening.
    private enum Moment { case recording, saving, importing, transcribing, settling }

    private static func moment(_ meetings: MeetingController) -> Moment {
        switch meetings.state {
        case .recording: return .recording
        case .saving: return .saving
        case .importing: return .importing
        // Busy while idle or failed only because a start, stop or cancel is
        // mid-flight; which one isn't visible from here.
        case .idle, .error: return meetings.isRecorderBusy ? .settling : .transcribing
        }
    }

    private func askHowToQuit(_ moment: Moment) -> Choice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        let aftermath = "If you quit anyway, the recording is kept and appears in History without a transcript the next time VoiceToText opens."
        switch moment {
        case .recording:
            return askHowToStop()
        case .saving:
            alert.messageText = "A conversation is still being saved"
            alert.informativeText = "VoiceToText can finish saving it to History, then quit. \(aftermath)"
            alert.addButton(withTitle: "Finish & Quit")
            alert.addButton(withTitle: "Don't Quit")
        case .importing:
            alert.messageText = "A file is still being transcribed"
            alert.informativeText = "VoiceToText can finish the transcript and save it to History, then quit. If you quit anyway, you'll need to import the file again."
            alert.addButton(withTitle: "Finish & Quit")
            alert.addButton(withTitle: "Don't Quit")
        case .transcribing:
            alert.messageText = "A recording is still being transcribed"
            alert.informativeText = "VoiceToText can finish the transcript, then quit. If you quit anyway, the recording stays in History and you can transcribe it later."
            alert.addButton(withTitle: "Finish & Quit")
            alert.addButton(withTitle: "Don't Quit")
        case .settling:
            alert.messageText = "A conversation is starting or stopping"
            alert.informativeText = "VoiceToText can let it finish, save anything recorded to History, then quit. \(aftermath)"
            alert.addButton(withTitle: "Finish & Quit")
            alert.addButton(withTitle: "Don't Quit")
        }
        // Escape backs out of the quit, whatever the button is called.
        alert.buttons[1].keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .finish(transcribe: true)
        case .alertThirdButtonReturn: return .quitAnyway
        default: return .keepGoing
        }
    }

    /// Over a recording there is no Quit Anyway: Stop & Save quits nearly as
    /// fast, and leaves the audio in History rather than to the next launch.
    private func askHowToStop() -> Choice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = ConversationQuitCopy.recordingTitle(recordedSeconds: MeetingController.shared.elapsed)
        alert.informativeText = ConversationQuitCopy.recordingMessage
        alert.addButton(withTitle: "Stop & Transcribe")
        alert.addButton(withTitle: "Stop & Save")
        alert.addButton(withTitle: "Keep Recording").keyEquivalent = "\u{1b}"

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .finish(transcribe: true)
        case .alertSecondButtonReturn: return .finish(transcribe: false)
        default: return .keepGoing
        }
    }

    /// Runs the save behind a "Saving…" alert and returns when it's done. While
    /// a quit is pending only modal panels take clicks, so this alert is both
    /// the progress and the way out of a long transcription: Quit Now is exactly
    /// Quit Anyway.
    private func saveWithProgress(transcribe: Bool) {
        let meetings = MeetingController.shared
        guard meetings.hasPendingWork else { return }
        // Starts running inside the alert's modal loop, which drains the main
        // queue (the caller checked it can).
        let saving = Task { await meetings.finishForQuit(transcribe: transcribe) }

        // Filing alone takes a moment, unless silence is removed first or
        // another transcript is waited for: an alert would only flash by.
        if !transcribe {
            let deadline = Date(timeIntervalSinceNow: 1)
            while meetings.hasPendingWork, Date() < deadline {
                RunLoop.main.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.05))
            }
            guard meetings.hasPendingWork else { return }
        }

        let alert = NSAlert()
        alert.messageText = "Finishing up…"
        alert.informativeText = ConversationQuitCopy.finishingMessage(transcribing: transcribe)
        // No key equivalent: as the only button it would take Return, and a
        // second Return meant for the first alert would abandon the transcript.
        alert.addButton(withTitle: "Quit Now").keyEquivalent = ""

        let closer = Task {
            await saving.value
            guard !Task.isCancelled else { return }
            // stopModal ends a modal loop only from inside its own event
            // handling; from here it takes effect on the next event, so post one.
            NSApp.stopModal()
            if let wake = NSEvent.otherEvent(
                with: .applicationDefined,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 0,
                data1: 0,
                data2: 0
            ) {
                NSApp.postEvent(wake, atStart: true)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        _ = alert.runModal()
        closer.cancel()
        if meetings.hasPendingWork {
            AppLog.audio.notice("Quit Now with a conversation or transcript unfinished")
        }
    }
}
