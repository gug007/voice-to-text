import AppKit
import SwiftUI

// MARK: - Root
//
// ONE CARD, ONE STACK. Every mode is a subset of the same vertical stack, in
// the same order, inside the same rounded rectangle. Nothing switches on the
// mode at the top level, which is what makes the morph continuous: the meter is
// literally the same view going into transcribing (so its bars freeze in place
// rather than being replaced by unrelated dots) and the control row is the same
// view in every state (so Cancel never jumps).

struct LiveHUDView: View {
    @Bindable var state: LiveHUDState
    /// Reports the card's laid-out size so the panel can size itself to it.
    let onCardSize: (CGSize) -> Void

    var body: some View {
        HUDCard(state: state, onCardSize: onCardSize)
            .padding(HUDMetrics.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .motionEnvironment()
    }
}

// MARK: - The card

private struct HUDCard: View {
    @Bindable var state: LiveHUDState
    let onCardSize: (CGSize) -> Void

    @Environment(\.motion) private var motion

    /// Identity carried across the morph.
    @Namespace private var hudNamespace

    private var layout: HUDLayout { HUDLayout(state: state) }

    var body: some View {
        let layout = self.layout
        let morph: Animation? = HUDFeatureFlags.morphEnabled ? motion.hudMorph : nil

        sections(layout)
            .padding(layout.contentInsets)
            .frame(width: layout.width)
            .hudCardHeight(minimum: layout.minHeight)
            .modifier(HUDCardChrome(layout: layout, placement: LiveHUDPanel.shared.placement))
            // The pointer on the discard notice holds its Undo open.
            .onHover { hovering in
                state.noticeCountdown?.setPaused(hovering && state.mode == .discarded)
            }
            .onGeometryChange(for: CGSize.self, of: { $0.size }, action: onCardSize)
            .animation(morph, value: layout)
            .animation(morph, value: state.reviewBanner)
            .onChange(of: layout) { old, new in
                guard old.mode == new.mode,
                      old.editorHeight != new.editorHeight || old.width != new.width else { return }
                LiveHUDPanel.shared.contentHeightChanged()
            }
            .modifier(HUDPresentation(presentationCount: state.presentationCount))
    }

    // MARK: Sections

