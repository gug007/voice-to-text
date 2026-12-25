import AppKit
import SwiftUI

// MARK: - Fitting

/// Which action chips fit the review card's width, decided from widths alone.
/// The row never scrolls: chips that fit keep their order, and the rest go
/// behind one trailing "3 more" chip.
nonisolated enum HUDActionChipFit {
    struct Result: Equatable {
        /// The visible chips' widths, first to last.
        let widths: [CGFloat]
        /// Actions left for the "more" chip's menu; 0 draws no such chip.
        let hiddenCount: Int
        /// The one visible chip is narrower than its own content.
        var isTruncated = false
    }

    /// - Parameter moreWidth: the "more" chip's width when it stands for that
    ///   many actions. Its own label grows with the number, so every candidate
    ///   is tried against the chip it would leave behind.
    static func fit(
        chipWidths: [CGFloat],
        spacing: CGFloat,
        available: CGFloat,
        moreWidth: (Int) -> CGFloat
    ) -> Result {
        guard let first = chipWidths.first else { return Result(widths: [], hiddenCount: 0) }
        let count = chipWidths.count
        if chipWidths.reduce(0, +) + spacing * CGFloat(count - 1) <= available {
            return Result(widths: chipWidths, hiddenCount: 0)
        }
        for visible in stride(from: count - 1, through: 1, by: -1) {
            let shown = Array(chipWidths.prefix(visible))
            let used = shown.reduce(0, +) + spacing * CGFloat(visible)
            if used + moreWidth(count - visible) <= available {
                return Result(widths: shown, hiddenCount: count - visible)
            }
        }
        // Not even the first fits whole: it gives way, never the way to the rest.
        let more = count > 1 ? spacing + moreWidth(count - 1) : 0
        return Result(widths: [min(first, max(0, available - more))], hiddenCount: count - 1, isTruncated: true)
    }
}

/// The chips' widths as `HUDActionChip` and `HUDMoreActionsChip` lay them out,
/// measured from their text so the row is right on its first frame. The
/// harness compares them with the real views.
nonisolated enum HUDActionChipMetrics {
    static let spacing = Space.s3
    static let itemSpacing = Space.s3
    static let padding = Space.s5
    static let stopGlyphSize: CGFloat = 8
    /// Holds the "more" chip's chevron or its spinner, so it doesn't change
    /// width when a hidden action starts.
    static let moreGlyphSlot: CGFloat = 10

    /// Wide enough for the chip at rest and running, when its hint gives way
    /// to the stop glyph: starting an action must not reshuffle the row.
    static func chipWidth(title: String, hint: String?) -> CGFloat {
        let hintWidth = hint.map {
            width($0, font: .monospacedSystemFont(ofSize: 10, weight: .semibold))
        } ?? 0
        return padding * 2 + titleWidth(title) + itemSpacing + max(hintWidth, stopGlyphSize + 2)
    }

    static func moreWidth(count: Int) -> CGFloat {
        padding * 2 + titleWidth(moreTitle(count: count)) + itemSpacing + moreGlyphSlot
    }

    static func moreTitle(count: Int) -> String { "\(count) more" }

    /// `Typo.captionMedium`, which both chips set their titles in.
    private static func titleWidth(_ text: String) -> CGFloat {
        width(text, font: .systemFont(ofSize: 11, weight: .medium), kern: Typo.Style.captionMedium.tracking)
    }

    private static func width(_ text: String, font: NSFont, kern: CGFloat = 0) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font, .kern: kern]).width.rounded(.up)
    }
}

// MARK: - Row

/// Chips between the review editor and the control row. Clicking one (or
/// ⌘1–⌘9, which the review's key monitor handles for every action, in the menu
/// or not) sends the transcript through the action's transform; the running
/// chip shimmers and the rest disable until the request settles.
struct HUDActionChipRow: View {
    let actions: [DictationAction]
    let runningActionId: UUID?
    /// The row's width inside the card.
    let width: CGFloat
    /// The action, and whether the control offered to stop it rather than run it.
    let onPick: (_ action: DictationAction, _ stops: Bool) -> Void

