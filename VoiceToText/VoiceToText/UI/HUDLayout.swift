import AppKit
import SwiftUI

// MARK: - Metrics
//
// The five magic `NSSize` constants that used to decide how big each panel was
// are gone. What is left is the vocabulary the card is built out of: one inset,
// one gap, one height per section. The card's size is the sum of whatever
// sections its mode shows, and the PANEL's size is the card plus a transparent
// shadow gutter. Change a section height here and every dependent size follows.

nonisolated enum HUDMetrics {
    /// Transparent border around the card, inside the panel. The card's drop
    /// shadow lives here, which is why the panel itself has `hasShadow = false`.
    /// Three 24pt blur radii plus the 16pt vertical offset avoids a hard edge.
    ///
    /// Placement never reads this: `panelFrame` anchors and clamps the card and
    /// adds the gutter last, so resizing the shadow cannot move the HUD.
    static let gutter: CGFloat = 88
    /// Card content inset — 12, down from 20. This is what fixed the compact
    /// recording overflow (112pt of content in an 88pt box).
    /// Every HUD control is therefore radius 22 − 12 = 10, concentrically.
    static let inset: CGFloat = Space.s5
    /// Gap between card sections.
    static let gap: CGFloat = Space.s5

    /// Compact card width: recording and transcribing.
    static let compactWidth: CGFloat = 420
    /// Wide card width: review, failure, and any session resumed out of review.
    static let wideWidth: CGFloat = 600
    /// The discard notice: one line and Undo, no wider than it needs to be.
    static let noticeWidth: CGFloat = 340

    /// The notice card's width for `message` beside a button titled
    /// `actionTitle`: `noticeWidth`, or as much wider as its one line needs,
    /// up to the review card's width, past which the line truncates.
    static func noticeWidth(message: String, actionTitle: String?) -> CGFloat {
        // `Typo.headline`, which the line and the button's title are set in.
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        func width(_ text: String) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        }
        // The line, then the row's spacing and the spacer that ends it.
        var needed = inset * 2 + width(message) + Space.s4 * 2
        if let actionTitle {
            // The row's spacing again, then the button: padding, ring, title.
            needed += Space.s4 + Space.s5 * 2 + UndoCountdownRing.diameter + Space.s4 + width(actionTitle)
        }
        return min(max(noticeWidth, needed), wideWidth)
    }

    static let meterHeight: CGFloat = 56
    /// The meter beside a resumed take's transcript.
    static let inlineMeterHeight: CGFloat = 26
    /// Exactly three reserved lines of streaming transcript.
    static let streamTextHeight: CGFloat = 60
    /// The least the resumed take's read-only transcript block gets: two lines
    /// in the transcript register (21pt each) inside the editor's 12pt insets.
    /// `HUDLayout.editorFloor` keeps the review card tall enough to give it
    /// this much without growing when Resume is pressed.
    static let resumeTextHeight: CGFloat = 66
    /// The review editor's reference height: what `reviewMinHeight` and
    /// `reviewChipsMinHeight` are built around, and as tall as the editor may
    /// grow on any screen. It is no longer a floor: a short take gets a
    /// shorter editor (`HUDLayout.editorHeight(textHeight:cardCeiling:showsChips:)`).
    static let editorHeight: CGFloat = 172
    /// The review editor at its shortest: two lines, so a one-word take still
    /// reads as a field to type in, and the word count in its corner clears
    /// the text.
    static let editorMinHeight: CGFloat = 64
    static let chipRowHeight: CGFloat = 30
    static let bannerHeight: CGFloat = 34
    static let emptyStateHeight: CGFloat = 20
    /// Model name, phase line and progress bar, stacked.
    static let preparingHeight: CGFloat = 56
    /// Control row: one 28pt control, which is the macOS 26 regular metric.
    static let controlRowHeight: CGFloat = 28

    /// The call prompt's text: a 16pt headline line, `Space.s1`, and two
    /// caption lines, 30pt with the leading between them, held open whether
    /// the sentence wraps or not — so the card is one height whichever app it
    /// names, and the panel's estimate is exact. Any less and the caption is
    /// cut to one line.
    static let callPromptTextHeight: CGFloat = 48
    /// The call prompt card: as wide as the Large conversation card Record
    /// can turn it into, and exactly its text and its control row tall.
    static let callPromptCardSize = CGSize(
        width: compactWidth,
        height: inset * 2 + callPromptTextHeight + gap + controlRowHeight
    )

    /// Minimum card heights — the spec's target sizes. Content never has to
    /// fill them; the compact layouts keep ~12pt of deliberate slack rather
    /// than hugging the meter.
    static let recordingMinHeight: CGFloat = 132
    static let recordingLiveMinHeight: CGFloat = 204
    /// The review card with its editor at `editorHeight`. A review card is
    /// these less that editor plus the one it actually has.
    static let reviewMinHeight: CGFloat = 236
    static let reviewChipsMinHeight: CGFloat = 278

    // Single-row sizes (Settings → Recording HUD). Not to be confused with
    // `compactWidth` above, which is the Large card's narrow width: Small and
    // Medium are a different card altogether — dot, meter, clock and the two
    // controls side by side in a capsule, with no stacked sections at all.

    /// Small, the pill. 40pt is one 28pt control with a 6pt (`Space.s3`) inset
    /// above and below it, which is what makes the card's 20pt radius and the
    /// controls' 14 concentric. Cancel and Finish are circles at either end,
    /// their names and keys in tooltips.
    ///
    /// The meter pools only the newest 60 samples, three per bar. All 140 into
    /// 20 bars would be seven per bar and smear syllables into a slow swell;
    /// three keeps each bar about as sharp as the full meter's 2.5, so the pill
    /// moves at the same tempo and simply remembers less.
    static let pill = HUDCompactMetrics(
        cardSize: CGSize(width: 248, height: 40),
        dotInset: Space.s5,
        meterHeight: 18,
        meterBars: 20,
        meterSpacing: Space.s1,
        meterWindow: 60,
        controls: .icons,
        controlSpacing: Space.s2
    )
    /// Medium, the bar: the pill's row with room for Cancel and Finish to say
    /// their names, still without key hints. 84 samples over 24 bars is 3.5 a
    /// bar, for the same reason as the pill's 60.
    static let bar = HUDCompactMetrics(
        cardSize: CGSize(width: 360, height: 48),
        dotInset: Space.s6,
        meterHeight: 22,
        meterBars: 24,
        meterSpacing: Space.s1,
        meterWindow: 84,
        controls: .labels,
        controlSpacing: Space.s3
    )

    /// Default placement: card bottom edge 144pt above the visible frame.
    /// Measured on the card, not the panel, so it is independent of `gutter`.
    static let defaultBottomInset: CGFloat = 144
    /// The conversation card's default: its top edge this far below the menu
    /// bar — close enough to read as attached to it, clear of the screen
    /// margin the clamp enforces.
    static let conversationTopInset: CGFloat = Space.s5
    /// Never let the card touch a screen edge. The panel's transparent shadow
    /// gutter is allowed to overhang it.
    static let screenMargin: CGFloat = 8

    /// `Motion.hudMorph` is `.bouncy(duration: 0.38, extraBounce: 0.06)`. The
    /// NSPanel frame has to travel on the same clock, and AppKit only speaks
    /// `CAMediaTimingFunction`, so this cubic is hand-matched to that spring:
    /// same duration, ~6% overshoot from the control point above 1, settling
    /// flat. It is the closest a Bézier gets to a spring, and the reason the
    /// morph has a kill switch (`HUDFeatureFlags.morphKey`).
    static let morphDuration: TimeInterval = 0.38
    static var morphTiming: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.32, 1.18, 0.52, 1)
    }
}