    @ViewBuilder
    private func sections(_ layout: HUDLayout) -> some View {
        VStack(alignment: .leading, spacing: HUDMetrics.gap) {
            if let message = bannerMessage {
                HUDBanner(
                    message: message,
                    showsRetry: hasBannerRetry,
                    actionTitle: bannerActionTitle,
                    actionIcon: state.secondaryActionIcon,
                    messageInset: layout.mode == .failed ? Space.s2 : 0,
                    onAction: { state.click(state.onSecondaryAction) }
                ) {
                    performBannerRetry()
                }
                    .transition(.opacity)
            }

            if layout.showsPreparing {
                HUDPreparingBlock(state: state)
                    // Sized to absorb the card's slack, so the model name starts
                    // on the top inset and the control row stays on the bottom.
                    .frame(height: layout.preparingHeight, alignment: .topLeading)
            }

            if layout.showsMeter {
                // While the take waits on its model, the meter's slot says
                // which model and how far along — the preparing card's block,
                // which fits the slot exactly, so nothing around it moves.
                Group {
                    if let phase = modelWaitPhase {
                        HUDPreparingBlock(state: state, phase: phase)
                            .frame(height: HUDMetrics.meterHeight, alignment: .topLeading)
                            .transition(.opacity)
                    } else {
                        LevelBars(
                            samples: state.levelHistory,
                            isFrozen: state.mode == .transcribing,
                            isOverloaded: state.level > LevelBars.overloadThreshold
                        )
                        .frame(height: HUDMetrics.meterHeight)
                        .frame(maxWidth: .infinity)
                        .transition(.opacity)
                    }
                }
                .animation(motion.layout, value: modelWaitPhase == nil)
            }

            if layout.showsStreamText {
                StreamingTranscript(state: state)
                    .frame(height: HUDMetrics.streamTextHeight)
            }

            if layout.showsResumeTranscript {
                ResumeTranscript(state: state)
                    // Sized to absorb the card's slack, so the transcript starts
                    // on the top inset exactly where review's editor did.
                    .frame(height: layout.resumeTranscriptHeight)
            }

            if layout.showsInlineMeter {
                // Carries straight through into transcribing: same row, same
                // slot, bars and dot desaturating in place. Nothing moves.
                let isFrozen = state.mode == .transcribing
                HStack(spacing: HUDMetrics.gap) {
                    RecordingPulse(isLive: !isFrozen, isWarning: state.isSilent)
                    LevelBars(
                        samples: state.levelHistory,
                        isFrozen: isFrozen,
                        isOverloaded: state.level > LevelBars.overloadThreshold
                    )
                    .frame(maxWidth: .infinity)
                    TakeClock(state: state)
                }
                .frame(height: HUDMetrics.inlineMeterHeight)
            }

            if layout.showsEditor {
                ReviewTextEditor(text: $state.reviewText, state: state, fontSize: state.reviewTextSize)
                    .frame(height: layout.editorHeight)
                    .frame(maxWidth: .infinity)
                    // A long transcript must not collide with the banner above
                    // or the chip row below.
                    .mask { EdgeFade() }
                    // Outside the mask, so the bottom fade cannot dim it.
                    .overlay(alignment: .bottom) {
                        HStack(spacing: Space.s4) {
                            ReviewNewLineHint()
                            Spacer(minLength: 0)
                            ReviewCornerNote(count: state.reviewWordCount, flash: state.reviewFlash)
                        }
                        .padding(.horizontal, ReviewTextEditor.lineFragmentPadding)
                        .allowsHitTesting(false)
                    }
            }

            if layout.showsEmptyState {
                Text(state.failureDetail ?? emptyStateLine(layout))
                    .typo(.body)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(height: HUDMetrics.emptyStateHeight, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if layout.showsChipRow {
                HUDActionChipRow(
                    actions: state.reviewActions,
                    runningActionId: state.runningActionId,
                    width: layout.width - HUDMetrics.inset * 2
                ) { action, stops in
                    state.click {
                        // A menu can stay open while the action it offered to
                        // stop finishes; the pick must not start it again.
                        guard stops == (state.runningActionId == action.id) else { return }
                        state.onRunAction?(action)
                    }
                }
                    .frame(height: HUDMetrics.chipRowHeight)
                    .transition(.opacity)
            }

            if let compactRow = layout.compactRow {
                // Small and Medium: the whole card is this one row, in the
                // control row's slot and at its height.
                compactRowView(compactRow)
                    .frame(height: HUDMetrics.controlRowHeight)
            } else {
                HUDControlRow(state: state, layout: layout, namespace: hudNamespace)
                    .frame(height: HUDMetrics.controlRowHeight)
            }
        }
    }

    // MARK: Compact row

    private func compactRowView(_ metrics: HUDCompactMetrics) -> some View {
        HUDCompactRow(
            metrics: metrics,
            phase: compactPhase,
            samples: state.levelHistory,
            isOverloaded: state.level > LevelBars.overloadThreshold,
            readout: compactReadout,
            status: compactStatus,
            transcribingTitle: state.transcribingWaitPhase ?? "Transcribing",
            transcribingFraction: compactTranscribingFraction,
            busyAccessibilityLabel: compactBusyLabel,
            warning: compactWarning,
            readoutBadges: state.loadingModelName.map { [.modelLoading($0)] } ?? [],
            persistentControl: .cancel(hint: HUDKeyHints.escCancel) { state.click(state.onCancel) },
            finishControl: .finish(hint: HUDKeyHints.finish) { state.click(state.onStop) }
        )
    }

    private var compactWarning: (title: String, detail: String)? {
        if state.isTooLoud { return (LiveHUDState.tooLoudTitle, LiveHUDState.tooLoudMessage) }
        if state.isSilent { return (LiveHUDState.noSoundTitle, state.noSoundMessage) }
        return nil
    }

    /// The clock while recording. Transcribing, the clock has nothing left to
    /// count: a take of several parts says how many are done, a take of one
    /// how long it has been transcribing — the Large card's two readouts. A
    /// take waiting on its model says how far along the model is instead.
    private var compactReadout: HUDCompactRow.Readout {
        guard state.mode == .transcribing else {
            return .clock(HUDClock.text(seconds: state.elapsedSeconds))
        }
        if state.transcribingWaitPhase != nil {
            return .counter(FailureCardCopy.percent(state.preparingFraction) ?? "")
        }
        if let progress = state.transcribingProgress, progress.total > 1 {
            return .counter(progress.label)
        }
        return .counter(state.transcribingElapsedLabel)
    }

    private var compactTranscribingFraction: Double? {
        guard state.mode == .transcribing, state.transcribingWaitPhase == nil,
              let progress = state.transcribingProgress, progress.total > 0 else { return nil }
        return Double(progress.current) / Double(progress.total)
    }

    private var compactBusyLabel: String? {
        guard state.mode == .transcribing, state.transcribingWaitPhase == nil,
              let progress = state.transcribingProgress, progress.total > 1 else { return nil }
        return "Transcribing, part \(progress.current) of \(progress.total)"
    }

    private var compactPhase: HUDCompactRow.Phase {
        switch state.mode {
        case .preparing: return .preparing(title: preparingPhase, percent: preparingPercent)
        case .transcribing: return .transcribing
        case .recording, .resumeRecording, .reviewing, .failed, .discarded: return .recording
        }
    }

    /// "Downloading", then "Loading" once the files are on this Mac.
    private var preparingPhase: String {
        FailureCardCopy.preparePhaseTitle(isLoading: state.preparingIsLoading)
    }

    /// The download's progress. A load has none to show.
    private var preparingPercent: String {
        state.preparingIsLoading ? "" : FailureCardCopy.percent(state.preparingFraction) ?? ""
    }

    /// The compact row's tooltip: what the Large card's preparing block would
    /// say, on one or two lines. A transcribing take that is waiting on its
    /// model names the model and how far along it is.
    private var compactStatus: String {
        switch state.mode {
        case .preparing:
            let title = HUDPreparingBlock.title(
                modelName: state.preparingModelName,
                message: state.preparingMessage,
                phase: preparingPhase
            )
            return state.preparingMessage.isEmpty ? title : "\(title)\n\(state.preparingMessage)"
        case .transcribing:
            guard let phase = state.transcribingWaitPhase else { return "Transcribing" }
            let title = HUDPreparingBlock.title(
                modelName: state.preparingModelName,
                message: state.preparingMessage,
                phase: phase
            )
            return FailureCardCopy.percent(state.preparingFraction).map { "\(title) · \($0)" } ?? title
        case .recording, .resumeRecording, .reviewing, .failed, .discarded:
            return ""
        }
    }

    /// What the failure card says it kept: nothing, or how much it captured
    /// and whether that is in History. Said both ways, because the one a
    /// user can't afford to guess is "not": a take the speech gate turned
    /// away lives only on this card, and closing it lets the audio go.
    private func emptyStateLine(_ layout: HUDLayout) -> String {
        guard layout.hasSalvagedAudio else { return "Nothing to review." }
        let captured = Self.capturedDuration(layout.salvagedSeconds)
        return state.failureSavedToHistory
            ? "\(captured) captured — saved to History."
            : "\(captured) captured — not saved."
    }

    /// "Downloading" or "Loading" while a transcribing take waits on its
    /// model; nil otherwise, in every mode.
    private var modelWaitPhase: String? {
        state.mode == .transcribing ? state.transcribingWaitPhase : nil
    }

    /// Tenths below a minute, where the difference between 0.3s and 8.6s is
    /// the whole point; the clock format above it, because "180.0s captured."
    /// is a number to decode rather than a duration to read. This line shows
    /// under every failure card, not just an interrupted one — including an
    /// ordinary long take that tripped the speech gate.
    private static func capturedDuration(_ seconds: Double) -> String {
        seconds < 60 ? String(format: "%.1fs", seconds) : seconds.formattedClock
    }

    // MARK: Banner

    /// One banner vocabulary. A resumed take that produced nothing shows it over
    /// the transcript; a hard failure shows it over the empty state — same 34pt
    /// row, same tint, same Retry affordance. The standalone failure panel is
    /// gone.
    private var bannerMessage: String? {
        switch state.mode {
        case .failed: return state.failureMessage
        case .reviewing, .resumeRecording: return state.reviewBanner
        case .preparing, .recording, .transcribing, .discarded: return nil
        }
    }

    /// Only the review banner carries its own Retry. In `.failed` the control
    /// row owns the card's actions (and Return is bound to the primary one
    /// there), so putting one in the banner too would offer the same action
    /// twice in the same card.
    private var hasBannerRetry: Bool {
        switch state.mode {
        case .reviewing, .resumeRecording: return state.onRetry != nil
        case .failed, .preparing, .recording, .transcribing, .discarded: return false
        }
    }

    /// The review banner's own extra action, for a failed Resume take. In
    /// `.failed` the control row carries it, as it carries Retry.
    private var bannerActionTitle: String? {
        switch state.mode {
        case .reviewing, .resumeRecording: return state.secondaryActionTitle
        case .failed, .preparing, .recording, .transcribing, .discarded: return nil
        }
    }

    private func performBannerRetry() {
        state.click(state.onRetry)
    }
}

// MARK: - Card chrome
//
// What makes content a HUD card, shared by the dictation card and the
// conversation card so the two panels can never look or move differently.

/// The drag surface behind the content, the hover grabber, the clip, the glass
/// with its elevation, and the concentric radius for whatever sits inside —
/// all at one corner radius, so a card that changes shape turns its corners
/// on the same spring as its size.
struct HUDCardChrome: ViewModifier {
    let cornerRadius: CGFloat
    let showsGrabber: Bool
    let placement: HUDPanelPlacement

    /// The layout's radius, and the grabber everywhere but on a compact row:
    /// 4pt above the bars of a 40pt pill, a 2pt line reads as part of the
    /// meter rather than as a handle, and the whole capsule is a drag surface
    /// anyway.
    init(layout: HUDLayout, placement: HUDPanelPlacement) {
        self.init(cornerRadius: layout.cornerRadius, showsGrabber: layout.compactRow == nil, placement: placement)
    }

    /// For content no `HUDLayout` describes — the conversation card's call
    /// prompt.
    init(cornerRadius: CGFloat, showsGrabber: Bool, placement: HUDPanelPlacement) {
        self.cornerRadius = cornerRadius
        self.showsGrabber = showsGrabber
        self.placement = placement
    }

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .background { HUDDragSurface(cornerRadius: cornerRadius, placement: placement) }
            .overlay(alignment: .top) {
                if showsGrabber { HUDGrabber(isVisible: isHovering) }
            }
            // Mid-morph the content can be laid out wider than the card still
            // is. Without this clip it would show outside the card, floating
            // on the desktop.
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .glassCard(cornerRadius: cornerRadius, reduceTransparency: reduceTransparency)
            // Radius 22 published for the concentric law: every control inside
            // the 12pt inset derives 22 − 12 = 10 with no literal anywhere. A
            // compact row publishes its capsule's radius instead.
            .environment(\.plateRadius, cornerRadius)
            .onHover { isHovering = $0 }
    }
}

/// Entrance — scale 0.92→1, opacity 0→1, y +8→0 — on `hudEnter`, replayed
/// whenever `presentationCount` changes: `onAppear` fires once per hosting
/// view, and the hosting view outlives every session. Dismissal — scale
/// 1→0.96, opacity → 0 — plays on whatever animation the panel sets
/// `isDismissing` inside, `hudExit`. Under Reduce Motion the scale holds at 1
/// and only the opacity moves.
struct HUDPresentation: ViewModifier {
    let presentationCount: Int
    var isDismissing: Bool = false

