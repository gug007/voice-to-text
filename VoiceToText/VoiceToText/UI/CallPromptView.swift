import SwiftUI

/// The call prompt, as the conversation card shows it while no conversation
/// records: the app that took the microphone and the offer, over Never for
/// that app on the leading edge, then Not now and Record — Record in the
/// primary slot, where Stop & Transcribe stands once the card is recording.
/// And the end prompt, as it shows while one records:
/// the app that let go of the microphone, over Keep Recording and Stop &
/// Transcribe, whose ring drains toward the stop that happens by itself while
/// the sentence above counts the seconds.
/// Two fixed-height sections, so the card is exactly
/// `HUDMetrics.callPromptCardSize` either way.
struct CallPromptContent: View {
    let prompt: CallPrompt
    /// The end prompt's minute, which its sentence counts and its ring
    /// drains; nil for the call prompt.
    var countdown: UndoCountdown?
    /// Record, or Stop & Transcribe.
    var onPrimary: () -> Void = {}
    /// Not now, or Keep Recording.
    var onSecondary: () -> Void = {}
    /// Never for this app. The call prompt's only.
    var onNever: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: HUDMetrics.gap) {
            header
            controls
                .frame(height: HUDMetrics.controlRowHeight)
        }
    }

    @ViewBuilder
    private var header: some View {
        if prompt.kind == .callEnded, let countdown {
            // As with the ring, the timeline only decides when to look: often
            // enough that the number turns over with it, on the same clock.
            TimelineView(.animation(minimumInterval: 0.25, paused: countdown.isPaused)) { _ in
                header(caption: Self.text(for: CallEndCaption(
                    secondsLeft: countdown.timeline.remaining(at: UndoCountdown.now)
                )))
            }
            // Read when asked for, not announced at every tick.
            .accessibilityAddTraits(.updatesFrequently)
        } else {
            header(caption: Text(prompt.caption))
        }
    }

    private func header(caption: Text) -> some View {
        HUDPromptHeader(
            icon: prompt.icon,
            // A browser call's title doesn't name the browser, so there the
            // icon speaks; a call app's title already says its name.
            iconLabel: prompt.app.kind == .callApp ? nil : prompt.app.name,
            title: prompt.title,
            caption: caption
        )
    }

    /// The time in full ink, the rest in the caption's own grey.
    private static func text(for caption: CallEndCaption) -> Text {
        Text(caption.lead)
            + Text(caption.timeLeft).foregroundStyle(Palette.ink).monospacedDigit()
            + Text(caption.tail)
    }

    @ViewBuilder
    private var controls: some View {
        switch prompt.kind {
        case .callStarted: startControls
        case .callEnded: endControls
        }
    }

    // MARK: Call started

    private var startControls: some View {
        HStack(spacing: Space.s4) {
            HUDButton(title: prompt.app.neverTitle, role: .secondary, action: onNever)
                .fixedSize()
                .disabled(prompt.isStarting)
                .help("Don't suggest recording \(prompt.app.name) calls again. Turn it back on in Settings › Conversations › Recording Options.")
                .accessibilityHint("Closes this and doesn't suggest recording \(prompt.app.name) calls again. You can turn it back on in Recording Options.")
            Spacer(minLength: Space.s4)
            HUDButton(title: "Not now", role: .secondary, action: onSecondary)
                .fixedSize()
                .disabled(prompt.isStarting)
                .help("Don't ask again until \(prompt.app.name) stops using the microphone")
                .accessibilityHint("Closes this until \(prompt.app.name) stops using the microphone")
            if prompt.isStarting {
                // Record's exact footprint, spinning while the conversation
                // starts: nothing slides under the pointer that just clicked.
                HUDBusySlot(status: "Starting the recording", accessibilityLabel: "Starting the recording") {
                    recordButton
                }
            } else {
                recordButton
            }
        }
    }

    /// "your screen, " or "one window, " when Record would film that too.
    private var filmed: String { ScreenVideoSources.shared.upcomingPhrase.map { "\($0), " } ?? "" }

    private var recordButton: some View {
        HUDButton(title: "Record", systemImage: "record.circle", role: .primary, action: onPrimary)
            .fixedSize()
            .help("Record this call as a conversation: \(filmed)your mic and everything you hear")
            .accessibilityHint("Starts recording a conversation: \(filmed)your microphone and the call's audio")
    }

    // MARK: Call ended

    private var endControls: some View {
        HStack(spacing: Space.s4) {
            Spacer(minLength: Space.s4)
            HUDButton(title: "Keep Recording", role: .secondary, action: onSecondary)
                .fixedSize()
                .help("Keep this recording going, and don't ask again until it stops")
                .accessibilityHint("Keeps recording and doesn't ask again during this recording")
            stopButton
                .fixedSize()
        }
    }

    /// Stop & Transcribe where the recording card has it, with the minute
    /// left before it presses itself drawn as the dictation card's Undo ring.
    private var stopButton: some View {
        Button(action: onPrimary) {
            HStack(spacing: Space.s4) {
                if let countdown {
                    UndoCountdownRing(countdown: countdown)
                        // Taken away under the pointer, the card never sees
                        // it leave; the controller still holds the countdown.
                        .onDisappear { countdown.setPaused(false) }
                } else {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 13, weight: .medium))
                }
                Text("Stop & Transcribe")
            }
            .lineLimit(1)
        }
        .buttonStyle(GlassButtonStyle(role: .primary))
        .help("Stop the recording and transcribe it. Happens by itself when the time runs out.")
        .accessibilityLabel("Stop and Transcribe")
        .accessibilityHint("Stops the recording and transcribes it. Without an answer, this happens by itself when the time runs out.")
    }
}
