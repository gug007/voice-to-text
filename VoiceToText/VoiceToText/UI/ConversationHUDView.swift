import SwiftUI

// MARK: - Root
//
// The conversation card is the dictation card's recording state and nothing
// else: one shape for both of its phases, laid out by `HUDLayout(recordingAt:)`
// and worn in the same chrome. Its controls are the two ways to end a
// recording that keep it: Stop & Transcribe, and Stop & Save beside it.
//
// Before a recording, the same card can carry the call prompt instead
// (`CallPromptContent`). One card for both, so Record morphs the offer into
// the recording it started rather than swapping one floating thing for
// another in the same spot. During one, it can turn into the end prompt the
// same way, and back again on Keep Recording.

struct ConversationHUDView: View {
    @Bindable var state: ConversationHUDState
    /// Reports the card's laid-out size so the panel can size itself to it.
    let onCardSize: (CGSize) -> Void
    let onStop: () -> Void
    let onSave: () -> Void
    /// The prompt card's primary answer (Record, or Stop & Transcribe) and
    /// its other one (Not now, or Keep Recording).
    let onPromptPrimary: () -> Void
    let onPromptSecondary: () -> Void
    /// The call prompt's Never for this app.
    let onPromptNever: () -> Void
    /// The pointer over the prompt card, which holds its countdown.
    let onPromptHover: (Bool) -> Void

    var body: some View {
        ConversationCard(
            state: state,
            onCardSize: onCardSize,
            onStop: onStop,
            onSave: onSave,
            onPromptPrimary: onPromptPrimary,
            onPromptSecondary: onPromptSecondary,
            onPromptNever: onPromptNever,
            onPromptHover: onPromptHover
        )
        .padding(HUDMetrics.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .motionEnvironment()
    }
}

private struct ConversationCard: View {
    @Bindable var state: ConversationHUDState
    let onCardSize: (CGSize) -> Void
    let onStop: () -> Void
    let onSave: () -> Void
    let onPromptPrimary: () -> Void
    let onPromptSecondary: () -> Void
    let onPromptNever: () -> Void
    let onPromptHover: (Bool) -> Void

    @Environment(\.motion) private var motion

    var body: some View {
        let layout = HUDLayout(recordingAt: state.size)
        let morph: Animation? = HUDFeatureFlags.morphEnabled ? motion.hudMorph : nil
        let placement = ConversationHUDPanel.shared.placement
        let isPrompt = state.prompt != nil

        Group {
            if let prompt = state.prompt {
                CallPromptContent(
                    prompt: prompt,
                    countdown: state.promptCountdown,
                    onPrimary: onPromptPrimary,
                    onSecondary: onPromptSecondary,
                    onNever: onPromptNever
                )
                .padding(HUDMetrics.inset)
                .frame(width: HUDMetrics.callPromptCardSize.width)
                .transition(.opacity)
            } else {
                recording(layout)
                    .padding(layout.contentInsets)
                    .frame(width: layout.width)
                    .transition(.opacity)
            }
        }
        // The card's height is its content's, never the panel's: the panel is
        // sized FROM this, so it must not be sized BY it.
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: isPrompt ? nil : layout.minHeight)
        // One chrome for both contents — same identity — so the glass carries
        // its size and corners across from the prompt to the recording.
        .modifier(isPrompt
            ? HUDCardChrome(cornerRadius: Radius.hud, showsGrabber: true, placement: placement)
            : HUDCardChrome(layout: layout, placement: placement))
        .onHover { hovering in onPromptHover(hovering && isPrompt) }
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: onCardSize)
        .animation(morph, value: layout)
        .animation(morph, value: state.isTranscribing)
        .animation(morph, value: state.isPhoneListening)
        .animation(morph, value: state.capture)
        .animation(morph, value: isPrompt)
        .modifier(HUDPresentation(presentationCount: state.presentationCount, isDismissing: state.isDismissing))
    }

    private func recording(_ layout: HUDLayout) -> some View {
        ConversationHUDContent(
            layout: layout,
            isTranscribing: state.isTranscribing,
            isSaving: state.isSaving,
            samples: state.levels,
            // The newest sample is the current level.
            isOverloaded: !state.isTranscribing && (state.levels.last ?? 0) > LevelBars.overloadThreshold,
            clock: state.elapsed.formattedClock,
            chunkProgress: state.chunkProgress,
            timeLeft: state.timeLeft,
            stopHint: HUDKeyHints.stopConversation,
            capture: state.capture,
            isPhoneListening: state.isPhoneListening,
            onStop: onStop,
            onSave: onSave
        )
    }
}

// MARK: - Content

/// The conversation card's sections at any size, from plain values — the live
/// card passes the mirrored session, the Settings preview a sample phrase.
///
/// Recording: dot, meter, clock, what is being captured, Stop & Save and
/// Stop & Transcribe.
/// Transcribing: the bars freeze, the dot greys, the clock holds the
/// recording's length, Stop & Save leaves and Stop's exact slot spins. Where
/// there is room for it the chunk counter says how far along a long recording
/// is. After Stop & Save the same busy card says Saving for the moment the
/// file takes to land.
struct ConversationHUDContent: View {
    let layout: HUDLayout
    let isTranscribing: Bool
    /// The busy phase is a Stop & Save filing its audio, not a transcription.
    var isSaving: Bool = false
    let samples: [Double]
    var isOverloaded: Bool = false
    /// The recording's length, `formattedClock`.
    let clock: String
    /// "3/12", or nil for a one-chunk recording.
    var chunkProgress: String?
    /// "About 4 minutes left", once that can be told.
    var timeLeft: String?
    /// The conversation shortcut, when one is set.
    var stopHint: String?
    /// Whether the screen is being recorded too, said in a badge by the clock.
    var capture: ConversationCapture = .audioOnly
    var isPhoneListening: Bool = false
    var onStop: () -> Void = {}
    var onSave: () -> Void = {}

