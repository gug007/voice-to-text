import Foundation

struct StrayTapHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw StrayTapHarnessFailure(description: message)
    }
}

@main
struct StrayTapHarness {
    static func main() throws {
        try holdingSaysToHoldTheUsersOwnShortcut()
        try togglingSaysTheTakeWasTooShort()
        try onlyAQuickTakeIsATap()
        print("Stray tap harness passed")
    }

    private static func holdingSaysToHoldTheUsersOwnShortcut() throws {
        try expect(StrayTap.notice(mode: .hold, shortcut: "⌥Space") == "Hold ⌥Space while you speak", "the default")
        try expect(StrayTap.notice(mode: .hold, shortcut: "Right ⌘") == "Hold Right ⌘ while you speak", "a lone modifier")
    }

    private static func togglingSaysTheTakeWasTooShort() throws {
        try expect(StrayTap.notice(mode: .toggle, shortcut: "⌥Space") == "Too short to transcribe", "no key to hold")
    }

    /// Half a second of audio is the limit, and the microphone takes a moment
    /// to come up. A take that ran for longer with nothing in it is a
    /// microphone's fault.
    private static func onlyAQuickTakeIsATap() throws {
        try expect(StrayTap.isTap(ranSeconds: 0), "at once")
        try expect(StrayTap.isTap(ranSeconds: 0.7), "a tap with a slow microphone")
        try expect(!StrayTap.isTap(ranSeconds: 1), "a second")
        try expect(!StrayTap.isTap(ranSeconds: 24), "a take whose microphone delivered nothing")
    }
}
