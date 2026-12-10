import Foundation

/// The review editor's text size: ⌘+ and ⌘− on the review card step it
/// between 13 and 21pt, ⌘0 puts it back to 15, and the choice is remembered.
///
/// The two largest steps no longer fit a useful line in the 600pt card, so
/// the card widens to `wideCardWidth` for them. The resumed take draws the
/// same text at the same width, so Resume moves nothing at any size.
nonisolated enum ReviewTextSize {
    static let steps: [CGFloat] = [13, 15, 17, 19, 21]
    static let standard: CGFloat = 15
    static let defaultsKey = "reviewTextSize"

    /// From this step up, the review card is `wideCardWidth` wide.
    static let widensAt: CGFloat = 19
    static let wideCardWidth: CGFloat = 720

    /// The nearest step to `size`, so a hand-edited default can't leave the
    /// editor between steps or outside them.
    static func clamped(_ size: CGFloat) -> CGFloat {
        guard size.isFinite else { return standard }
        return steps.min { abs($0 - size) < abs($1 - size) } ?? standard
    }

    /// `size` moved `delta` steps, stopping at either end.
    static func stepped(_ size: CGFloat, by delta: Int) -> CGFloat {
        let current = steps.firstIndex(of: clamped(size)) ?? 1
        let next = min(max(current + delta, 0), steps.count - 1)
        return steps[next]
    }

    /// The size after `step`.
    static func applying(_ step: ReviewZoomShortcut.Step, to size: CGFloat) -> CGFloat {
        switch step {
        case .larger: return stepped(size, by: 1)
        case .smaller: return stepped(size, by: -1)
        case .actualSize: return standard
        }
    }

    /// The review card's width at `size`: the regular wide card, or wider.
    static func cardWidth(for size: CGFloat, regular: CGFloat) -> CGFloat {
        clamped(size) >= widensAt ? max(regular, wideCardWidth) : regular
    }

    /// "133%": the size against the standard 15pt, shown briefly in the
    /// editor's corner after a step.
    static func percent(_ size: CGFloat) -> Int {
        Int((clamped(size) / standard * 100).rounded())
    }

    /// The transcript register's 21pt line at 15pt, kept in proportion.
    static func lineHeight(for size: CGFloat) -> CGFloat {
        (clamped(size) * 1.4).rounded()
    }

    static func load(from defaults: UserDefaults = .standard) -> CGFloat {
        let stored = defaults.double(forKey: defaultsKey)
        return stored > 0 ? clamped(CGFloat(stored)) : standard
    }

    static func save(_ size: CGFloat, to defaults: UserDefaults = .standard) {
        let size = clamped(size)
        if size == standard {
            defaults.removeObject(forKey: defaultsKey)
        } else {
            defaults.set(Double(size), forKey: defaultsKey)
        }
    }
}