    @Environment(\.motion) private var motion
    @State private var entered = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .offset(y: entered ? 0 : 8)
            .opacity(entered && !isDismissing ? 1 : 0)
            .onAppear { playEntrance() }
            .onChange(of: presentationCount) { playEntrance() }
    }

    private var scale: CGFloat {
        if motion.reduceMotion { return 1 }
        if isDismissing { return 0.96 }
        return entered ? 1 : 0.92
    }

    private func playEntrance() {
        entered = false
        // One turn later: setting both ends of the transition in a single
        // update coalesces them and nothing animates.
        Task { @MainActor in
            withAnimation(motion.hudEnter) { entered = true }
        }
    }
}

/// The card is a drag region. This layer sits BEHIND the content, so
/// buttons, chips and the text view take their clicks first and only the
/// chrome between them starts a drag. A double-click sends the card home.
struct HUDDragSurface: View {
    let cornerRadius: CGFloat
    let placement: HUDPanelPlacement

    @State private var isDragging = false

    var body: some View {
        Color.clear
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onTapGesture(count: 2) { placement.resetPosition() }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { _ in
                        if !isDragging {
                            isDragging = true
                            placement.dragBegan()
                        }
                        placement.dragChanged()
                    }
                    .onEnded { _ in
                        isDragging = false
                        placement.dragEnded()
                    }
            )
    }
}

/// 2 × 28pt grabber at the top centre, on hover only.
struct HUDGrabber: View {
    let isVisible: Bool

    @Environment(\.motion) private var motion

