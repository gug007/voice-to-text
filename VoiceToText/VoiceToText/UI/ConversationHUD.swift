import AppKit
import Observation
import OSLog
import SwiftUI

// MARK: - Setting

/// Settings → Conversations → Recording HUD. A floating card for a conversation
/// that is recording or transcribing, at one of the dictation card's three
/// sizes, or none at all. Unlike dictation's size it applies at once, mid-
/// recording included — conversations run for an hour, and nobody should have
/// to stop one to get a smaller card.
nonisolated enum ConversationHUDSetting: String, CaseIterable, Identifiable, Sendable {
    case off, small, medium, large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    /// The card's size, or nil for no card.
    var size: HUDSize? {
        switch self {
        case .off: return nil
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        }
    }

    static let defaultsKey = "conversation.hud"
    /// What `current` and the Settings picker fall back to when nothing is
    /// stored. One value, so the two cannot disagree about a fresh install.
    static let defaultValue: ConversationHUDSetting = .small

    static var current: ConversationHUDSetting {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? defaultValue
    }
}

// MARK: - State

/// What the conversation card draws, mirrored from `MeetingController` by the
/// panel rather than read off it directly. The mirror is what lets the card
/// hold its last frame while it fades out — the controller is already idle by
/// then, and has zeroed its clock and meter.
@Observable
@MainActor
final class ConversationHUDState {
    var size: HUDSize = .small
    var isTranscribing = false
    /// The busy phase is a Stop & Save filing its audio: the card says
    /// Saving, not Transcribing.
    var isSaving = false
    var elapsed: TimeInterval = 0
    /// The meter. Copied only while recording: the controller zeroes its
    /// history the moment Stop is pressed, a beat before it leaves
    /// `.recording`, so this copy is what freezes the bars where they stopped
    /// instead of flattening them.
    var levels: [Double] = Array(repeating: 0, count: MeetingController.levelHistoryCount)
    /// "3/12" while a long recording transcribes in parts; nil for one part,
    /// where a counter would only ever say "0/1".
    var chunkProgress: String?
    /// "About 4 minutes left", once that can be told.
    var timeLeft: String?
    /// What the recording captures, for the badge by the clock.
    var capture: ConversationCapture = .audioOnly
    var isPhoneListening = false
    /// The call prompt the card carries instead of a recording, mirrored from
    /// `CallPromptController` — and, like the rest, held while the card fades
    /// out, after the controller has already let it go. While a conversation
    /// records, the end prompt asking whether to stop it.
    var prompt: CallPrompt?
    /// The end prompt's minute, for the ring in its Stop & Transcribe; nil
    /// for the call prompt, which has none to show.
    var promptCountdown: UndoCountdown?

    /// Bumped each time the card appears from hidden, which replays its
    /// entrance (see `HUDPresentation`).
    var presentationCount = 0
    /// Set inside `hudExit` while the card leaves; the panel orders out when
    /// that animation finishes.
    var isDismissing = false
    /// When the card appeared or last changed size, on the monotonic clock.
    /// A Stop button that moves or pops up under the pointer must not take a
    /// click aimed at whatever was there before — see `LiveHUDState.click`.
    @ObservationIgnored var placedAt: TimeInterval = 0
}

// MARK: - Panel

/// Concrete for the same reason as the dictation panel's
/// `FirstMouseHostingView`: a generic `NSHostingView` subclass crashes the
/// Release optimizer. First mouse, because the Stop buttons have to work on
/// the first click while another app is frontmost.
private final class ConversationHUDHostingView: NSHostingView<ConversationHUDView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The conversation's floating card. A panel of its own, not a mode of the
/// dictation HUD: a dictation taken mid-meeting must never fight it for the
/// window or the position. It never takes key — there is nothing on it to
/// type into — and it only reads `MeetingController` and calls `stop()` or
/// `stopAndSave()`. While no conversation records it can carry
/// `CallPromptController`'s offer instead, and while one records, its
/// question whether the call has ended; it hands either card's two answers
/// back to the controller.
@MainActor
final class ConversationHUDPanel {
    static let shared = ConversationHUDPanel()

    private var panel: HUDPanel?
    private let state = ConversationHUDState()

    /// Anchored by the card's TOP-centre, just under the menu bar: as far as
    /// the screen allows from the dictation card's bottom-centre home, so the
    /// two never land on each other. Size changes keep that top edge put.
    let placement = HUDPanelPlacement(
        edge: .top,
        anchorsDefaultsKey: "conversation.hud.anchors"
    ) { visible in
        NSPoint(x: visible.midX, y: visible.maxY - HUDMetrics.conversationTopInset)
    }

