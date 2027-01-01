import AppKit
import Foundation
import SwiftUI

// Compiled with DesignSystem/Tokens.swift and UI/HUDLayout.swift. The stand-ins
// below are the few app types HUDLayout reads, cut down to what it reads.

nonisolated enum LiveHUDMode: Sendable, Equatable {
    case preparing, recording, resumeRecording, transcribing, reviewing, failed, discarded
}

nonisolated enum HUDSize: String, Sendable {
    case small, medium, large
}

nonisolated enum AudioConfig {
    static let targetSampleRate: Double = 16_000
}

nonisolated enum UndoCountdownRing {
    static let diameter: CGFloat = 12
}

@MainActor
final class LiveHUDState {
    var mode: LiveHUDMode = .reviewing
    var showsLiveText = false
    var reviewShowsActions = true
    var salvagedSampleCount = 0
    var reviewBanner: String?
    var resumedSession = false
    var hudSize: HUDSize = .large
    var reviewTextHeight: CGFloat = 0
    var reviewCardCeiling: CGFloat = 600
    var noticeWidth: CGFloat = HUDMetrics.noticeWidth
    var reviewTextSize: CGFloat = ReviewTextSize.standard
}

struct HUDLayoutHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw HUDLayoutHarnessFailure(description: message)
    }
}

/// `ReviewEditorSizing.naturalHeight` for `lines` lines of the 15pt editor
/// font: the lines, the 12pt inset above and below, and 2pt of slack.
private func naturalHeight(lines: Int) -> CGFloat {
    let font = NSFont.systemFont(ofSize: 15)
    let line = (font.ascender - font.descender + font.leading).rounded(.up)
    return (CGFloat(lines) * line + 12 * 2 + 2).rounded(.up)
}

@main
struct HUDLayoutHarness {
    @MainActor
    static func main() throws {
        try aShortTakeGetsAShortEditor()
        try aLongTakeGrowsToTheCeilingAndNoFurther()
        try theOldHeightStaysReachableOnAShortScreen()
        try resumeNeverMovesTheTranscript()
        try theFailureCardIsAsTallAsItsContent()
        try largeReviewTextWidensTheCard()
        try aCompactRowIsTheSumOfItsParts()
        try aSqueezedMeterDropsBars()
        try theCardIsNeverCutToThePanel()
        print("HUDLayoutHarness: all checks passed")
    }

    @MainActor
    private static func layout(
        _ mode: LiveHUDMode,
        lines: Int,
        chips: Bool,
        banner: Bool = false,
        ceiling: CGFloat = 600,
        textSize: CGFloat = ReviewTextSize.standard
    ) -> HUDLayout {
        let state = LiveHUDState()
        state.reviewTextSize = textSize
        state.mode = mode
        state.reviewShowsActions = chips
        state.reviewBanner = banner ? "Resume heard nothing." : nil
        state.resumedSession = mode == .resumeRecording || mode == .transcribing
        state.reviewTextHeight = lines == 0 ? 0 : naturalHeight(lines: lines)
        state.reviewCardCeiling = ceiling
        return HUDLayout(state: state)
    }

    @MainActor
    private static func aShortTakeGetsAShortEditor() throws {
        for chips in [true, false] {
            let floor = HUDLayout.editorFloor(showsChips: chips)
            let oneLine = layout(.reviewing, lines: 1, chips: chips)
            try expect(oneLine.editorHeight == floor, "one line, chips \(chips): editor \(oneLine.editorHeight), expected the floor \(floor)")
            try expect(oneLine.editorHeight < HUDMetrics.editorHeight, "one line, chips \(chips): editor is not shorter than the old \(HUDMetrics.editorHeight)")
            try expect(naturalHeight(lines: 2) <= floor, "chips \(chips): two lines (\(naturalHeight(lines: 2))) don't fit the floor \(floor)")
            let empty = layout(.reviewing, lines: 0, chips: chips)
            try expect(empty.editorHeight == floor, "empty, chips \(chips): editor \(empty.editorHeight), expected the floor")
            let fourLines = layout(.reviewing, lines: 4, chips: chips)
            try expect(fourLines.editorHeight == max(floor, naturalHeight(lines: 4)), "four lines, chips \(chips): editor \(fourLines.editorHeight)")
            let card = fourLines.estimatedCardSize.height
            try expect(card == HUDLayout.reviewChrome(showsChips: chips) + fourLines.editorHeight, "four lines, chips \(chips): card \(card) is not chrome + editor")
        }
        try expect(HUDLayout.editorFloor(showsChips: true) == HUDMetrics.editorMinHeight, "with chips the floor should be the two-line minimum")
    }