    var body: some View {
        Capsule()
            .fill(Palette.inkFaint.opacity(isVisible ? 0.25 : 0))
            .frame(width: 28, height: 2)
            .padding(.top, 5)
            .allowsHitTesting(false)
            .animation(motion.hover, value: isVisible)
    }
}

extension View {
    /// The HUD's glass, its hairline and its L3 elevation.
    ///
    /// On macOS 26 the card is wrapped in a `GlassEffectContainer` and carries a
    /// `glassEffectID`, so the system morphs the glass shape itself as the card
    /// resizes. Below 26 (and under Reduce Transparency) `glassSurface` falls
    /// back to `.regularMaterial` / an opaque fill, and the shape simply
    /// animates with the frame — radius included, which is what turns a pill's
    /// capsule ends into the review card's corners.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat, reduceTransparency: Bool) -> some View {
        if #available(macOS 26, *) {
            HUDGlassContainer(cornerRadius: cornerRadius) { self }
                .hudElevation(cornerRadius: cornerRadius, reduceTransparency: reduceTransparency)
        } else {
            glassSurface(cornerRadius: cornerRadius, opaqueFill: Palette.canvas)
                .hudElevation(cornerRadius: cornerRadius, reduceTransparency: reduceTransparency)
        }
    }

    func hudElevation(cornerRadius: CGFloat, reduceTransparency: Bool) -> some View {
        modifier(HUDElevation(cornerRadius: cornerRadius, reduceTransparency: reduceTransparency))
    }

    /// The morph identity only where `isActive`: a control `ViewThatFits`
    /// builds in two layouts claims it in one of them.
    @ViewBuilder
    fileprivate func matchedGeometryEffect(id: String, in namespace: Namespace.ID, if isActive: Bool) -> some View {
        if isActive {
            matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}

@available(macOS 26, *)
private struct HUDGlassContainer<Content: View>: View {
    let cornerRadius: CGFloat
    @ViewBuilder let content: Content
    @Namespace private var namespace

    var body: some View {
        GlassEffectContainer(spacing: 18) {
            content
                .glassSurface(cornerRadius: cornerRadius, opaqueFill: Palette.canvas)
                .glassEffectID("hud", in: namespace)
                .glassEffectTransition(.matchedGeometry)
        }
    }
}

/// L3: `0 16px 48px rgba(0,0,0,0.30)` + `0 2px 6px rgba(0,0,0,0.14)`, reduced
/// under Reduce Transparency. Drawn as a masked background rather than a
/// `.shadow` on the card, so it shadows the CARD and not the text on it.
private struct HUDElevation: ViewModifier {
    let cornerRadius: CGFloat
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        content.background { shadow }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var shadow: some View {
        shape
            .fill(Color.black)
            .floatingShadow(reduceTransparency: reduceTransparency)
            .shadow(color: .black.opacity(0.14), radius: 3, y: 2)
            .compositingGroup()
            // Keep the shadow, punch out the card's own footprint — the black
            // proxy must never show through translucent glass.
            .mask {
                Rectangle()
                    .inset(by: -HUDMetrics.gutter * 2)
                    .fill(Color.black)
                    .overlay { shape.blendMode(.destinationOut) }
                    .compositingGroup()
            }
    }
}

/// Top and bottom fade on the review editor, so a long transcript dissolves
/// into the card instead of colliding with the banner above or the chip row
/// below. Matched to `ReviewTextEditor`'s text-container inset: at rest the
/// first and last lines sit clear of the gradient, so a short transcript is
/// never dimmed. The bottom one is over before the inset begins: the corner's
/// new-line hint and word count stand in it, and a line scrolled half out of
/// sight would run through them.
private struct EdgeFade: View {
    static let height: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.height)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: Space.s1)
            Color.clear
                .frame(height: Self.height)
        }
    }
}

/// "82 words" in the review editor's bottom-right corner. It describes the
/// text, so it sits on the text's own surface; in the control row it competed
/// with the buttons for width. The editor's sizing (`ReviewEditorSizing`)
/// leaves 2pt under the last line and the text inset below that, so at rest
/// the count clears the text. Hidden while the editor is empty.
private struct ReviewCornerNote: View {
    let count: Int
    /// What stands in the count's place for a moment, shown even over an
    /// empty editor.
    var flash: LiveHUDState.ReviewFlash?

    @Environment(\.increaseContrast) private var increaseContrast

    var body: some View {
        switch flash {
        case .zoom(let percent):
            Text("\(percent)%")
                .typo(.mono)
                .foregroundStyle(Palette.inkMuted)
                .accessibilityLabel("Text size \(percent) percent")
        case .unchanged(let actionName):
            // A long name gives way, never what became of the action.
            HStack(spacing: 0) {
                Text("✓ \(actionName)")
                Text(": \(LiveHUDState.actionUnchanged)")
                    .fixedSize()
            }
            .typo(.caption)
            .foregroundStyle(Palette.inkMuted)
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(actionName): \(LiveHUDState.actionUnchanged)")
        case nil:
            if count > 0 {
                Text(Self.label(count))
                    .typo(.caption)
                    .foregroundStyle(Palette.inkFaint(increaseContrast: increaseContrast))
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
        }
    }

    /// "82 words", "1 word" (`LiveHUDState.reviewWordCount`).
    static func label(_ count: Int) -> String {
        count == 1 ? "1 word" : "\(count) words"
    }
}

/// "⇧↩ new line" in the editor's other corner: Return pastes here, which
/// nobody expects of a text field.
private struct ReviewNewLineHint: View {
    @Environment(\.increaseContrast) private var increaseContrast

    var body: some View {
        Text("⇧↩ new line")
            .typo(.caption)
            .foregroundStyle(Palette.inkFaint(increaseContrast: increaseContrast))
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("Shift-Return for a new line")
    }
}

/// The clock of a take being recorded, or that its microphone has heard
/// nothing, in the clock's place.
private struct TakeClock: View {
    let state: LiveHUDState