    private var isObserving = false
    private var defaultsObserver: (any NSObjectProtocol)?
    /// Bumped by every show and every dismissal, so an exit animation that
    /// finishes after the card came back cannot order it out.
    private var presentationTicket = 0

    private init() {}

    // MARK: Observing

    /// Starts following the conversation and the setting. Once, at launch.
    func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        // The setting is written by `@AppStorage` in the Conversations pane.
        // Any default changing posts this, so it is a cheap re-read; `sync`
        // does nothing unless the answer differs from what is on screen.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in ConversationHUDPanel.shared.sync() }
        }
        trackNextMeetingChange()
        sync()
    }

    private func trackNextMeetingChange() {
        withObservationTracking {
            let meeting = MeetingController.shared
            _ = meeting.state
            _ = meeting.elapsed
            _ = meeting.levelHistory
            _ = meeting.progress.completedParts
            _ = meeting.progress.totalParts
            _ = meeting.progress.timeLeft
            _ = meeting.isSavingWithoutTranscript
            _ = meeting.capture
            _ = RemoteControlController.shared.liveListeners
            _ = CallPromptController.shared.prompt
            _ = CallPromptController.shared.endPrompt
        } onChange: { [weak self] in
            // `guard let` first, as in `MenuBarItem`: the Task must capture an
            // immutable reference, not the weak var.
            guard let self else { return }
            // onChange fires *before* the value is written, so read it back on
            // the next main-actor turn — and re-arm, since tracking is one-shot.
            Task { @MainActor in
                self.sync()
                self.trackNextMeetingChange()
            }
        }
    }

    /// Brings the card in line with the conversation and the setting: shown
    /// while one records or transcribes, at the chosen size. Idle or after a
    /// failure it carries the call prompt if there is one — whatever the size
    /// setting, which is about a recording's card, not the offer — and so,
    /// while recording, does the end prompt. Gone otherwise, and while a file
    /// imports, which gets no card.
    private func sync() {
        let meeting = MeetingController.shared
        let isTranscribing: Bool
        switch meeting.state {
        case .recording:
            if let prompt = CallPromptController.shared.endPrompt {
                present(prompt: prompt, countdown: CallPromptController.shared.endCountdown)
                return
            }
            isTranscribing = false
        case .transcribing: isTranscribing = true
        case .idle, .error:
            if let prompt = CallPromptController.shared.prompt {
                present(prompt: prompt, countdown: nil)
            } else {
                dismiss()
            }
            return
        case .importing:
            dismiss()
            return
        }
        // Checked before mirroring: with the card off, an hour of meter ticks
        // would otherwise re-render a hosting view nobody can see.
        guard let size = ConversationHUDSetting.current.size else {
            dismiss()
            return
        }

        if !isTranscribing { state.levels = meeting.levelHistory }
        state.isTranscribing = isTranscribing
        state.isSaving = isTranscribing && meeting.isSavingWithoutTranscript
        state.capture = meeting.capture
        state.isPhoneListening = !isTranscribing && RemoteControlController.shared.liveListeners > 0
        state.elapsed = meeting.elapsed
        let progress = meeting.progress
        state.chunkProgress = progress.totalParts > 1 ? "\(progress.completedParts)/\(progress.totalParts)" : nil
        state.timeLeft = progress.timeLeft
        present(size: size)
    }

    // MARK: Presentation

    private func present(size: HUDSize) {
        let panel = ensurePanel()
        let onScreen = panel.isVisible
        // Leaving a prompt is a change of shape too: Record pressed, the
        // conversation now recording, or Keep Recording on the end prompt.
        let reshaped = state.size != size || state.prompt != nil
        guard !onScreen || reshaped || state.isDismissing else { return }

        state.placedAt = ProcessInfo.processInfo.systemUptime
        show(panel, onScreen: onScreen, cardSize: HUDLayout(recordingAt: size).estimatedCardSize, label: "Conversation HUD") {
            state.size = size
            state.prompt = nil
            state.promptCountdown = nil
        }
    }

    /// The call prompt or the end prompt, in from hidden or in place of
    /// whatever the card held. Its size is a constant, so the frame never
    /// waits on a measurement.
    private func present(prompt: CallPrompt, countdown: UndoCountdown?) {
        let panel = ensurePanel()
        let onScreen = panel.isVisible
        guard !onScreen || state.prompt != prompt || state.isDismissing else { return }

        // A prompt arrives unasked, under a pointer busy with something else,
        // so the click guard matters most here. Record turning into its
        // spinner moves nothing, and does not re-arm it.
        if state.prompt?.id != prompt.id {
            state.placedAt = ProcessInfo.processInfo.systemUptime
        }
        show(panel, onScreen: onScreen, cardSize: HUDMetrics.callPromptCardSize, label: "Call prompt") {
            state.prompt = prompt
            state.promptCountdown = countdown
        }
    }

    /// Puts `update`'s content on the card and the frame at `cardSize`: a new
    /// presentation when the card was hidden or on its way out, a morph in
    /// place when it was already up.
    private func show(_ panel: HUDPanel, onScreen: Bool, cardSize: CGSize, label: String, update: () -> Void) {
        presentationTicket &+= 1
        if !onScreen || state.isDismissing {
            state.isDismissing = false
            state.presentationCount &+= 1
        }

        // Same clock as the dictation card: the frame starts its morph in the
        // same runloop turn as the card's spring.
        let animate = onScreen && HUDFeatureFlags.morphEnabled
        update()
        placement.expect(cardSize: cardSize, animated: animate)
        placement.applyFrame(cardSize: cardSize, animated: animate)
        if !onScreen {
            panel.orderFrontRegardless()
            AppLog.hud.info("\(label, privacy: .public) shown at \(String(describing: panel.frame))")
        }
    }

    /// Plays the card out on `hudExit`, then orders the panel out — unless the
    /// card came back in the meantime.
    private func dismiss() {
        guard let panel, panel.isVisible, !state.isDismissing else { return }
        presentationTicket &+= 1
        let ticket = presentationTicket
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(Motion.hudExit(reduceMotion: reduceMotion)) {
            state.isDismissing = true
        } completion: { [weak self] in
            guard let self, self.presentationTicket == ticket else { return }
            self.panel?.orderOut(nil)
            self.placement.panelHidden()
        }
    }

    /// Stop & Transcribe, or Stop & Save (`transcribe` false). Dropped if the
    /// card only just appeared or moved under the pointer. A stop that ends
    /// in an error opens the Conversations pane, the way the conversation
    /// shortcut's does: the card is gone by then, and the pane is the only
    /// place that says what went wrong.
    fileprivate func stopTapped(transcribe: Bool) {
        guard acceptsClick(on: "Conversation HUD") else { return }
        let meeting = MeetingController.shared
        guard meeting.state == .recording else { return }
        Task { @MainActor in await meeting.stopFromAnotherApp(transcribe: transcribe) }
    }

    /// The prompt card's primary answer (`primary`) or its other one: Record
    /// or Not now on the call prompt, Stop & Transcribe or Keep Recording on
    /// the end prompt — whichever the card shows. Dropped, like a stop, if
    /// the card only just appeared under the pointer.
    fileprivate func promptTapped(primary: Bool) {
        guard acceptsClick(on: "Call prompt") else { return }
        let controller = CallPromptController.shared
        switch state.prompt?.kind {
        case .callEnded:
            if primary { controller.stopRecording() } else { controller.keepRecording() }
        case .callStarted, nil:
            if primary { controller.record() } else { controller.notNow() }
        }
    }

    /// Never for this app, on the call prompt, with the same guard.
    fileprivate func neverTapped() {
        guard acceptsClick(on: "Call prompt"), state.prompt?.kind == .callStarted else { return }
        CallPromptController.shared.never()
    }

    /// False, and logged, while the card has only just appeared or moved
    /// under the pointer.
    private func acceptsClick(on label: String) -> Bool {
        let sincePlaced = ProcessInfo.processInfo.systemUptime - state.placedAt
        guard sincePlaced >= LiveHUDState.clickGuardAfterModeChange else {
            AppLog.hud.info("\(label, privacy: .public) click ignored \(Int(sincePlaced * 1000)) ms after it was placed")
            return false
        }
        return true
    }

    private func ensurePanel() -> HUDPanel {
        if let panel { return panel }

        let p = HUDPanel.makeFloating()
        // It floats for the whole meeting — often while the user is sharing
        // their screen — so keep it out of shares and recordings wherever
        // macOS honours that. The call prompt above all: it appears as a call
        // starts, which is when a screen is most likely being shared.
        p.sharingType = .none
        let hosting = ConversationHUDHostingView(
            rootView: ConversationHUDView(state: state) { size in
                ConversationHUDPanel.shared.placement.cardSizeChanged(size)
            } onStop: {
                ConversationHUDPanel.shared.stopTapped(transcribe: true)
            } onSave: {
                ConversationHUDPanel.shared.stopTapped(transcribe: false)
            } onPromptPrimary: {
                ConversationHUDPanel.shared.promptTapped(primary: true)
            } onPromptSecondary: {
                ConversationHUDPanel.shared.promptTapped(primary: false)
            } onPromptNever: {
                ConversationHUDPanel.shared.neverTapped()
            } onPromptHover: { hovering in
                CallPromptController.shared.setHovering(hovering)
            }
        )
        hosting.frame = NSRect(origin: .zero, size: p.frame.size)
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting

        placement.attach(p)
        panel = p
        return p
    }
}
