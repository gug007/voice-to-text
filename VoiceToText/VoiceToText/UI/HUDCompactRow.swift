import SwiftUI

// MARK: - Compact row
//
// Small and Medium draw a live take as ONE row where Large stacks a meter over
// a control row: Cancel, dot, meter, readout, Finish. The two ends of the row
// are the two ends of a take, with the meter between them, so a slip on one
// button can't land on the other. It is the same row from preparing through
// recording to transcribing — only the middle and the finish slot change — so
// neither button ever moves while the take is live.
//
// The row takes plain values, never a HUD's state object, which is what lets
// both cards share it — the dictation HUD (Cancel + Finish) and the
// conversation HUD (Stop & Save + Stop & Transcribe) — and lets Settings
// preview the very view the live card draws by feeding it a sample phrase.

struct HUDCompactRow: View {
    enum Phase: Equatable {
        /// The model is being fetched or loaded, and the microphone is still
        /// off. `title` is "Downloading" or "Loading"; `percent` is "42%", or
        /// empty while there is no fraction to show.
        case preparing(title: String, percent: String)
        case recording
        /// The meter freezes where it stopped and the finish slot spins.
        case transcribing
    }

    /// What sits between the meter and the controls.
    enum Readout: Equatable {
        /// The take's length, in the HUD clock's register.
        case clock(String)
        /// Chunk progress, "3/12", in the machine register the full cards
        /// print it in.
        case counter(String)
    }

    /// A small symbol beside the readout, named where there is room. A warning
    /// is named everywhere: a triangle alone doesn't say what went wrong.
    struct Badge: Equatable, Identifiable {
        enum Tone { case live, neutral, warning }

        let title: String
        let systemImage: String
        var tone: Tone = .live
        /// The tooltip and what VoiceOver says, when the title alone is too
        /// short to mean anything. The title otherwise.
        var detail: String?

        var id: String { systemImage }
        var spoken: String { detail ?? title }
    }

    /// One control at either end. A circle on the pill, a named capsule on the
    /// bar.
    struct Control {
        let title: String
        let systemImage: String
        var hint: String?
        var role: GlassButtonStyle.Role = .secondary
        /// What VoiceOver says for the pill's circle, when the title reads
        /// badly aloud. The title otherwise.
        var accessibilityLabel: String?
        /// A circle on the bar too, its name in the tooltip: the bar has room
        /// to spell out one long control, not two.
        var iconOnly = false
        let action: () -> Void
    }

    let metrics: HUDCompactMetrics
    let phase: Phase
    let samples: [Double]
    var isOverloaded: Bool = false
    let readout: Readout
    /// What the card is waiting on — the model and its phase while preparing,
    /// a model download or "Transcribing" after Finish. The Large card spells
    /// this out in its own rows; here it is the tooltip.
    var status: String = ""
    /// Transcribing: what the card is doing — "Transcribing", or the model
    /// wait's "Downloading" — in the meter's slot instead of the frozen bars.
    /// Nil keeps the frozen meter, as the conversation card does.
    var transcribingTitle: String?
    /// Transcribing: the share of a take's parts already done, once the
    /// engine has said how many there are. Fills the finish slot's ring.
    var transcribingFraction: Double?
    /// What VoiceOver says for the finish slot while it is busy, when more
    /// than the phase's name: "Transcribing, part 3 of 12".
    var busyAccessibilityLabel: String?
    /// Recording: a problem with the input worth saying. The dot turns to the
    /// warning colour, `title` (two or three words) is printed with a triangle
    /// in the readout's place, and `detail` goes in the tooltip and the
    /// accessibility value. Colour alone is not a message: the amber dot was
    /// invisible to anyone who can't tell it from the red one.
    var warning: (title: String, detail: String)?
    /// Recording: what the take captures, and who is listening in.
    var readoutBadges: [Badge] = []
    /// The row's leading end in every phase, in the same spot: the dictation
    /// card's Cancel. The card's leading inset has to match
    /// (`HUDLayout.leadsWithControl`). Nil on the conversation card, which has
    /// no Cancel on purpose — one stray click must not throw away an hour of
    /// meeting.
    var persistentControl: Control?
    /// Before the finish slot, while recording only: the conversation card's
    /// Stop & Save. It leaves with the recording — there is nothing left to
    /// save once the take is being finished — and the finish slot, pinned to
    /// the trailing edge, stays where it was. Nil on the dictation card.
    var recordingControl: Control?
    /// Finish, or Stop & Transcribe. Live only while recording.
    let finishControl: Control

    @Environment(\.motion) private var motion