    @Environment(\.motion) private var motion

    var body: some View {
        Group {
            if state.isSilent {
                HUDCaption(LiveHUDState.noSoundTitle)
                    .help(state.noSoundMessage)
                    .accessibilityLabel(state.noSoundMessage)
                    .transition(.opacity)
            } else {
                HUDClock(seconds: state.elapsedSeconds)
                    .transition(.opacity)
            }
        }
        .fixedSize()
        .animation(motion.hover, value: state.isSilent)
    }
}

// MARK: - Control row

/// The one control row, present in every mode. Cancel stands alone at the
/// leading edge while a take is live and in review, so a slip on Finish or
/// Paste can't land on it. It and the primary action carry
/// `matchedGeometryEffect` identities, so the failure card's Close slides into
/// the trailing group instead of popping.
private struct HUDControlRow: View {
    @Bindable var state: LiveHUDState
    let layout: HUDLayout
    let namespace: Namespace.ID

    @Environment(\.motion) private var motion

    var body: some View {
        HStack(spacing: Space.s4) {
            switch layout.mode {
            case .preparing:
                // Nothing to finish yet, but a stalled download has to have a
                // way out — the hotkey policy already maps this to
                // `cancelPendingRecording`, so Cancel keeps its `esc` hint.
                cancelButton(title: "Cancel", hint: escCancelHint)
                // Neutral verb: the block above names the phase precisely
                // ("Downloading 3/12 files", "Compiling…"), so this row only has
                // to say the app is working and how far along it is.
                ShimmerText("Preparing")
                    .typo(.headline)
                Text(preparingDetail)
                    .typo(.mono)
                    .foregroundStyle(Palette.inkFaint)
                    .contentTransition(.numericText())
                Spacer(minLength: Space.s4)

            case .recording, .resumeRecording:
                cancelButton(title: "Cancel", hint: escCancelHint)
                    .layoutPriority(1)
                // In the spacer's place, so it is the first thing to go when
                // the row runs short — Cancel and Finish never truncate for it.
                ViewThatFits(in: .horizontal) {
                    if state.isTooLoud {
                        HStack(spacing: Space.s4) {
                            Spacer(minLength: Space.s4)
                            TooLoudCaption()
                        }
                        .transition(.opacity)
                    } else if state.loadingModelName != nil {
                        HStack(spacing: Space.s4) {
                            Spacer(minLength: Space.s4)
                            ModelLoadingCaption()
                        }
                        .transition(.opacity)
                    }
                    Spacer(minLength: Space.s4)
                }
                .animation(motion.hover, value: state.isTooLoud)
                .animation(motion.hover, value: state.loadingModelName)
                if !layout.showsInlineMeter {
                    TakeClock(state: state)
                }
                primaryButton(title: "Finish", hint: finishHint) { state.click(state.onStop) }
                    .layoutPriority(1)

            case .transcribing:
                // A hung cloud request has to have a way out, so Cancel stays
                // where recording had it, with the same `esc` hint.
                cancelButton(title: "Cancel", hint: escCancelHint)
                if let phase = state.transcribingWaitPhase {
                    // Waiting on the model, not transcribing yet: the elapsed
                    // clock would count the download as transcription time.
                    // On the compact card the name drops out first.
                    ShimmerText(phase)
                        .typo(.headline)
                    ViewThatFits(in: .horizontal) {
                        transcribingDetailText(modelWaitDetail)
                        transcribingDetailText(FailureCardCopy.percent(state.preparingFraction) ?? "")
                    }
                } else {
                    ShimmerText("Transcribing")
                        .typo(.headline)
                    transcribingDetailText(transcribingDetail)
                }
                Spacer(minLength: Space.s4)

            case .reviewing:
                // Key hints go before any label is cut. Left to share the
                // width itself, the row once gave Resume an equal split with a
                // flexible slot beside the word count and drew it as
                // "Resu… ⌘R" with room to spare. Each layout below fixes its
                // controls at their ideal width, so it fits whole or is passed
                // over.
                ViewThatFits(in: .horizontal) {
                    reviewingControls(showsHints: true)
                    reviewingControls(showsHints: false)
                }

            case .failed:
                Spacer(minLength: Space.s4)
                if state.offersCopy {
                    HUDButton(title: "Copy", systemImage: "doc.on.doc", role: .secondary) {
                        state.click(state.onCopy)
                    }
                    .help("Copy the text to the clipboard")
                }
                if let secondaryTitle = state.secondaryActionTitle {
                    HUDButton(
                        title: secondaryTitle,
                        systemImage: state.secondaryActionIcon,
                        role: .secondary
                    ) { state.click(state.onSecondaryAction) }
                }
                // Esc in the key card always closes it, whatever "Esc cancels
                // dictation" says — that setting is about Esc in other apps.
                cancelButton(title: "Close", hint: "esc")
                if let actionTitle = state.failureActionTitle {
                    primaryButton(
                        title: actionTitle,
                        systemImage: state.failureActionIcon,
                        hint: state.failureActionHint
                    ) { state.click(state.onRetry) }
                }

            case .discarded:
                Text(state.noticeMessage)
                    .typo(.headline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: Space.s4)
                // Same identity as the primary action it replaces, so the
                // button slides out of the review card instead of popping.
                if state.noticeOffersUndo {
                    if let countdown = state.noticeCountdown {
                        Button { state.click(state.onUndo) } label: {
                            HStack(spacing: Space.s4) {
                                UndoCountdownRing(countdown: countdown)
                                Text(state.noticeActionTitle)
                            }
                            .lineLimit(1)
                        }
                        .buttonStyle(GlassButtonStyle(role: .primary))
                        .accessibilityLabel(state.noticeActionTitle)
                        .matchedGeometryEffect(id: "hud.primary", in: namespace)
                        // Taken away under the pointer, the notice never sees
                        // it leave; the controller still holds the countdown.
                        .onDisappear { countdown.setPaused(false) }
                    } else {
                        primaryButton(title: state.noticeActionTitle, systemImage: "arrow.uturn.backward", hint: nil) {
                            state.click(state.onUndo)
                        }
                    }
                }
            }
        }
        .animation(motion.layout, value: state.actionRevertStack.count)
    }