/// One single-row card size. Only the numbers a designer picks are stored;
/// the radius and every inset derive from them, so the card is still exactly
/// the sum of its parts and the panel estimate cannot drift from it.
nonisolated struct HUDCompactMetrics: Equatable, Sendable {
    nonisolated enum Controls: Equatable, Sendable {
        /// 28pt circles with SF Symbols — the pill.
        case icons
        /// Capsules that name themselves — the bar.
        case labels
    }

    /// The whole card, as the panel sizes it.
    let cardSize: CGSize
    /// From the card's leading edge to the recording dot, on a row the dot
    /// starts (the conversation card). Wider than `controlInset` on purpose:
    /// the dot is 9pt, not 28, and centring it like a control would jam it
    /// into the curve.
    let dotInset: CGFloat
    let meterHeight: CGFloat
    let meterBars: Int
    let meterSpacing: CGFloat
    /// How many of the newest level samples the meter pools.
    let meterWindow: Int
    let controls: Controls
    /// Between two controls at the trailing end: the conversation card's
    /// Stop & Save and Stop & Transcribe.
    let controlSpacing: CGFloat

    /// A capsule: half the card's height.
    var cornerRadius: CGFloat { cardSize.height / 2 }

    /// The inset of any edge a control sits against — whatever centres one 28pt
    /// control in the card's height. At that inset the concentric law leaves the controls
    /// exactly half their own height, so they come out as capsules and circles
    /// without a radius of their own to type.
    var controlInset: CGFloat { (cardSize.height - HUDMetrics.controlRowHeight) / 2 }

    var controlRadius: CGFloat {
        Radius.concentric(parent: cornerRadius, inset: controlInset)
    }

    /// How many bars fit a meter that had to give up room and is `width` wide:
    /// each at least as wide as the gap beside it, so fewer bars rather than
    /// bars too thin to see.
    func meterBars(fitting width: CGFloat) -> Int {
        max(1, min(meterBars, Int((width + meterSpacing) / (meterSpacing * 2))))
    }

    /// `leadsWithControl` when the row starts with a control rather than the
    /// dot: both ends then sit at the one inset that is concentric with the
    /// capsule.
    func contentInsets(leadsWithControl: Bool) -> EdgeInsets {
        EdgeInsets(
            top: controlInset,
            leading: leadsWithControl ? controlInset : dotInset,
            bottom: controlInset,
            trailing: controlInset
        )
    }
}

