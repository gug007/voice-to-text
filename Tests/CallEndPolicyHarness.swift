import Foundation

struct CallEndPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw CallEndPolicyHarnessFailure(description: message)
    }
}

private func expect(_ actual: CallEndPolicy.Change, _ expected: CallEndPolicy.Change, _ message: String) throws {
    if actual != expected {
        throw CallEndPolicyHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private func app(_ id: String) -> CallApp {
    CallApp.catalog.first { $0.id == id }!
}

/// A recording that began at `startedAt`, quiet for `quiet` seconds.
private func recording(
    startedAt: TimeInterval = 0,
    trigger: CallApp? = nil,
    quiet: TimeInterval = 60
) -> CallEndPolicy.Recording {
    CallEndPolicy.Recording(startedAt: startedAt, trigger: trigger, quietFor: quiet)
}

@main
struct CallEndPolicyHarness {
    static func main() throws {
        try audibleLevel()
        try asksOnceTheCallLeavesAndGoesQuiet()
        try waitsOutTheGrace()
        try waitsForQuiet()
        try aCallFromBeforeTheRecordingCounts()
        try aCallGoneBeforeTheRecordingDoesNot()
        try nothingWithoutARecording()
        try triggerFollowsItsOwnCallOnly()
        try byHandWaitsForEveryCall()
        try keepRecordingSettlesTheRecording()
        try settlingCloses()
        try comingBackWithdraws()
        try aNewCallByHandWithdraws()
        try soundAloneDoesNotWithdraw()
        try timingOutOverQuietStops()
        try timingOutOverTalkWithdraws()
        try timingOutWithoutARecordingWithdraws()
        try theRecordingEndingWithdraws()
        try aNewRecordingStartsAfresh()
        try simultaneousDeparturesNameOneApp()
        try recheckFlag()
        try theCaptionCountsDown()
        print("CallEndPolicyHarness passed")
    }

    static func audibleLevel() throws {
        try expect(!CallEndPolicy.isAudible(0), "silence is not sound")
        try expect(!CallEndPolicy.isAudible(CallEndPolicy.audibleLevel - 0.01), "just under the level is quiet")
        try expect(CallEndPolicy.isAudible(CallEndPolicy.audibleLevel), "the level itself is sound")
        try expect(CallEndPolicy.isAudible(1), "speech is sound")
        try expect(CallEndPolicy.quietPeriod > CallEndPolicy.releaseGrace, "the quiet asked for outlasts a device handover")
    }

    // MARK: Asking

    static func asksOnceTheCallLeavesAndGoesQuiet() throws {
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        try expect(policy.update(onMic: [zoom], recording: recording(quiet: 0), now: 5), .none, "the call is on the microphone")
        try expect(policy.update(onMic: [], recording: recording(quiet: 30), now: 100), .none, "it only just left")
        let asked = 100 + CallEndPolicy.releaseGrace
        try expect(policy.update(onMic: [], recording: recording(quiet: 30), now: asked), .show(zoom), "gone past the grace, and quiet: asks")
        try expect(policy.shown == zoom, "the question names Zoom")
        try expect(policy.update(onMic: [], recording: recording(quiet: 40), now: asked + 1), .none, "asked once, not again while shown")
    }

    static func waitsOutTheGrace() throws {
        var policy = CallEndPolicy()
        let teams = app("teams")
        _ = policy.update(onMic: [teams], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 50)
        try expect(policy.update(onMic: [], recording: recording(), now: 50 + CallEndPolicy.releaseGrace - 0.5), .none, "a headset switching over is not the call ending")
        try expect(policy.update(onMic: [teams], recording: recording(), now: 53), .none, "back within the grace")
        try expect(policy.update(onMic: [teams], recording: recording(), now: 200), .none, "still in the call")
        try expect(!policy.needsRecheck, "nothing to wait for while the call is on the microphone")
    }

    static func waitsForQuiet() throws {
        var policy = CallEndPolicy()
        let facetime = app("facetime")
        _ = policy.update(onMic: [facetime], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(quiet: 0), now: 100)
        try expect(policy.update(onMic: [], recording: recording(quiet: CallEndPolicy.quietPeriod - 1), now: 120), .none, "the call still plays: not yet")
        try expect(policy.needsRecheck, "keeps checking for the quiet")
        try expect(
            policy.update(onMic: [], recording: recording(quiet: CallEndPolicy.quietPeriod), now: 121),
            .show(facetime),
            "quiet long enough: asks"
        )
    }

    static func aCallFromBeforeTheRecordingCounts() throws {
        // Zoom was on the microphone before the recording started, and the
        // first snapshot since is Zoom leaving: it was in the recording.
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        try expect(policy.update(onMic: [zoom], recording: nil, now: 0), .none, "no recording yet")
        try expect(policy.update(onMic: [], recording: recording(startedAt: 10), now: 50), .none, "it leaves after the recording started")
        try expect(policy.update(onMic: [], recording: recording(startedAt: 10), now: 56), .show(zoom), "and is asked about")
    }

    static func aCallGoneBeforeTheRecordingDoesNot() throws {
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        _ = policy.update(onMic: [zoom], recording: nil, now: 0)
        _ = policy.update(onMic: [], recording: nil, now: 5)
        try expect(policy.update(onMic: [], recording: recording(startedAt: 10), now: 100), .none, "a call over before the recording began")
        try expect(!policy.needsRecheck, "nothing followed")
    }

    static func nothingWithoutARecording() throws {
        var policy = CallEndPolicy()
        let slack = app("slack")
        try expect(policy.update(onMic: [slack], recording: nil, now: 0), .none, "on the microphone, not recording")
        try expect(policy.update(onMic: [], recording: nil, now: 100), .none, "left, not recording")
        try expect(!policy.needsRecheck, "nothing to check")
        var empty = CallEndPolicy()
        try expect(empty.update(onMic: [], recording: recording(), now: 100), .none, "recording, but no call was ever in it")
    }

    // MARK: Which calls

    static func triggerFollowsItsOwnCallOnly() throws {
        let zoom = app("zoom")
        let chrome = app("chrome")
        var policy = CallEndPolicy()
        let fromZoom = recording(trigger: zoom)
        _ = policy.update(onMic: [zoom, chrome], recording: fromZoom, now: 1)
        try expect(policy.update(onMic: [zoom], recording: fromZoom, now: 20), .none, "the browser leaving is not the recorded call")
        try expect(policy.update(onMic: [zoom], recording: fromZoom, now: 40), .none, "still not")
        try expect(!policy.needsRecheck, "the recorded call is still on")

        var other = CallEndPolicy()
        _ = other.update(onMic: [zoom, chrome], recording: fromZoom, now: 1)
        _ = other.update(onMic: [chrome], recording: fromZoom, now: 50)
        try expect(other.update(onMic: [chrome], recording: fromZoom, now: 56), .show(zoom), "the recorded call left: asks, whatever else is on")

        // A snapshot landed between the recording starting and Record's
        // start returning, before the trigger was known.
        var late = CallEndPolicy()
        _ = late.update(onMic: [zoom, chrome], recording: recording(), now: 1)
        _ = late.update(onMic: [chrome], recording: fromZoom, now: 50)
        try expect(late.update(onMic: [chrome], recording: fromZoom, now: 56), .show(zoom), "a trigger learned late still narrows it to its call")
    }

    static func byHandWaitsForEveryCall() throws {
        let zoom = app("zoom")
        let chrome = app("chrome")
        var policy = CallEndPolicy()
        _ = policy.update(onMic: [zoom, chrome], recording: recording(), now: 1)
        _ = policy.update(onMic: [chrome], recording: recording(), now: 50)
        try expect(policy.update(onMic: [chrome], recording: recording(), now: 100), .none, "a call app is still on the microphone")
        try expect(!policy.needsRecheck, "waits for the next snapshot, not the clock")
        _ = policy.update(onMic: [], recording: recording(), now: 200)
        try expect(policy.update(onMic: [], recording: recording(), now: 206), .show(chrome), "the last to leave is named")
    }

    // MARK: Answers

    static func keepRecordingSettlesTheRecording() throws {
        var policy = CallEndPolicy()
        let webex = app("webex")
        _ = policy.update(onMic: [webex], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(webex), "asks")
        policy.settle()
        try expect(policy.shown == nil, "answering closes it")
        try expect(!policy.needsRecheck, "nothing more to check during this recording")
        _ = policy.update(onMic: [webex], recording: recording(), now: 30)
        _ = policy.update(onMic: [], recording: recording(), now: 60)
        try expect(policy.update(onMic: [], recording: recording(), now: 600), .none, "a second call ending in the same recording is not asked about")

        let next = recording(startedAt: 1_000)
        _ = policy.update(onMic: [webex], recording: next, now: 1_001)
        _ = policy.update(onMic: [], recording: next, now: 1_100)
        try expect(policy.update(onMic: [], recording: next, now: 1_106), .show(webex), "the next recording asks again")
    }

    static func settlingCloses() throws {
        var policy = CallEndPolicy()
        let discord = app("discord")
        _ = policy.update(onMic: [discord], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        _ = policy.update(onMic: [], recording: recording(), now: 16)
        policy.settle()
        try expect(policy.shown == nil, "Stop or the timeout closes it")
        try expect(policy.update(onMic: [], recording: recording(), now: 17), .none, "not asked again while the stop lands")
        var unasked = CallEndPolicy()
        unasked.settle()
        try expect(unasked.shown == nil, "settling with nothing shown is a no-op")
    }

    // MARK: Taking it back

    static func comingBackWithdraws() throws {
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        _ = policy.update(onMic: [zoom], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(zoom), "asks")
        try expect(policy.update(onMic: [zoom], recording: recording(), now: 20), .withdraw, "Zoom is back: the call goes on")
        try expect(policy.shown == nil, "nothing on screen")
        _ = policy.update(onMic: [], recording: recording(), now: 90)
        try expect(policy.update(onMic: [], recording: recording(), now: 96), .show(zoom), "withdrawn is not answered: asks again when it leaves")
    }

    static func aNewCallByHandWithdraws() throws {
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        let teams = app("teams")
        _ = policy.update(onMic: [zoom], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(zoom), "asks")
        try expect(policy.update(onMic: [teams], recording: recording(), now: 20), .withdraw, "the next call joined the recording")
    }

    static func soundAloneDoesNotWithdraw() throws {
        var policy = CallEndPolicy()
        let arc = app("arc")
        _ = policy.update(onMic: [arc], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(arc), "asks")
        try expect(policy.update(onMic: [], recording: recording(quiet: 0), now: 17), .none, "a sound does not take the question back")
        try expect(policy.shown == arc, "still shown")
    }

    // MARK: Timing out

    static func timingOutOverQuietStops() throws {
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        _ = policy.update(onMic: [zoom], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(quiet: 20), now: 16), .show(zoom), "asks")
        try expect(policy.timeOut(recording: recording(quiet: 80), now: 76) == .stop, "quiet the whole minute: the recording ends")
        try expect(policy.shown == nil, "nothing on screen")
        try expect(policy.update(onMic: [], recording: recording(quiet: 99), now: 95), .none, "settled: not asked again")
    }

    static func timingOutOverTalkWithdraws() throws {
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        _ = policy.update(onMic: [zoom], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(quiet: 20), now: 16), .show(zoom), "asks")
        try expect(policy.timeOut(recording: recording(quiet: 59), now: 76) == .withdraw, "a sound a second after it went up: the meeting goes on")
        try expect(policy.shown == nil, "nothing on screen")
        try expect(policy.update(onMic: [], recording: recording(quiet: 5), now: 80), .none, "not asked while the room talks")
        try expect(policy.update(onMic: [], recording: recording(quiet: 10), now: 90), .show(zoom), "withdrawn is not answered: asks again after the next quiet")
    }

    static func timingOutWithoutARecordingWithdraws() throws {
        var policy = CallEndPolicy()
        let zoom = app("zoom")
        _ = policy.update(onMic: [zoom], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(zoom), "asks")
        try expect(policy.timeOut(recording: nil, now: 76) == .withdraw, "nothing records: nothing to stop")
        try expect(policy.shown == nil, "nothing on screen")
        var unasked = CallEndPolicy()
        try expect(unasked.timeOut(recording: recording(), now: 5) == .withdraw, "no question up: nothing to stop")
    }

    static func theRecordingEndingWithdraws() throws {
        var policy = CallEndPolicy()
        let brave = app("brave")
        _ = policy.update(onMic: [brave], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(brave), "asks")
        try expect(policy.update(onMic: [], recording: nil, now: 17), .withdraw, "stopped from the pane: the question goes")
        try expect(!policy.needsRecheck, "nothing left to check")
        try expect(policy.update(onMic: [], recording: nil, now: 18), .none, "and stays gone")
    }

    static func aNewRecordingStartsAfresh() throws {
        var policy = CallEndPolicy()
        let edge = app("edge")
        _ = policy.update(onMic: [edge], recording: recording(), now: 1)
        _ = policy.update(onMic: [], recording: recording(), now: 10)
        try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(edge), "asks")
        try expect(policy.update(onMic: [], recording: recording(startedAt: 17), now: 17), .withdraw, "the last recording's question goes")
        try expect(policy.update(onMic: [], recording: recording(startedAt: 17), now: 100), .none, "a call that ended before this recording is not in it")
    }

    static func simultaneousDeparturesNameOneApp() throws {
        let zoom = app("zoom")
        let chrome = app("chrome")
        for order in [[zoom, chrome], [chrome, zoom]] {
            var policy = CallEndPolicy()
            _ = policy.update(onMic: order, recording: recording(), now: 1)
            _ = policy.update(onMic: [], recording: recording(), now: 10)
            try expect(policy.update(onMic: [], recording: recording(), now: 16), .show(chrome), "the same app is named whatever the order")
        }
    }

    static func recheckFlag() throws {
        var policy = CallEndPolicy()
        let firefox = app("firefox")
        try expect(!policy.needsRecheck, "nothing at first")
        _ = policy.update(onMic: [firefox], recording: recording(), now: 1)
        try expect(!policy.needsRecheck, "the call is on: only a snapshot can change that")
        _ = policy.update(onMic: [], recording: recording(quiet: 0), now: 10)
        try expect(policy.needsRecheck, "left: the clock decides now")
        _ = policy.update(onMic: [], recording: recording(), now: 16)
        try expect(policy.needsRecheck, "shown: checks for the recording ending")
    }

    static func theCaptionCountsDown() throws {
        func text(_ seconds: TimeInterval) -> String { CallEndCaption(secondsLeft: seconds).text }
        try expect(
            text(9) == "The call seems to be over. The recording stops and is transcribed in 9 seconds unless you keep it going.",
            "the sentence: \(text(9))"
        )
        for (left, spoken) in [
            (60.0, "60 seconds"), (59.2, "60 seconds"), (59, "59 seconds"), (8.01, "9 seconds"),
            (1.5, "2 seconds"), (1, "1 second"), (0.2, "1 second"), (0, "1 second"), (-3, "1 second"),
        ] {
            let actual = CallEndCaption(secondsLeft: left).timeLeft
            try expect(actual == spoken, "\(left) left: expected \(spoken), got \(actual)")
        }
    }
}
