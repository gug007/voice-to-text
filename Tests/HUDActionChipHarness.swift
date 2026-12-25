import AppKit
import SwiftUI

// Compiled with the chips and the design-system files they draw with. The two
// stand-ins are the animated views, at their real sizes and nothing more.

struct ShimmerText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text) }
}

struct HUDSpinner: View {
    static let diameter: CGFloat = 14
    var body: some View { Color.clear.frame(width: Self.diameter, height: Self.diameter) }
}

struct HUDActionChipHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw HUDActionChipHarnessFailure(description: message) }
}

@main
struct HUDActionChipHarness {
    @MainActor
    static func main() throws {
        try everythingFitsWithoutAMoreChip()
        try theRestGoBehindOneMoreChip()
        try theMoreChipsOwnWidthCounts()
        try aLongFirstNameGivesWay()
        try nothingToShow()
        try everyWidthKeepsTheRowInside()
        try measuredWidthsMatchTheViews()
        print("HUDActionChipHarness: all checks passed")
    }

    private static func fit(
        _ widths: [CGFloat], available: CGFloat, more: @escaping (Int) -> CGFloat = { _ in 50 }
    ) -> HUDActionChipFit.Result {
        HUDActionChipFit.fit(chipWidths: widths, spacing: 6, available: available, moreWidth: more)
    }

    private static func everythingFitsWithoutAMoreChip() throws {
        let exact = fit([100, 100, 100], available: 312)
        try expect(exact == .init(widths: [100, 100, 100], hiddenCount: 0), "three chips in exactly their width: \(exact)")
        try expect(fit([100], available: 100) == .init(widths: [100], hiddenCount: 0), "one chip needs no more chip")
    }

    private static func theRestGoBehindOneMoreChip() throws {
        // One point short of all three: room for two would be 212 + 50.
        let short = fit([100, 100, 100], available: 311)
        try expect(short == .init(widths: [100, 100], hiddenCount: 1), "a point short hides the last: \(short)")
        let one = fit([100, 100, 100], available: 160)
        try expect(one == .init(widths: [100], hiddenCount: 2), "room for one: \(one)")
        // A long name mid-row ends the row there: order is what ⌘1–⌘9 go by.
        let middle = fit([80, 700, 80], available: 576)
        try expect(middle == .init(widths: [80], hiddenCount: 2), "a long name in the middle: \(middle)")
    }

    private static func theMoreChipsOwnWidthCounts() throws {
        // Two digits make the "more" chip too wide for a second chip.
        let widths = [CGFloat](repeating: 100, count: 12)
        let more: (Int) -> CGFloat = { $0 >= 10 ? 60 : 50 }
        try expect(fit(widths, available: 262, more: more).widths.count == 1, "“10 more” doesn't fit beside two chips")
        try expect(fit(widths, available: 262, more: { _ in 50 }).widths.count == 2, "a narrower “more” does")
    }

    private static func aLongFirstNameGivesWay() throws {
        let long = fit([900, 100, 100], available: 576)
        try expect(long == .init(widths: [520], hiddenCount: 2, isTruncated: true), "a long first name is cut, not the more chip: \(long)")
        let alone = fit([900], available: 576)
        try expect(alone == .init(widths: [576], hiddenCount: 0, isTruncated: true), "a long only name takes the row: \(alone)")
        try expect(fit([100, 100], available: 20).widths == [0], "never a negative width")
    }

    private static func nothingToShow() throws {
        try expect(fit([], available: 576) == .init(widths: [], hiddenCount: 0), "no actions, no chips")
    }

    private static func everyWidthKeepsTheRowInside() throws {
        let widths: [CGFloat] = [96, 74, 88, 133, 61, 210, 45, 99, 120, 77, 150]
        var shownBefore = 0
        for available in stride(from: CGFloat(200), through: 1400, by: 1) {
            let result = fit(widths, available: available, more: HUDActionChipMetrics.moreWidth)
            try expect(result.widths.count + result.hiddenCount == widths.count, "\(available): every action is somewhere")
            var used = result.widths.reduce(0, +) + 6 * CGFloat(result.widths.count - 1)
            if result.hiddenCount > 0 { used += 6 + HUDActionChipMetrics.moreWidth(count: result.hiddenCount) }
            try expect(used <= available, "\(available): the row is \(used) wide")
            try expect(result.widths.count >= shownBefore, "\(available): a wider card never shows fewer chips")
            shownBefore = result.widths.count
        }
        try expect(shownBefore == widths.count, "all of them, once there is room")
    }

    /// The fit works from measured text, so the measure has to agree with what
    /// SwiftUI draws: never under, or the row overruns, and never much over.
    @MainActor
    private static func measuredWidthsMatchTheViews() throws {
        func drawn(_ view: some View) -> CGFloat { NSHostingView(rootView: view.fixedSize()).fittingSize.width }
        let titles = ["Shorter", "Fix grammar", "Translate to Spanish", "Сделать короче", "要約する", "Emoji 🎉 pass", "WWWWWWWW", "iiii"]
        for title in titles {
            for hint in ["⌘1", "⌘9", nil] {
                let measured = HUDActionChipMetrics.chipWidth(title: title, hint: hint)
                let idle = drawn(HUDActionChip(title: title, hint: hint, isRunning: false, isDisabled: false) {})
                let running = drawn(HUDActionChip(title: title, hint: hint, isRunning: true, isDisabled: false) {})
                try expect(idle <= measured && running <= measured, "“\(title)” \(hint ?? "-"): measured \(measured), drawn \(idle), running \(running)")
                try expect(measured - max(idle, running) <= 4, "“\(title)” \(hint ?? "-"): measured \(measured) for \(max(idle, running))")
            }
        }
        for count in [1, 3, 9, 10, 27] {
            let actions = (0..<count).map { DictationAction(name: "Action \($0)", prompt: "") }
            let measured = HUDActionChipMetrics.moreWidth(count: count)
            for running in [nil, actions.first?.id] {
                let width = drawn(HUDMoreActionsChip(actions: actions, firstIndex: 2, runningActionId: running) { _, _ in })
                try expect(width <= measured && measured - width <= 4, "“\(count) more”: measured \(measured), drawn \(width)")
            }
        }
    }
}