    /// The review row with or without its key hints.
    ///
    /// Copy is an icon: the three choices that decide the take (Cancel,
    /// Resume, Paste) keep their names, and Copy's key is in its tooltip and
    /// in Shortcut → In the Review Card. Only the hinted layout carries the
    /// morph identities: `ViewThatFits` builds both, and two views claiming
    /// one identity at once leave the morph undefined. Without hints, the
    /// keys move into the tooltips.
    private func reviewingControls(showsHints: Bool) -> some View {
        let shortcut = HotkeyStore.shared.binding.displayKeys.joined()
        let resumeTitle = state.hasSelectedWords ? "Replace" : "Resume"
        return HStack(spacing: Space.s4) {
            cancelButton(title: "Cancel", hint: showsHints ? "esc" : nil, morphs: showsHints)
                .help(showsHints ? "" : "Cancel (esc)")
                .fixedSize()
            Spacer(minLength: Space.s4)
            if !state.actionRevertStack.isEmpty, state.runningActionId == nil {
                HUDButton(
                    title: "Undo",
                    systemImage: "arrow.uturn.backward",
                    role: .secondary
                ) { state.click { state.undoLastAction() } }
                    .help("Undo last action")
                    .fixedSize()
                    .transition(.opacity)
            }
            if state.offersCopy {
                HUDIconButton(title: "Copy", systemImage: "doc.on.doc", hint: "⇧⌘C", isCircle: false) {
                    state.click(state.onCopy)
                }
                .accessibilityHint("Copies the text and closes the card")
            }
            HUDButton(
                title: resumeTitle,
                systemImage: "mic.fill",
                hint: showsHints ? "⌘R" : nil,
                role: .accent
            ) { state.click(state.onResume) }
                .help(showsHints ? "" : "\(resumeTitle) (⌘R)")
                .fixedSize()
            primaryButton(title: "Paste", hint: showsHints ? "↩" : nil, morphs: showsHints) {
                state.click(state.onPaste)
            }
            .help("Paste (↩ or \(shortcut))")
            .fixedSize()
        }
    }

    private func cancelButton(title: String, hint: String?, morphs: Bool = true) -> some View {
        HUDButton(title: title, hint: hint, role: .secondary) { state.click(state.onCancel) }
            .matchedGeometryEffect(id: "hud.cancel", in: namespace, if: morphs)
    }

    private var escCancelHint: String? { HUDKeyHints.escCancel }

    private func primaryButton(
        title: String,
        systemImage: String? = nil,
        hint: String?,
        morphs: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        HUDButton(title: title, systemImage: systemImage, hint: hint, role: .primary, action: action)
            .matchedGeometryEffect(id: "hud.primary", in: namespace, if: morphs)
    }

    private var finishHint: String? { HUDKeyHints.finish }

    private var transcribingDetail: String {
        guard let progress = state.transcribingProgress else { return state.transcribingElapsedLabel }
        return "\(progress.label) · \(state.transcribingElapsedLabel)"
    }

    /// "Parakeet TDT v3 · 42%", or the name alone while there is no fraction
    /// to show.
    private var modelWaitDetail: String {
        FailureCardCopy.downloadProgress(modelName: state.preparingModelName, fraction: state.preparingFraction)
    }

    private func transcribingDetailText(_ detail: String) -> some View {
        Text(detail)
            .typo(.mono)
            .foregroundStyle(Palette.inkFaint)
            .lineLimit(1)
            .contentTransition(.numericText())
    }

    private var preparingDetail: String {
        HUDPreparingBlock.percent(state.preparingFraction)
    }
}

private extension TranscribingProgress {
    var label: String { "\(current) / \(total)" }
}

private extension LiveHUDState {
    var transcribingElapsedLabel: String { String(format: "%0.1fs", transcribingElapsedSeconds) }
}

/// The input has been clipping for about a second: a warning glyph and what
/// to do about it, in the warning colour, beside the recording clock.
private struct TooLoudCaption: View {
    var body: some View {
        HUDCaption(LiveHUDState.tooLoudMessage)
            .fixedSize()
    }
}

/// Beside the clock while the take's model loads (`MicFirstPolicy`): the
/// words are being recorded, the transcription just can't start yet.
private struct ModelLoadingCaption: View {
    var body: some View {
        HUDCaption("Loading model", systemImage: "hourglass", tint: Palette.inkMuted)
            .fixedSize()
            .help("The model is loading. \(LiveHUDState.keepTalkingHint)")
            .accessibilityLabel("Loading model. \(LiveHUDState.keepTalkingHint)")
    }
}

// MARK: - Preparing

/// What the card shows while the model is fetched or loaded: which model, which
/// phase, how far along. This is the surface that used to not exist — a first
/// run spent the whole 470MB download with nothing on screen but a menu-bar
/// glyph, which reads as a dead hotkey.
private struct HUDPreparingBlock: View {
    @Bindable var state: LiveHUDState
    /// The phase to name — "Downloading", "Loading" — when the caller has
    /// already worked it out; nil reads it off the engine's message.
    var phase: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(title)
                .typo(.headline)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)

            HUDProgressBar(fraction: state.preparingFraction)

            Text(state.preparingMessage)
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var title: String {
        Self.title(modelName: state.preparingModelName, message: state.preparingMessage, phase: phase)
    }