    var body: some View {
        HStack(spacing: Space.s4) {
            if let persistentControl {
                control(persistentControl)
                    .fixedSize()
            }
            switch phase {
            case .preparing(let title, let percent):
                preparingLabel(title: title, percent: percent)
                    .accessibilitySortPriority(1)
            case .recording, .transcribing:
                HStack(spacing: Space.s4) {
                    RecordingPulse(isLive: phase == .recording, isWarning: phase == .recording && warning != nil)
                    if phase == .transcribing, let transcribingTitle {
                        ShimmerText(transcribingTitle)
                            .typo(.headline)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        meter
                    }
                    Group {
                        if let warningTitle = shownWarningTitle {
                            HUDCaption(warningTitle)
                                .transition(.opacity)
                        } else {
                            readoutView
                                .transition(.opacity)
                        }
                    }
                    // The meter gives way, never the readout: a conversation's
                    // clock grows to "1:02:33" past the hour.
                    .fixedSize()
                    if phase == .recording {
                        ForEach(readoutBadges) { badge in
                            HUDReadoutBadge(badge: badge, showsTitle: false)
                                .fixedSize()
                                .transition(.opacity)
                        }
                    }
                }
                .help(phase == .recording ? (warning?.detail ?? "") : "")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(phase == .recording ? "Recording" : (busyAccessibilityLabel ?? "Transcribing"))
                .accessibilityValue(leadingAccessibilityValue)
                .accessibilityAddTraits(phase == .recording ? .updatesFrequently : [])
                .animation(motion.hover, value: shownWarningTitle)
                // The finish slot already says what a titled transcribing row does.
                .accessibilityHidden(phase == .transcribing && transcribingTitle != nil)
                // VoiceOver hears what the card is doing before its buttons,
                // though Cancel is drawn first.
                .accessibilitySortPriority(1)
            }

            HStack(spacing: metrics.controlSpacing) {
                if phase == .recording, let recordingControl {
                    control(recordingControl)
                        .transition(.opacity)
                }
                finishSlot
            }
            // Same rule as the readout: the buttons keep their natural width.
            // Left flexible, the bar's capsules split the meter's share and
            // their names truncated.
            .fixedSize()
        }
    }

    private var meter: some View {
        GeometryReader { geo in
            let bars = namesBadge ? metrics.meterBars(fitting: geo.size.width) : metrics.meterBars / meterDivisor
            LevelBars(
                samples: samples,
                isFrozen: phase == .transcribing,
                isOverloaded: isOverloaded,
                barCount: bars,
                barSpacing: metrics.meterSpacing,
                window: metrics.meterWindow * bars / metrics.meterBars
            )
        }
        .frame(height: metrics.meterHeight)
        .frame(maxWidth: .infinity)
    }

    /// A badge that spells out its warning leaves the meter what is left of
    /// the row, which past the hour is a few bars.
    private var namesBadge: Bool {
        phase == .recording && readoutBadges.contains { $0.tone == .warning }
    }

    /// A second badge takes half the meter's room, past the hour, and so does a
    /// warning beside two controls. It then draws half the bars, over half the
    /// time, rather than bars too thin to see.
    private var meterDivisor: Int {
        let isTight = readoutBadges.count > 1 || (shownWarningTitle != nil && recordingControl != nil)
        return isTight ? 2 : 1
    }

    private var readoutText: String {
        switch readout {
        case .clock(let text), .counter(let text): return text
        }
    }

    private var shownWarningTitle: String? {
        phase == .recording ? warning?.title : nil
    }

    /// The clock, the input level the meter draws, then badges and any
    /// warning: "0:14. Input level 80%. Too loud. Move back a little."
    private var leadingAccessibilityValue: String {
        guard phase == .recording else { return readoutText }
        let level = "Input level \(LevelBars.percent(samples.last ?? 0))%"
        let parts = [readoutText, level] + readoutBadges.map(\.spoken) + [warning?.detail].compactMap { $0 }
        return parts.joined(separator: ". ")
    }

