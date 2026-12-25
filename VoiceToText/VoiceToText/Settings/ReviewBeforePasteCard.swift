import SwiftUI

/// Picker for the "review before paste" setting (`ReviewPolicy`), and, while
/// it is on Long takes, a second row for what counts as long. Until
/// `review.mode` is written the mode follows the old `review.beforePaste` Bool.
struct ReviewBeforePasteRow: View {
    @AppStorage(ReviewPolicy.modeKey) private var storedMode: String?
    @AppStorage(ReviewPolicy.legacyKey) private var legacyBeforePaste: Bool = true
    /// Read once and written only here. Not `@AppStorage`: a value set by hand
    /// can be stored as any kind of number.
    @State private var longTakeSeconds = ReviewPolicy.longTakeSeconds(in: .standard)
    @Environment(\.motion) private var motion

    private var mode: Binding<ReviewMode> {
        Binding(
            get: { ReviewPolicy.mode(storedMode: storedMode, legacyBeforePaste: legacyBeforePaste) },
            set: { newValue in
                let values = ReviewPolicy.values(for: newValue)
                // The threshold's row comes and goes with the mode.
                withAnimation(motion.layout) {
                    storedMode = values.mode
                    legacyBeforePaste = values.legacyBeforePaste
                }
            }
        )
    }

    /// Two rows of the group this sits in: `SettingsGroup` draws the hairline
    /// between them.
    var body: some View {
        SettingsRow("Review before pasting", caption: ReviewPolicy.caption(for: mode.wrappedValue)) {
            Picker("Review before pasting", selection: mode) {
                ForEach(ReviewMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .help("Long takes: over \(ReviewPolicy.longTakeTitle(longTakeSeconds)).")
        }
        if mode.wrappedValue == .longTakes {
            SettingsRow("Long means over") {
                MinimalDropdown(
                    selection: longTakeSelection,
                    sections: [DropdownSection(items: ReviewPolicy.longTakeOptions(current: longTakeSeconds).map {
                        DropdownItem(value: $0, title: ReviewPolicy.longTakeTitle($0))
                    })],
                    title: "Long means over",
                    tooltip: "Takes longer than this open in the review card"
                )
            }
        }
    }

    private var longTakeSelection: Binding<TimeInterval> {
        Binding(
            get: { longTakeSeconds },
            set: { seconds in
                guard seconds != longTakeSeconds else { return }
                longTakeSeconds = seconds
                UserDefaults.standard.set(seconds, forKey: ReviewPolicy.longTakeSecondsKey)
            }
        )
    }
}