// MARK: - Layout

/// Which sections the card shows for the current state, and how big that makes
/// it. One value drives both the SwiftUI card and the panel-frame estimate, so
/// the two cannot disagree about what is on screen.
nonisolated struct HUDLayout: Equatable, Sendable {
    let mode: LiveHUDMode
    let showsLiveText: Bool
    let showsChips: Bool
    let hasBanner: Bool
    /// This session came out of a review (Resume), so it keeps the review width.
    let resumedSession: Bool
    /// The failed take captured some audio, so the card says how much instead
    /// of claiming there is nothing to review. It does not imply the samples
    /// were retained — usually they were not.
    let hasSalvagedAudio: Bool
    /// How much, for the card to name.
    let salvagedSeconds: Double
    /// The session's snapshot of the size setting, never the live setting —
    /// see `LiveHUDState.hudSize`.
    let size: HUDSize
    /// The review editor's height: the transcript's own, so a one-sentence
    /// take is not a sentence on top of four empty lines and a long one shows
    /// more of itself before it scrolls. Never under `editorFloor`, never past
    /// `reviewCeilingShare` of the screen. A resumed take keeps it, so its card
    /// stays the review's height.
    let editorHeight: CGFloat
    /// How wide the notice card is: see `HUDMetrics.noticeWidth(message:actionTitle:)`.
    let noticeWidth: CGFloat
    /// The review editor's text size (`ReviewTextSize`). The two largest
    /// steps widen the review card and the resumed take that keeps its width.
    let reviewTextSize: CGFloat
    /// The compact row starts with a control (dictation's Cancel) instead of
    /// the recording dot. The conversation card has none there.
    let leadsWithControl: Bool

    /// The tallest a review card grows to, as a share of the visible height
    /// of the screen it is on.
    static let reviewCeilingShare: CGFloat = 0.6

    @MainActor
    init(state: LiveHUDState) {
        mode = state.mode
        showsLiveText = state.showsLiveText
        showsChips = state.reviewShowsActions
        hasSalvagedAudio = state.salvagedSampleCount > 0
        salvagedSeconds = Double(state.salvagedSampleCount) / AudioConfig.targetSampleRate
        hasBanner = switch state.mode {
        case .reviewing, .resumeRecording: state.reviewBanner != nil
        case .failed: true
        case .preparing, .recording, .transcribing, .discarded: false
        }
        resumedSession = state.resumedSession
        size = state.hudSize
        editorHeight = Self.editorHeight(
            textHeight: state.reviewTextHeight,
            cardCeiling: state.reviewCardCeiling,
            showsChips: state.reviewShowsActions
        )
        noticeWidth = state.mode == .discarded ? state.noticeWidth : HUDMetrics.noticeWidth
        reviewTextSize = state.reviewTextSize
        leadsWithControl = true
    }

    /// The editor's height for text that needs `textHeight` to show without
    /// scrolling, on a card that may be at most `cardCeiling` tall.
    ///
    /// `HUDMetrics.editorHeight` stays reachable on any screen, as it was
    /// when it was the editor's only height; past it the ceiling decides.
    static func editorHeight(textHeight: CGFloat, cardCeiling: CGFloat, showsChips: Bool) -> CGFloat {
        let ceiling = max(HUDMetrics.editorHeight, cardCeiling - reviewChrome(showsChips: showsChips))
        return min(max(textHeight, editorFloor(showsChips: showsChips)), ceiling).rounded(.up)
    }

    /// The shortest the editor gets: `HUDMetrics.editorMinHeight`, or taller
    /// where Resume needs it to be.
    ///
    /// Resume swaps the editor (and the chip row, when there is one) for the
    /// transcript plus the inline meter row, at the review card's exact
    /// height, so the text does not move. That only holds while the review
    /// card leaves the transcript its two lines once the meter row is in.
    /// With the chip row there is room to spare; without it the editor has
    /// to make up the meter row's height itself.
    static func editorFloor(showsChips: Bool) -> CGFloat {
        let resumeNeeds = HUDMetrics.resumeTextHeight + HUDMetrics.inlineMeterHeight + HUDMetrics.gap
        let chipRow = showsChips ? HUDMetrics.chipRowHeight + HUDMetrics.gap : 0
        return max(HUDMetrics.editorMinHeight, resumeNeeds - chipRow)
    }

    /// Everything on the review card but the editor and a banner: insets,
    /// gaps, the chip row when it shows and the control row. The banner stays
    /// out on purpose, as it always has: Resume clears it, and the resumed
    /// take's card is this height, so the card sheds exactly the banner and
    /// the text under it stays where it was.
    static func reviewChrome(showsChips: Bool) -> CGFloat {
        (showsChips ? HUDMetrics.reviewChipsMinHeight : HUDMetrics.reviewMinHeight) - HUDMetrics.editorHeight
    }

    /// A fresh take's recording card at `size` with nothing else on it — the
    /// Settings previews, which must lay out exactly as the live card does,
    /// and the conversation card, which is this card in both of its phases.
    /// `leadsWithControl` for the dictation card, whose row starts with Cancel.
    init(recordingAt size: HUDSize, leadsWithControl: Bool = false) {
        mode = .recording
        showsLiveText = false
        showsChips = false
        hasBanner = false
        resumedSession = false
        hasSalvagedAudio = false
        salvagedSeconds = 0
        self.size = size
        editorHeight = HUDMetrics.editorHeight
        noticeWidth = HUDMetrics.noticeWidth
        reviewTextSize = ReviewTextSize.standard
        self.leadsWithControl = leadsWithControl
    }

    // MARK: Compact row

    /// The single row Small and Medium draw in place of the whole stack, or nil
    /// for a stacked card. Only a fresh take's preparing, recording and
    /// transcribing cards are ever a row. Review, failure, a resumed take and
    /// the discard notice need their full card at every size — there is no
    /// editing a transcript in a pill.
    var compactRow: HUDCompactMetrics? {
        switch mode {
        case .preparing, .recording: break
        case .transcribing: if resumedSession { return nil }
        case .resumeRecording, .reviewing, .failed, .discarded: return nil
        }
        switch size {
        case .small: return HUDMetrics.pill
        case .medium: return HUDMetrics.bar
        case .large: return nil
        }
    }

    private var isCompactRow: Bool { compactRow != nil }

    // MARK: Sections

    /// A resumed take, from the moment Resume is pressed until review comes
    /// back: it records, then it transcribes. Both phases show the same three
    /// sections in the same slots, which is the whole point — the transcript
    /// never blanks, and the meter freezes exactly where it was live.
    ///
    /// Transcribing used to drop to the full-height meter and the control row
    /// alone, 120pt of content in the 278pt card resume holds for continuity.
    /// Nothing could absorb the other 158pt, so the two survivors floated in
    /// the middle of an otherwise empty card with the transcript nowhere in
    /// sight — even though `showTranscribing` never clears it.
    private var isResumedTake: Bool {
        mode == .resumeRecording || (mode == .transcribing && resumedSession)
    }

    /// The full-height meter. Present in recording AND transcribing — the bars
    /// freeze and desaturate in place instead of being replaced by dots. A
    /// resumed take freezes its inline meter instead, in the same slot.
    var showsMeter: Bool {
        if isCompactRow { return false }
        switch mode {
        case .recording: return true
        case .transcribing: return !resumedSession
        case .preparing, .resumeRecording, .reviewing, .failed, .discarded: return false
        }
    }

    /// Model name, phase line and progress bar, while the model is fetched or
    /// loaded. Absorbs the card's slack (see `preparingHeight`) so the control
    /// row still sits on the bottom edge exactly where recording puts it.
    var showsPreparing: Bool {
        mode == .preparing && !isCompactRow
    }

    /// Never on a compact row, streaming engine or not: three lines of text
    /// are what the Large card is for.
    var showsStreamText: Bool {
        mode == .recording && showsLiveText && !isCompactRow
    }

    var showsResumeTranscript: Bool {
        isResumedTake
    }

    /// The 26pt meter row (dot · meter · clock) under a resumed take.
    var showsInlineMeter: Bool {
        isResumedTake
    }

    var showsEditor: Bool {
        mode == .reviewing
    }

    /// One line on the failure card, filled either by the empty state or by
    /// what the take managed to keep — `hasSalvagedAudio` picks which. The
    /// same height either way.
    var showsEmptyState: Bool {
        mode == .failed
    }

    var showsChipRow: Bool {
        mode == .reviewing && showsChips
    }

    // MARK: Size

    var isWide: Bool {
        switch mode {
        case .reviewing, .failed, .resumeRecording: return true
        // A resumed take's transcribing phase keeps the review width so the
        // morph never snaps back to compact mid-session.
        case .transcribing: return resumedSession
        // Preparing is compact because it only ever precedes a compact
        // recording card: a take resumed out of review keeps the review card on
        // screen instead of showing this one (see `beginPreparingPhase`).
        case .preparing, .recording, .discarded: return false
        }
    }

    var width: CGFloat {
        if let compactRow { return compactRow.cardSize.width }
        if mode == .discarded { return noticeWidth }
        guard isWide else { return HUDMetrics.compactWidth }
        // The failure card has no transcript to read, so it never widens.
        return mode == .failed
            ? HUDMetrics.wideWidth
            : ReviewTextSize.cardWidth(for: reviewTextSize, regular: HUDMetrics.wideWidth)
    }

    var minHeight: CGFloat {
        // Exact rather than a minimum: the row is one control tall plus its
        // insets, which is the card height by construction.
        if let compactRow { return compactRow.cardSize.height }
        switch mode {
        // Same height as the recording card it hands over to, so the morph into
        // recording moves nothing but the content.
        case .preparing:
            return HUDMetrics.recordingMinHeight
        case .recording:
            return showsLiveText ? HUDMetrics.recordingLiveMinHeight : HUDMetrics.recordingMinHeight
        case .transcribing:
            if resumedSession { return reviewHeight }
            return showsLiveText ? HUDMetrics.recordingLiveMinHeight : HUDMetrics.recordingMinHeight
        // A resumed take keeps the review session's exact height so the
        // transcript underneath it does not shift by a pixel.
        case .resumeRecording, .reviewing:
            return reviewHeight
        // The warning, the line under it and the buttons, and nothing to hold
        // open around them: a warning that wraps makes the card taller.
        case .failed:
            return 0
        // Just the control row: the notice is as small as a card gets.
        case .discarded:
            return 0
        }
    }

    private var reviewHeight: CGFloat {
        Self.reviewChrome(showsChips: showsChips) + editorHeight
    }

    /// The card's corner radius: half its height for a compact row, which is a
    /// capsule, and `Radius.hud` for everything else. The clip, the glass, the
    /// shadow, the drag shape and the concentric `plateRadius` all read this
    /// one value, so a pill morphing into the review card turns its corners on
    /// the same spring as its size.
    var cornerRadius: CGFloat {
        compactRow?.cornerRadius ?? Radius.hud
    }

    /// Padding between the card's edge and its sections: the uniform
    /// `HUDMetrics.inset` on a stacked card, the row's own on a compact one.
    var contentInsets: EdgeInsets {
        if let compactRow { return compactRow.contentInsets(leadsWithControl: leadsWithControl) }
        let inset = HUDMetrics.inset
        return EdgeInsets(top: inset, leading: inset, bottom: inset, trailing: inset)
    }

    private var verticalInsets: CGFloat {
        contentInsets.top + contentInsets.bottom
    }

    /// The heights of the sections this mode stacks, top to bottom.
    private var sectionHeights: [CGFloat] {
        var rows = fixedSectionHeights
        if showsPreparing { rows.insert(preparingHeight, at: rows.count - 1) }
        if showsResumeTranscript { rows.insert(resumeTranscriptHeight, at: hasBanner ? 1 : 0) }
        return rows
    }

    /// Every section whose height is a constant — that is, all of them except
    /// the one that absorbs the card's slack.
    private var fixedSectionHeights: [CGFloat] {
        var rows: [CGFloat] = []
        if hasBanner { rows.append(HUDMetrics.bannerHeight) }
        if showsMeter { rows.append(HUDMetrics.meterHeight) }
        if showsStreamText { rows.append(HUDMetrics.streamTextHeight) }
        if showsInlineMeter { rows.append(HUDMetrics.inlineMeterHeight) }
        if showsEditor { rows.append(editorHeight) }
        if showsChipRow { rows.append(HUDMetrics.chipRowHeight) }
        if showsEmptyState { rows.append(HUDMetrics.emptyStateHeight) }
        // The control row, or the compact row that stands in its slot at the
        // same height.
        rows.append(HUDMetrics.controlRowHeight)
        return rows
    }

    /// What is left of `minHeight` for the one section that absorbs this card's
    /// slack, never less than its `natural` height.
    ///
    /// A card whose sections are shorter than its minimum height has to give
    /// that difference to SOMETHING. Left alone, `.frame(minHeight:)` centres
    /// the stack and hands half to the top inset and half to the bottom one,
    /// which lifts the control row off the card's bottom edge — the one thing
    /// that is identical in every mode.
    private func absorbedHeight(natural: CGFloat) -> CGFloat {
        let fixed = fixedSectionHeights
        let used = fixed.reduce(0, +)
            + HUDMetrics.gap * CGFloat(fixed.count)
            + verticalInsets
        return max(natural, minHeight - used)
    }

    /// The preparing card's three lines are shorter than the recording height it
    /// holds, and the control row must stay welded to the bottom edge, so this
    /// block takes the difference.
    var preparingHeight: CGFloat {
        absorbedHeight(natural: HUDMetrics.preparingHeight)
    }

    /// The resumed take's transcript takes the difference for the same reason,
    /// and it is the section that should: resume holds the REVIEW card's height
    /// so the transcript does not move when Resume is pressed, but it shows one
    /// section fewer than review did (no chip row, 42pt with its gap). Growing
    /// the transcript into exactly that space is what makes the promise true —
    /// centred slack put 28pt of dead air at each end and dropped the text 28pt
    /// the moment recording resumed.
    var resumeTranscriptHeight: CGFloat {
        absorbedHeight(natural: HUDMetrics.resumeTextHeight)
    }


    /// What the card will measure once SwiftUI lays it out.
    ///
    /// Exact for every fixed-height section, which is all of them — the panel
    /// can therefore start its frame animation in the same runloop turn as the
    /// card's spring instead of a frame later. `HUDPanelPlacement.cardSizeChanged`
    /// corrects the rare case where content grew past the estimate (a failure
    /// message that wraps to two lines). A compact row is one 28pt row inside
    /// its control insets, so its estimate is its `cardSize` exactly.
    var estimatedCardSize: CGSize {
        let rows = sectionHeights
        let content = rows.reduce(0, +)
            + HUDMetrics.gap * CGFloat(max(0, rows.count - 1))
            + verticalInsets
        return CGSize(width: width, height: max(minHeight, content))
    }
}

extension View {
    /// The card's height is its content's, never the panel's: the panel is
    /// sized FROM this, so it must not be sized BY it. Fixed outside the
    /// minimum, not inside it: a minimum frame that is offered less than its
    /// content takes the offer, and the panel's old height would then cut the
    /// card when a warning appears on it.
    func hudCardHeight(minimum: CGFloat) -> some View {
        frame(minHeight: minimum)
            .fixedSize(horizontal: false, vertical: true)
    }
}