    @ViewBuilder
    private var readoutView: some View {
        switch readout {
        case .clock(let text):
            HUDClock(text: text)
        case .counter(let text):
            Text(text)
                .typo(.mono)
                .foregroundStyle(Palette.inkFaint)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
    }

    /// What the model is doing and how far along it is, behind a crossed-out
    /// microphone where recording puts its dot: nothing said yet is heard.
    /// Which model it is, is in the tooltip.
    private func preparingLabel(title: String, percent: String) -> some View {
        HStack(spacing: Space.s4) {
            Image(systemName: "mic.slash.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
                .accessibilityLabel("Microphone off")
            ShimmerText(title)
                .typo(.headline)
            Text(percent)
                .typo(.mono)
                .foregroundStyle(Palette.inkFaint)
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(status)
        .accessibilityElement(children: .combine)
    }

    /// The finish control while recording; before and after, its exact
    /// footprint with a spinner in it (see `HUDBusySlot` for why it is never
    /// an empty gap). The stand-in only holds the slot: the real control
    /// leaving must not morph into it.
    @ViewBuilder
    private var finishSlot: some View {
        if phase == .recording {
            control(finishControl)
        } else {
            HUDBusySlot(
                status: status,
                accessibilityLabel: preparingTitle ?? busyAccessibilityLabel ?? "Transcribing",
                fraction: preparingTitle == nil ? transcribingFraction : nil
            ) {
                control(finishControl, action: {})
            }
        }
    }

    /// Neither shape prints its key hint — there is no room for one — so both
    /// carry it in the tooltip.
    @ViewBuilder
    private func control(_ control: Control, action: (() -> Void)? = nil) -> some View {
        if metrics.controls == .icons || control.iconOnly {
            HUDIconButton(
                title: control.title,
                systemImage: control.systemImage,
                hint: control.hint,
                role: control.role,
                accessibilityLabel: control.accessibilityLabel,
                action: action ?? control.action
            )
        } else {
            HUDButton(title: control.title, role: control.role, radius: metrics.controlRadius, action: action ?? control.action)
                .hudHelp(control.title, hint: control.hint)
        }
    }

    private var preparingTitle: String? {
        if case .preparing(let title, _) = phase { return title }
        return nil
    }
}

/// A glyph and a few words in one colour, in the readout's slot or beside the
/// clock. By default a warning: a triangle, so it reads without telling amber
/// from red.
struct HUDCaption: View {
    let text: String
    let systemImage: String
    let tint: Color

    init(_ text: String, systemImage: String = "exclamationmark.triangle.fill", tint: Color = Palette.signalWarn) {
        self.text = text
        self.systemImage = systemImage
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: Space.s2) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
            Text(text)
                .typo(.captionMedium)
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .accessibilityElement(children: .combine)
    }
}

struct HUDReadoutBadge: View {
    let badge: HUDCompactRow.Badge
    let showsTitle: Bool

    var body: some View {
        HStack(spacing: Space.s2) {
            Image(systemName: badge.systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            if showsTitle || badge.tone == .warning {
                Text(badge.title)
                    .typo(.captionMedium)
                    .foregroundStyle(badge.tone == .warning ? tint : Palette.inkMuted)
                    .lineLimit(1)
            }
        }
        .help(badge.spoken)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(badge.spoken)
    }

    private var tint: Color {
        switch badge.tone {
        case .live: return Palette.signalLive
        case .neutral: return Palette.inkMuted
        case .warning: return Palette.signalWarn
        }
    }
}

extension HUDCompactRow.Badge {
    static let phoneListening = Self(title: "iPhone listening", systemImage: "iphone.radiowaves.left.and.right")

    /// Recording while the take's model loads (`MicFirstPolicy`).
    static func modelLoading(_ modelName: String) -> Self {
        Self(
            title: "Loading model",
            systemImage: "hourglass",
            tone: .neutral,
            detail: "Loading \(modelName). \(LiveHUDState.keepTalkingHint)"
        )
    }

    /// What a conversation records. Red only while the screen is filmed: the
    /// mic is what every recording has.
    static func capture(_ capture: ConversationCapture) -> Self {
        let tone: Tone
        switch capture {
        case .audioOnly: tone = .neutral
        case .screenAndAudio: tone = .live
        case .screenFailed: tone = .warning
        }
        return Self(
            title: capture.failureTitle ?? capture.title,
            systemImage: capture.symbolName,
            tone: tone,
            detail: capture.warning ?? "Recording \(capture.phrase)"
        )
    }
}

// MARK: - The controls each card offers

extension HUDCompactRow.Control {
    /// Dictation: the way out of a stalled download, a recording or a hung
    /// cloud request.
    static func cancel(hint: String?, action: @escaping () -> Void) -> Self {
        Self(title: "Cancel", systemImage: "xmark", hint: hint, role: .secondary, action: action)
    }

    static func finish(hint: String?, action: @escaping () -> Void) -> Self {
        Self(title: "Finish", systemImage: "checkmark", hint: hint, role: .primary, action: action)
    }

    /// Conversations only: stop and keep the audio, untranscribed, to
    /// transcribe later from History. No key does it.
    static func stopAndSave(action: @escaping () -> Void) -> Self {
        Self(
            title: "Stop & Save",
            systemImage: "square.and.arrow.down",
            role: .secondary,
            accessibilityLabel: "Stop and Save",
            iconOnly: true,
            action: action
        )
    }

    /// Conversations: the card's finish control.
    static func stopAndTranscribe(hint: String?, action: @escaping () -> Void) -> Self {
        Self(
            title: "Stop & Transcribe",
            systemImage: "stop.fill",
            hint: hint,
            role: .primary,
            accessibilityLabel: "Stop and Transcribe",
            action: action
        )
    }
}