    /// ⌘+ past 17pt widens the review card, and the resumed take keeps that
    /// width so Resume reflows nothing. The failure card has no transcript
    /// and stays as it was; Small and Medium rows are never wide.
    @MainActor
    private static func largeReviewTextWidensTheCard() throws {
        try expect(layout(.reviewing, lines: 2, chips: true).width == HUDMetrics.wideWidth, "15pt review card is the regular width")
        try expect(layout(.reviewing, lines: 2, chips: true, textSize: 17).width == HUDMetrics.wideWidth, "17pt review card is the regular width")
        for mode in [LiveHUDMode.reviewing, .resumeRecording, .transcribing] {
            let wide = layout(mode, lines: 2, chips: true, textSize: 21)
            try expect(wide.width == ReviewTextSize.wideCardWidth, "\(mode) at 21pt is \(wide.width) wide, expected \(ReviewTextSize.wideCardWidth)")
            try expect(wide.estimatedCardSize.width == wide.width, "\(mode) at 21pt: the panel estimate's width follows")
        }
        try expect(layout(.failed, lines: 0, chips: true, textSize: 21).width == HUDMetrics.wideWidth, "the failure card never widens")
        try expect(layout(.recording, lines: 0, chips: false, textSize: 21).width == HUDMetrics.compactWidth, "a fresh recording card ignores the review size")
    }

    @MainActor
    private static func aLongTakeGrowsToTheCeilingAndNoFurther() throws {
        let ceiling: CGFloat = 520
        let long = layout(.reviewing, lines: 60, chips: true, ceiling: ceiling)
        try expect(long.estimatedCardSize.height == ceiling, "a long take's card is \(long.estimatedCardSize.height), expected the ceiling \(ceiling)")
    }

    @MainActor
    private static func theOldHeightStaysReachableOnAShortScreen() throws {
        let tiny = layout(.reviewing, lines: 60, chips: true, ceiling: 0)
        try expect(tiny.editorHeight == HUDMetrics.editorHeight, "with no ceiling the editor is \(tiny.editorHeight), expected \(HUDMetrics.editorHeight)")
    }

    /// The card's anchor is its bottom edge, so "the text does not move"
    /// means the text's top stays the same distance above that edge. Resume
    /// clears the review banner (`showResumeRecording`), so the resumed take
    /// never has one; the review card may.
    @MainActor
    private static func resumeNeverMovesTheTranscript() throws {
        let inset = HUDMetrics.inset
        let bannerRow = HUDMetrics.bannerHeight + HUDMetrics.gap
        for chips in [true, false] {
            for banner in [false, true] {
                for lines in [0, 1, 2, 3, 5, 9, 30, 80] {
                    let label = "chips \(chips), banner \(banner), \(lines) lines"
                    let review = layout(.reviewing, lines: lines, chips: chips, banner: banner)
                    let reviewTextTop = review.estimatedCardSize.height - inset - (banner ? bannerRow : 0)
                    for mode in [LiveHUDMode.resumeRecording, .transcribing] {
                        let resumed = layout(mode, lines: lines, chips: chips)
                        let resumedTextTop = resumed.estimatedCardSize.height - inset
                        try expect(
                            resumedTextTop == reviewTextTop,
                            "\(label), \(mode): the text's top moves from \(reviewTextTop) to \(resumedTextTop) above the bottom edge"
                        )
                        if mode == .resumeRecording {
                            try expect(
                                resumed.resumeTranscriptHeight >= HUDMetrics.resumeTextHeight,
                                "\(label): resumed transcript gets \(resumed.resumeTranscriptHeight), under its two lines"
                            )
                        }
                    }
                }
            }
        }
    }