    var body: some View {
        if let compactRow = layout.compactRow {
            HUDCompactRow(
                metrics: compactRow,
                phase: isTranscribing ? .transcribing : .recording,
                samples: samples,
                isOverloaded: isOverloaded,
                readout: compactReadout(compactRow),
                status: busyStatus,
                busyAccessibilityLabel: busyStatus,
                readoutBadges: badges,
                recordingControl: .stopAndSave(action: onSave),
                finishControl: .stopAndTranscribe(hint: stopHint, action: onStop)
            )
            .frame(height: HUDMetrics.controlRowHeight)
        } else {
            fullCard
        }
    }

    private var badges: [HUDCompactRow.Badge] {
        isPhoneListening ? [.capture(capture), .phoneListening] : [.capture(capture)]
    }

    /// The pill keeps the clock and puts the counter in the spinner's tooltip;
    /// the bar has room to print it, in the clock's place.
    private func compactReadout(_ metrics: HUDCompactMetrics) -> HUDCompactRow.Readout {
        if isTranscribing, metrics.controls == .labels, let chunkProgress {
            return .counter(chunkProgress)
        }
        return .clock(clock)
    }

    private var busyTitle: String {
        isSaving ? "Saving" : "Transcribing"
    }

    /// The spinner's tooltip and VoiceOver name: "Transcribing. About 4 minutes
    /// left", or "Transcribing 3/12" before that is known.
    private var busyStatus: String {
        if let timeLeft { return "\(busyTitle). \(timeLeft)" }
        return chunkProgress.map { "\(busyTitle) \($0)" } ?? busyTitle
    }

    /// Large: the dictation card's recording sections — the 56pt meter over the
    /// control row — with Stop & Save and Stop & Transcribe where Cancel and
    /// Finish would be.
    private var fullCard: some View {
        VStack(alignment: .leading, spacing: HUDMetrics.gap) {
            LevelBars(samples: samples, isFrozen: isTranscribing, isOverloaded: isOverloaded)
                .frame(height: HUDMetrics.meterHeight)
                .frame(maxWidth: .infinity)

            Group {
                if isTranscribing {
                    busyRow
                } else {
                    // The clock outgrows its slot past the hour and the stop
                    // hint is as long as the user's shortcut, so the row gives
                    // up names in order. An audio-only recording keeps Stop &
                    // Save's, as it always has; one that films the screen, or
                    // was meant to, says so before it names a button.
                    ViewThatFits(in: .horizontal) {
                        recordingRow(namesBadges: true, namesSave: true)
                        if capture == .audioOnly {
                            recordingRow(namesBadges: false, namesSave: true)
                        }
                        recordingRow(namesBadges: true, namesSave: false)
                        recordingRow(namesBadges: false, namesSave: false)
                    }
                }
            }
            .frame(height: HUDMetrics.controlRowHeight)
        }
    }

    private func recordingRow(namesBadges: Bool, namesSave: Bool) -> some View {
        HStack(spacing: Space.s4) {
            HStack(spacing: Space.s3) {
                HUDClock(text: clock)
                ForEach(badges) { badge in
                    HUDReadoutBadge(badge: badge, showsTitle: namesBadges)
                        .transition(.opacity)
                }
            }
            .fixedSize()
            // The row's own spacing is gap enough when it's tight.
            Spacer(minLength: 0)
            saveButton(named: namesSave)
            stopButton(action: onStop)
                .fixedSize()
        }
    }

    /// As the dictation card's transcribing row says it, with the time left
    /// as its detail, or the chunk counter where that is unknown or too long.
    private var busyRow: some View {
        HStack(spacing: Space.s4) {
            ShimmerText(busyTitle)
                .typo(.headline)
            ViewThatFits(in: .horizontal) {
                if let timeLeft { busyDetail(timeLeft) }
                busyDetail(chunkProgress ?? "")
            }
            Spacer(minLength: Space.s4)
            HUDBusySlot(status: busyStatus, accessibilityLabel: busyStatus) {
                stopButton(action: {})
            }
        }
    }

    private func busyDetail(_ text: String) -> some View {
        Text(text)
            .typo(.mono)
            .foregroundStyle(Palette.inkFaint)
            .lineLimit(1)
            .contentTransition(.numericText())
    }

    @ViewBuilder
    private func saveButton(named: Bool) -> some View {
        if named {
            HUDButton(
                title: "Stop & Save",
                systemImage: "square.and.arrow.down",
                role: .secondary,
                action: onSave
            )
            .fixedSize()
            .help("Stop and keep the recording without transcribing it. Transcribe it later from History.")
        } else {
            HUDIconButton(
                title: "Stop & Save",
                systemImage: "square.and.arrow.down",
                role: .secondary,
                accessibilityLabel: "Stop and Save",
                action: onSave
            )
        }
    }

    private func stopButton(action: @escaping () -> Void) -> some View {
        HUDButton(
            title: "Stop & Transcribe",
            systemImage: "stop.fill",
            hint: stopHint,
            role: .primary,
            action: action
        )
    }
}
