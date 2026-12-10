import Foundation

// Compiled with UI/ReviewTextSize.swift and Dictation/ReviewResumeShortcut.swift.

struct ReviewTextSizeHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ReviewTextSizeHarnessFailure(description: message)
    }
}

private func zoom(
    command: Bool = true,
    option: Bool = false,
    control: Bool = false,
    _ plain: String?,
    _ commandLayer: String? = nil
) -> ReviewZoomShortcut.Step? {
    ReviewZoomShortcut.step(
        command: command,
        option: option,
        control: control,
        charactersIgnoringModifiers: plain,
        commandLayerCharacters: commandLayer ?? plain
    )
}

@main
struct ReviewTextSizeHarness {
    static func main() throws {
        try theKeysMatchLikeSafari()
        try theSizeStepsAndStops()
        try onlyTheLargestStepsWidenTheCard()
        try theChoiceIsRemembered()
        print("ReviewTextSizeHarness: all checks passed")
    }

    private static func theKeysMatchLikeSafari() throws {
        try expect(zoom("=") == .larger, "⌘= (⌘+ without Shift) is larger")
        try expect(zoom("+") == .larger, "⇧⌘= reports + and is larger; so does the keypad's +")
        try expect(zoom("-") == .smaller, "⌘− is smaller")
        try expect(zoom("0") == .actualSize, "⌘0 is the standard size")
        // German: + has its own key, and the ⌘ layer reports it.
        try expect(zoom("ü", "+") == .larger, "a layout whose ⌘ layer has + matches through it")
        try expect(zoom(command: false, "=") == nil, "a bare = types")
        try expect(zoom(option: true, "-") == nil, "⌥⌘− is not a zoom key")
        try expect(zoom(control: true, "0") == nil, "⌃⌘0 is not a zoom key")
        try expect(zoom("r") == nil, "⌘R is Resume, not zoom")
        try expect(zoom(nil, nil) == nil, "no characters, no step")
    }

    private static func theSizeStepsAndStops() throws {
        try expect(ReviewTextSize.standard == 15, "the editor's size is 15pt until it is changed")
        try expect(ReviewTextSize.applying(.larger, to: 15) == 17, "15 → 17")
        try expect(ReviewTextSize.applying(.smaller, to: 15) == 13, "15 → 13")
        try expect(ReviewTextSize.applying(.larger, to: 21) == 21, "21 is the largest")
        try expect(ReviewTextSize.applying(.smaller, to: 13) == 13, "13 is the smallest")
        try expect(ReviewTextSize.applying(.actualSize, to: 21) == 15, "⌘0 goes back to 15")
        try expect(ReviewTextSize.clamped(16.2) == 17, "a stored size between steps snaps to the nearest")
        try expect(ReviewTextSize.clamped(40) == 21, "a stored size past the end snaps to the end")
        try expect(ReviewTextSize.clamped(.nan) == 15, "a broken stored size is the standard one")
        try expect(ReviewTextSize.percent(15) == 100, "15pt is 100%")
        try expect(ReviewTextSize.percent(21) == 140, "21pt is 140%")
        try expect(ReviewTextSize.lineHeight(for: 15) == 21, "the transcript register's 21pt line at 15pt")
    }

    private static func onlyTheLargestStepsWidenTheCard() throws {
        for size: CGFloat in [13, 15, 17] {
            try expect(ReviewTextSize.cardWidth(for: size, regular: 600) == 600, "\(size)pt keeps the 600pt card")
        }
        for size: CGFloat in [19, 21] {
            try expect(ReviewTextSize.cardWidth(for: size, regular: 600) == 720, "\(size)pt widens the card to 720pt")
        }
        try expect(ReviewTextSize.cardWidth(for: 21, regular: 800) == 800, "never narrower than the regular card")
    }

    private static func theChoiceIsRemembered() throws {
        let suite = "ReviewTextSizeHarness.\(ProcessInfo.processInfo.processIdentifier)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            throw ReviewTextSizeHarnessFailure(description: "no scratch defaults")
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        try expect(ReviewTextSize.load(from: defaults) == 15, "nothing stored reads as 15")
        ReviewTextSize.save(19, to: defaults)
        try expect(ReviewTextSize.load(from: defaults) == 19, "19 is remembered")
        ReviewTextSize.save(15, to: defaults)
        try expect(defaults.object(forKey: ReviewTextSize.defaultsKey) == nil, "the standard size clears the key")
    }
}