    /// Dictation's row has a control at each end, so both ends sit at the
    /// inset that is concentric with the capsule. The conversation row starts
    /// with the dot and keeps its wider lead-in.
    @MainActor
    private static func aCompactRowIsTheSumOfItsParts() throws {
        for (size, metrics, inset, dotInset) in [
            (HUDSize.small, HUDMetrics.pill, CGFloat(6), CGFloat(12)),
            (.medium, HUDMetrics.bar, 10, 16),
        ] {
            for mode in [LiveHUDMode.preparing, .recording, .transcribing] {
                let state = LiveHUDState()
                state.mode = mode
                state.hudSize = size
                state.reviewShowsActions = false
                let dictation = HUDLayout(state: state)
                let insets = dictation.contentInsets
                try expect(insets.leading == inset && insets.trailing == inset, "\(size), \(mode): ends at \(insets.leading) and \(insets.trailing), expected \(inset)")
                try expect(insets.top == inset && insets.bottom == inset, "\(size), \(mode): the inset is the same all round")
                try expect(dictation.estimatedCardSize == metrics.cardSize, "\(size), \(mode): the card is \(dictation.estimatedCardSize)")
                try expect(insets.top + HUDMetrics.controlRowHeight + insets.bottom == metrics.cardSize.height, "\(size), \(mode): insets and one control make the height")
            }
            try expect(metrics.controlRadius == HUDMetrics.controlRowHeight / 2, "\(size): the controls are round-ended")
            try expect(HUDLayout(recordingAt: size, leadsWithControl: true).contentInsets.leading == inset, "\(size): the Settings preview matches the live card")
            let conversation = HUDLayout(recordingAt: size)
            try expect(conversation.contentInsets.leading == dotInset, "\(size): the conversation row's dot moved to \(conversation.contentInsets.leading)")
            try expect(conversation.contentInsets.trailing == inset, "\(size): the conversation row's trailing end")
            try expect(conversation.estimatedCardSize == metrics.cardSize, "\(size): the conversation card's size")
        }
        let large = HUDLayout(recordingAt: .large, leadsWithControl: true)
        try expect(large.contentInsets.leading == HUDMetrics.inset, "Large keeps its uniform inset")
    }

    @MainActor
    private static func theFailureCardIsAsTallAsItsContent() throws {
        let content = HUDMetrics.inset * 2 + HUDMetrics.bannerHeight + HUDMetrics.emptyStateHeight
            + HUDMetrics.controlRowHeight + HUDMetrics.gap * 2
        try expect(content == 130, "warning, line and buttons come to \(content), expected 130")
        for chips in [true, false] {
            // A review the failure card replaces leaves its long text behind.
            for lines in [0, 30] {
                let failed = layout(.failed, lines: lines, chips: chips)
                let height = failed.estimatedCardSize.height
                try expect(height == content, "failure card, chips \(chips), \(lines) lines: \(height), expected \(content)")
                try expect(failed.minHeight <= content, "failure card, chips \(chips), \(lines) lines: a minimum of \(failed.minHeight) holds it open")
            }
        }
    }

    /// A warning appears on a card that is already up: the panel still has the
    /// height from before, and the card has to lay out past it for the panel
    /// to follow.
    @MainActor
    private static func theCardIsNeverCutToThePanel() throws {
        let panel: CGFloat = 170
        for (content, minimum, expected) in [
            (CGFloat(216), CGFloat(170), CGFloat(216)),
            (228, 170, 228),
            (130, 0, 130),
            (150, 0, 150),
            (190, 0, 190),
            (100, 170, 170),
            (100, 212, 212),
        ] {
            let card = laidOutHeight(content: content, minimum: minimum, panel: panel)
            try expect(card == expected, "content \(content), minimum \(minimum), on a panel \(panel) tall: the card is \(card.map { "\($0)" } ?? "not laid out"), expected \(expected)")
        }
    }

    /// The height a card takes inside a panel that is `panel` tall.
    @MainActor
    private static func laidOutHeight(content: CGFloat, minimum: CGFloat, panel: CGFloat) -> CGFloat? {
        final class Measured { var height: CGFloat? }
        let measured = Measured()
        let host = NSHostingView(
            rootView: Color.clear
                .frame(height: content)
                .hudCardHeight(minimum: minimum)
                .background {
                    GeometryReader { card in
                        let _ = measured.height = card.size.height
                        Color.clear
                    }
                }
        )
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 420, height: panel)
        host.layoutSubtreeIfNeeded()
        return measured.height
    }

    /// A meter that gives its room to "No video" loses bars, not their width,
    /// and is never empty.
    @MainActor
    private static func aSqueezedMeterDropsBars() throws {
        for (size, metrics) in [(HUDSize.small, HUDMetrics.pill), (.medium, HUDMetrics.bar)] {
            try expect(metrics.meterBars(fitting: 0) == 1, "\(size): one bar at least")
            try expect(metrics.meterBars(fitting: 1000) == metrics.meterBars, "\(size): never more than its own")
            for width in stride(from: CGFloat(4), through: 60, by: 1) {
                let bars = metrics.meterBars(fitting: width)
                guard bars > 1 else { continue }
                let bar = (width - CGFloat(bars - 1) * metrics.meterSpacing) / CGFloat(bars)
                try expect(bar >= metrics.meterSpacing, "\(size), \(width) wide: \(bars) bars of \(bar)")
            }
        }
    }
}
