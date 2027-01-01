import Foundation

/// A take too short to transcribe: the shortcut pressed by accident, or tapped
/// where it wanted holding. It gets one line instead of the failure card.
///
/// Foundation-only and `nonisolated`, so a harness can hold the wording.
nonisolated enum StrayTap {
    /// The longest a take may have run and still be a tap when it holds under
    /// half a second of audio (`DictationConfig.minTranscribeSamples`): that
    /// half second, and as long again for the microphone to come up. A longer
    /// one that holds so little had a microphone that delivered nothing, and
    /// "hold the key" would be the wrong advice.
    static let longestRun: TimeInterval = 1

    static func isTap(ranSeconds: TimeInterval) -> Bool {
        ranSeconds < longestRun
    }

    /// The line. `shortcut` is the one that started the take, as the card's
    /// buttons print it: "⌥Space".
    static func notice(mode: RecordingShortcutMode, shortcut: String) -> String {
        switch mode {
        case .hold: return "Hold \(shortcut) while you speak"
        case .toggle: return tooShort
        }
    }

    static let tooShort = "Too short to transcribe"
}