    var body: some View {
        let fit = HUDActionChipFit.fit(
            chipWidths: actions.indices.map {
                HUDActionChipMetrics.chipWidth(title: actions[$0].name, hint: Self.hint(at: $0))
            },
            spacing: HUDActionChipMetrics.spacing,
            available: width,
            moreWidth: HUDActionChipMetrics.moreWidth
        )
        let visible = fit.widths.count
        HStack(spacing: HUDActionChipMetrics.spacing) {
            ForEach(Array(actions.prefix(visible).enumerated()), id: \.element.id) { index, action in
                chip(action, at: index, truncatedWidth: fit.isTruncated ? fit.widths[index] : nil)
            }
            if fit.hiddenCount > 0 {
                HUDMoreActionsChip(
                    actions: Array(actions.dropFirst(visible)),
                    firstIndex: visible,
                    runningActionId: runningActionId,
                    onPick: onPick
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func chip(_ action: DictationAction, at index: Int, truncatedWidth: CGFloat?) -> some View {
        let isRunning = runningActionId == action.id
        let chip = HUDActionChip(
            title: action.name,
            hint: Self.hint(at: index),
            isRunning: isRunning,
            isDisabled: runningActionId != nil && !isRunning,
            isTruncated: truncatedWidth != nil
        ) { onPick(action, isRunning) }
        if let truncatedWidth {
            chip.frame(width: truncatedWidth, alignment: .leading)
        } else {
            chip.fixedSize()
        }
    }

    static func hint(at index: Int) -> String? {
        index < 9 ? "⌘\(index + 1)" : nil
    }
}

// MARK: - Chips

/// An action chip. Same shape, same states, same radius as `HUDButton` — the
/// only difference is the caption register and the shimmer while it runs.
///
/// The running chip stays clickable and is the action's Stop: it trades its
/// shortcut hint for a stop glyph, and the click reaches the same `action`,
/// which the controller reads as "stop" for the action already running. A
/// long prompt can take minutes, and Esc alone was not a control anyone could
/// see.
struct HUDActionChip: View {
    let title: String
    let hint: String?
    let isRunning: Bool
    let isDisabled: Bool
    /// The title is cut, so the tooltip spells it out.
    var isTruncated = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: HUDActionChipMetrics.itemSpacing) {
                if isRunning {
                    ShimmerText(title)
                        .typo(.captionMedium)
                    Image(systemName: "stop.fill")
                        .font(.system(size: HUDActionChipMetrics.stopGlyphSize, weight: .semibold))
                        .foregroundStyle(Palette.inkMuted)
                } else {
                    Text(title)
                        .typo(.captionMedium)
                    if let hint {
                        Text(hint)
                            .font(Typo.micro)
                            .monospaced()
                            .foregroundStyle(Palette.inkFaint)
                            .fixedSize()
                    }
                }
            }
            .lineLimit(1)
        }
        .buttonStyle(GlassButtonStyle(role: isRunning ? .primary : .secondary))
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.35 : 1)
        .help(isRunning ? "Stop “\(title)” (esc)" : (isTruncated ? title : ""))
        .accessibilityLabel(isRunning ? "Stop \(title)" : title)
    }
}

/// "3 more": the actions with no room for a chip, in a menu, each with its
/// shortcut. While one of them runs, the chevron turns into a spinner and the
/// menu offers its Stop.
struct HUDMoreActionsChip: View {
    let actions: [DictationAction]
    /// The first hidden action's place in the whole list, which is what ⌘1–⌘9
    /// count by.
    let firstIndex: Int
    let runningActionId: UUID?
    let onPick: (_ action: DictationAction, _ stops: Bool) -> Void

    var body: some View {
        let running = actions.first { $0.id == runningActionId }
        // One of the visible chips is running, so nothing in here could be picked.
        let isDisabled = runningActionId != nil && running == nil
        Menu {
            ForEach(Array(actions.enumerated()), id: \.element.id) { offset, action in
                item(action, at: firstIndex + offset)
            }
        } label: {
            HStack(spacing: HUDActionChipMetrics.itemSpacing) {
                Text(HUDActionChipMetrics.moreTitle(count: actions.count))
                    .typo(.captionMedium)
                Group {
                    if running != nil {
                        HUDSpinner()
                            .scaleEffect(HUDActionChipMetrics.moreGlyphSlot / HUDSpinner.diameter)
                    } else {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                .frame(width: HUDActionChipMetrics.moreGlyphSlot, height: HUDActionChipMetrics.moreGlyphSlot)
            }
            .lineLimit(1)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(GlassButtonStyle(role: running == nil ? .secondary : .primary))
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.35 : 1)
        .fixedSize()
        .help(running.map { "Running “\($0.name)” (esc stops it)" } ?? "More actions")
        .accessibilityLabel("\(actions.count) more actions")
        .accessibilityValue(running.map { "Running \($0.name)" } ?? "")
    }

    /// The shortcut is there to be read, and to work while the menu is open.
    /// With the menu closed the review's key monitor takes ⌘1–⌘9 before any
    /// view sees them, so an action never runs twice. None on a Stop: a
    /// repeated shortcut doesn't stop an action anywhere else either.
    @ViewBuilder
    private func item(_ action: DictationAction, at index: Int) -> some View {
        let stops = runningActionId == action.id
        Button(stops ? "Stop “\(action.name)”" : action.name) { onPick(action, stops) }
            .keyboardShortcut(stops || index >= 9 ? nil : KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command))
            .disabled(runningActionId != nil && !stops)
    }
}