    /// The phase message is the engine's own text, so the verb is read back off
    /// it rather than tracked separately — a compile that follows a download
    /// must not keep claiming to be downloading. Shared with the compact row's
    /// tooltip, which says the same thing without the room for this block.
    static func title(modelName name: String, message: String, phase: String? = nil) -> String {
        guard !name.isEmpty else { return "Preparing model" }
        if let phase { return "\(phase) \(name)" }
        if message.localizedCaseInsensitiveContains("download") {
            return "Downloading \(name)"
        }
        return "Loading \(name)"
    }

    /// Blank until the registry reports its first sample — an honest "we don't
    /// know yet" beats a 0% that looks like a stalled download.
    static func percent(_ fraction: Double?) -> String {
        guard let fraction else { return "" }
        return "\(Int((fraction * 100).rounded()))%"
    }
}

/// 4pt track. Determinate once the registry reports a fraction; before that a
/// sweep runs across the track so a phase that reports nothing still looks
/// alive. Flat and static under Reduce Motion.
private struct HUDProgressBar: View {
    let fraction: Double?

    @Environment(\.motion) private var motion
    @State private var sweep: CGFloat = -1

    private static let height: CGFloat = 4
    private static let sweepWidth: CGFloat = 0.35

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.ink.opacity(0.10))

                if let fraction {
                    Capsule()
                        .fill(Palette.accent)
                        .frame(width: max(0, min(1, fraction)) * geo.size.width)
                        .animation(motion.layout, value: fraction)
                } else if motion.repeatsAllowed {
                    Capsule()
                        .fill(Palette.accent)
                        .frame(width: geo.size.width * Self.sweepWidth)
                        .offset(x: sweep * geo.size.width)
                        .onAppear {
                            withAnimation(
                                .easeInOut(duration: 1.1).repeatForever(autoreverses: false)
                            ) {
                                sweep = 1
                            }
                        }
                } else {
                    Capsule()
                        .fill(Palette.accent.opacity(0.5))
                        .frame(width: geo.size.width * Self.sweepWidth)
                }
            }
            // The sweep travels a full width past each edge; without this it
            // would paint outside the track and across the card.
            .clipShape(Capsule())
        }
        .frame(height: Self.height)
        .accessibilityLabel("Model preparation progress")
    }
}

/// SF Mono 13/medium, digits rolling rather than popping. Shared with the
/// compact rows, the conversation card and the Settings previews, so every
/// card keeps one clock.
struct HUDClock: View {
    let text: String

    /// A dictation take: minutes and seconds, however long it runs.
    init(seconds: Double) {
        text = Self.text(seconds: seconds)
    }

    /// Already formatted — a conversation's `formattedClock`, which grows an
    /// hours field past the hour.
    init(text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .typo(.clock)
            .foregroundStyle(Palette.inkFaint)
            .contentTransition(.numericText())
    }

    static func text(seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Streaming / resumed transcript

/// Placeholder + live partial for streaming engines. The three-line height is
/// reserved by a hidden sizer so the card never reflows word by word.
private struct StreamingTranscript: View {
    @Bindable var state: LiveHUDState
    @Environment(\.motion) private var motion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text("\n\n")
                .typo(.body)
                .lineLimit(3, reservesSpace: true)
                .hidden()

            if state.partialTranscript.isEmpty {
                ListeningIndicator()
                    .transition(.opacity)
            } else {
                Text(state.partialTranscript)
                    .typo(.body)
                    .foregroundStyle(Palette.ink.opacity(0.88))
                    .lineLimit(3, reservesSpace: true)
                    .truncationMode(.head)
                    .multilineTextAlignment(.leading)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(motion.hover, value: state.partialTranscript)
    }
}

/// The transcript the user was reviewing, kept on screen while a resumed take
/// streams new words in at the caret.
private struct ResumeTranscript: View {
    @Bindable var state: LiveHUDState
    @Environment(\.motion) private var motion

    /// The review editor's size, so Resume doesn't change the text's size.
    private var fontSize: CGFloat { state.reviewTextSize }

    private static let bottomAnchor = "resume-transcript-end"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    composed
                        .font(.system(size: fontSize))
                        .lineSpacing(Typo.extraLeading(
                            size: fontSize,
                            weight: .regular,
                            target: ReviewTextSize.lineHeight(for: fontSize)
                        ))
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, ReviewTextEditor.lineFragmentPadding)
                        .padding(.vertical, ReviewTextEditor.verticalTextInset)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    Color.clear.frame(height: 1).id(Self.bottomAnchor)
                }
            }
            .onChange(of: state.partialTranscript) {
                withAnimation(motion.hover) {
                    proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Prior transcript in `ink`; the in-progress dictation streams in
    /// `inkMuted` at the caret so it's clear where the new words will land and
    /// that they are not final yet. Buffered engines emit no partial, so the
    /// prior text simply stays put. Words the take replaces stay until it has
    /// been transcribed, crossed out, with what is said in their place after
    /// them.
    private var composed: Text {
        var result = Text(state.recordingPrefix).foregroundColor(Palette.ink)
        if !state.recordingReplaced.isEmpty {
            result = result + Text(state.recordingReplaced)
                .foregroundColor(Palette.inkMuted)
                .strikethrough()
        }
        if !state.partialTranscript.isEmpty {
            if needsLeadingSpace { result = result + Text(" ") }
            result = result + Text(state.partialTranscript).foregroundColor(Palette.inkMuted)
        }
        result = result + Text(state.recordingSuffix).foregroundColor(Palette.ink)
        return result
    }

    private var needsLeadingSpace: Bool {
        guard let last = state.recordingReplaced.last ?? state.recordingPrefix.last,
              let first = state.partialTranscript.first else { return false }
        return !last.isWhitespace && !first.isWhitespace
    }
}

// MARK: - Review editor

/// How tall the review editor has to be to show a transcript without
/// scrolling: laid out the way the editor lays it out — its font, its width
/// inside the wide card, its line-fragment padding and text inset.
@MainActor
final class ReviewEditorSizing {
    private let storage = NSTextStorage()
    private let container = NSTextContainer()
    private let manager = NSLayoutManager()

    init() {
        container.lineFragmentPadding = ReviewTextEditor.lineFragmentPadding
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    func naturalHeight(of text: String, fontSize: CGFloat) -> CGFloat {
        let font = ReviewTextEditor.font(size: fontSize)
        container.size = NSSize(width: Self.textWidth(fontSize: fontSize), height: .greatestFiniteMagnitude)
        storage.setAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        manager.ensureLayout(for: container)
        let lines = max(manager.usedRect(for: container).height, manager.defaultLineHeight(for: font))
        // A point or two of slack: a measurement that came up short would
        // leave the last line a hair under the fade, with a scroller for it.
        return (lines + ReviewTextEditor.verticalTextInset * 2 + 2).rounded(.up)
    }

    /// The editor's width inside the review card at `fontSize` (wider at the
    /// largest sizes), less a legacy scroller's, which takes its width out of
    /// the text rather than floating over it.
    private static func textWidth(fontSize: CGFloat) -> CGFloat {
        let card = ReviewTextSize.cardWidth(for: fontSize, regular: HUDMetrics.wideWidth)
        let width = card - HUDMetrics.inset * 2
        guard NSScroller.preferredScrollerStyle == .legacy else { return width }
        return width - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    }
}

/// NSTextView-backed editor: we need the caret or selection when Resume is
/// pressed so the next transcription can be spliced in there.
/// SwiftUI's TextEditor doesn't expose a selection binding on macOS in a way
/// that survives panel focus changes, so we wrap an NSTextView directly.
private struct ReviewTextEditor: NSViewRepresentable {
    @Binding var text: String
    let state: LiveHUDState
    /// `LiveHUDState.reviewTextSize`, passed in so a step re-renders the editor.
    let fontSize: CGFloat

    /// Where the editor's text sits inside its frame. `ResumeTranscript` pads
    /// by the same amounts, so the text doesn't jump when the card switches
    /// between review and a resumed take.
    static let verticalTextInset: CGFloat = 12
    static let lineFragmentPadding: CGFloat = 5
    static func font(size: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: ReviewTextSize.clamped(size))
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = FocusOnAttachTextView.scrollableTextView()
        Self.configureScrollView(scrollView)
        guard let textView = scrollView.documentView as? NSTextView else {
            return scrollView
        }
        Self.configureTextView(textView, delegate: context.coordinator)
        textView.font = Self.font(size: fontSize)
        // Read first: setting the text moves the caret, which the delegate
        // writes back to the state.
        let selection = clampedRange(state.selectedRange, in: text)
        textView.string = text
        textView.setSelectedRange(selection)
        context.coordinator.lastSyncedText = text
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }

        // A size step: plain text, so the font covers every character, and
        // the caret and scroll position stay where they were.
        let font = Self.font(size: fontSize)
        if textView.font != font {
            textView.font = font
            textView.typingAttributes[.font] = font
        }

        // Skip resync when nothing came in from the outside — otherwise we'd
        // clobber the user's caret on every keystroke (textDidChange writes
        // through the binding, which triggers updateNSView).
        guard textView.string != text, context.coordinator.lastSyncedText != text else {
            return
        }
        textView.breakUndoCoalescing()
        let selection = clampedRange(state.selectedRange, in: text)
        textView.string = text
        // The replacement bypassed the undo machinery, so recorded operations
        // now target ranges in text that no longer exists — replaying them
        // would corrupt the transcript or raise NSRangeException.
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(selection)
        context.coordinator.lastSyncedText = text
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    private func clampedRange(_ range: NSRange, in text: String) -> NSRange {
        let length = (text as NSString).length
        let location = max(0, min(range.location, length))
        let extent = max(0, min(range.length, length - location))
        return NSRange(location: location, length: extent)
    }

    /// Takes first responder the moment it lands in the panel. SwiftUI calls
    /// `makeNSView` before inserting the view, and the insertion can trail the
    /// next main-queue turn, so focusing "on the next run loop" found no window
    /// and left the panel itself as first responder: Return, typing and
    /// Shift+Return went nowhere until the user clicked into the text.
    private final class FocusOnAttachTextView: NSTextView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }
    }

    private static func configureTextView(_ textView: NSTextView, delegate: NSTextViewDelegate) {
        textView.delegate = delegate
        // The Transcript register: SF Pro 15 / line-height 21, in `ink` — not
        // white-on-black. ⌘+ and ⌘− step it (`ReviewTextSize`); the caller
        // sets the size.
        // Keeps the first and last lines out of the scroll-edge gradient.
        textView.textContainerInset = NSSize(width: 0, height: verticalTextInset)
        textView.textContainer?.lineFragmentPadding = lineFragmentPadding
        textView.textColor = Palette.inkNS
        textView.insertionPointColor = Palette.accentNS
        textView.selectedTextAttributes = [
            .backgroundColor: Palette.accentNS.withAlphaComponent(0.22)
        ]
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
    }

    private static func configureScrollView(_ scrollView: NSScrollView) {
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ReviewTextEditor
        /// Last text we either sent to or received from the NSTextView.
        /// Lets `updateNSView` distinguish "user just typed" from "binding
        /// changed externally" and skip self-inflicted refreshes.
        var lastSyncedText: String = ""

        init(parent: ReviewTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            lastSyncedText = textView.string
            parent.text = textView.string
            parent.state.selectedRange = textView.selectedRange()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.state.selectedRange = textView.selectedRange()
        }

        /// Return pastes; Shift+Return inserts a literal newline.
        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
            let shiftHeld = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            if shiftHeld {
                return false // let the text view insert the newline itself
            }
            parent.state.onPaste?()
            return true // swallow the Return so it pastes instead of adding a line
        }
    }
}
