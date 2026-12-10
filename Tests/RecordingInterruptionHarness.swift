import Foundation

struct RecordingInterruptionHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw RecordingInterruptionHarnessFailure(description: message)
    }
}

@main
struct RecordingInterruptionHarness {
    static func main() throws {
        try beganStopsARecordingTake()
        try beganLeavesAUserPauseAlone()
        try beganDuringAnInterruptionStartsWaitingAgain()
        try idleTakesIgnoreEverything()
        try endedWithShouldResumeResumes()
        try endedWithoutShouldResumeWaitsForTheUser()
        try endedWithTheSettingOffWaitsForTheUser()
        try endedAfterAUserPauseNeverResumes()
        try endedWhileRecordingIsIgnored()
        try causeComesFromCallsThenReason()
        try failedResumeKeepsWaitingForAnOpenInterruption()
        try failedResumeFromRecordingOrPauseNeedsTheUser()
        try lateCallsRefineTheCause()
        try titlesNameTheCause()
        try hintsSayWhatHappensNext()
        try announcementsCoverInterruptionAndResume()
        try refusalsNameWhatHoldsTheMicrophone()
        print("Recording interruption harness passed")
    }

    private static func refusalsNameWhatHoldsTheMicrophone() throws {
        try expect(InterruptionCopy.refusal(.call) == "Can't resume during the call.", "call refusal")
        try expect(InterruptionCopy.refusal(.otherApp) == "Another app is still using the microphone.", "other app refusal")
        try expect(InterruptionCopy.refusal(.unknown) == "The microphone can't start right now.", "neutral refusal")
    }

    private static func beganStopsARecordingTake() throws {
        try expect(
            InterruptionPolicy.decide(.began(.call), phase: .recording, resumesAutomatically: true)
                == .interrupt(.call, awaitingEnd: true),
            "a call stops a recording take and waits for it to end"
        )
        try expect(
            InterruptionPolicy.decide(.began(.otherApp), phase: .recording, resumesAutomatically: false)
                == .interrupt(.otherApp, awaitingEnd: true),
            "another app stops the take whatever the setting"
        )
    }

    private static func beganLeavesAUserPauseAlone() throws {
        try expect(
            InterruptionPolicy.decide(.began(.call), phase: .paused, resumesAutomatically: true) == .ignore,
            "a paused take stays paused"
        )
    }

    private static func beganDuringAnInterruptionStartsWaitingAgain() throws {
        try expect(
            InterruptionPolicy.decide(.began(.call), phase: .interrupted(.otherApp, awaitingEnd: false), resumesAutomatically: true)
                == .interrupt(.call, awaitingEnd: true),
            "a second interruption takes over and is waited for"
        )
    }

    private static func idleTakesIgnoreEverything() throws {
        for event in [InterruptionPolicy.Event.began(.call), .ended(shouldResume: true), .ended(shouldResume: false)] {
            try expect(
                InterruptionPolicy.decide(event, phase: .idle, resumesAutomatically: true) == .ignore,
                "no take, nothing to do for \(event)"
            )
        }
    }

    private static func endedWithShouldResumeResumes() throws {
        for awaiting in [true, false] {
            try expect(
                InterruptionPolicy.decide(.ended(shouldResume: true), phase: .interrupted(.call, awaitingEnd: awaiting), resumesAutomatically: true)
                    == .resume,
                "shouldResume carries on (awaitingEnd \(awaiting))"
            )
        }
    }

    private static func endedWithoutShouldResumeWaitsForTheUser() throws {
        try expect(
            InterruptionPolicy.decide(.ended(shouldResume: false), phase: .interrupted(.otherApp, awaitingEnd: true), resumesAutomatically: true)
                == .interrupt(.otherApp, awaitingEnd: false),
            "no shouldResume stays interrupted with Resume Now"
        )
    }

    private static func endedWithTheSettingOffWaitsForTheUser() throws {
        try expect(
            InterruptionPolicy.decide(.ended(shouldResume: true), phase: .interrupted(.call, awaitingEnd: true), resumesAutomatically: false)
                == .interrupt(.call, awaitingEnd: false),
            "Resume after interruptions off leaves it to the user"
        )
    }

    private static func endedAfterAUserPauseNeverResumes() throws {
        for shouldResume in [true, false] {
            try expect(
                InterruptionPolicy.decide(.ended(shouldResume: shouldResume), phase: .paused, resumesAutomatically: true) == .ignore,
                "a take paused before the interruption stays paused (shouldResume \(shouldResume))"
            )
        }
    }

    private static func endedWhileRecordingIsIgnored() throws {
        try expect(
            InterruptionPolicy.decide(.ended(shouldResume: true), phase: .recording, resumesAutomatically: true) == .ignore,
            "an end without a beginning changes nothing"
        )
    }

    private static func causeComesFromCallsThenReason() throws {
        try expect(InterruptionPolicy.cause(hasActiveCall: true, reason: 0) == .call, "a live call wins")
        try expect(InterruptionPolicy.cause(hasActiveCall: true, reason: 4) == .call, "a live call wins over any reason")
        try expect(InterruptionPolicy.cause(hasActiveCall: false, reason: 0) == .otherApp, "default reason is another app")
        try expect(InterruptionPolicy.cause(hasActiveCall: false, reason: nil) == .otherApp, "no reason reads as another app")
        try expect(InterruptionPolicy.cause(hasActiveCall: false, reason: 2) == .unknown, "built-in mic muted is unnamed")
        try expect(InterruptionPolicy.cause(hasActiveCall: false, reason: 4) == .unknown, "route disconnected is unnamed")
    }

    private static func failedResumeKeepsWaitingForAnOpenInterruption() throws {
        try expect(
            InterruptionPolicy.afterFailedResume(.interrupted(.otherApp, awaitingEnd: true), hasActiveCall: false)
                == .interrupted(.otherApp, awaitingEnd: true),
            "Resume Now during the interruption keeps waiting for its end"
        )
        try expect(
            InterruptionPolicy.afterFailedResume(.interrupted(.call, awaitingEnd: false), hasActiveCall: false)
                == .interrupted(.call, awaitingEnd: false),
            "a failed automatic resume leaves Resume Now"
        )
        try expect(
            InterruptionPolicy.afterFailedResume(.interrupted(.otherApp, awaitingEnd: true), hasActiveCall: true)
                == .interrupted(.call, awaitingEnd: true),
            "a call found on failure names the call"
        )
    }

    private static func failedResumeFromRecordingOrPauseNeedsTheUser() throws {
        try expect(
            InterruptionPolicy.afterFailedResume(.recording, hasActiveCall: false) == .interrupted(.unknown, awaitingEnd: false),
            "a microphone that won't restart after a route change needs Resume Now"
        )
        try expect(
            InterruptionPolicy.afterFailedResume(.paused, hasActiveCall: true) == .interrupted(.call, awaitingEnd: false),
            "resuming a pause during a call shows the call"
        )
        try expect(InterruptionPolicy.afterFailedResume(.idle, hasActiveCall: true) == .idle, "idle stays idle")
    }

    private static func lateCallsRefineTheCause() throws {
        try expect(
            InterruptionPolicy.refined(.interrupted(.otherApp, awaitingEnd: true), hasActiveCall: true)
                == .interrupted(.call, awaitingEnd: true),
            "a call reaching CallKit late still names the call"
        )
        try expect(
            InterruptionPolicy.refined(.interrupted(.otherApp, awaitingEnd: false), hasActiveCall: true)
                == .interrupted(.otherApp, awaitingEnd: false),
            "an interruption that is over isn't renamed"
        )
        try expect(InterruptionPolicy.refined(.recording, hasActiveCall: true) == .recording, "recording is untouched")
        try expect(InterruptionPolicy.refined(.paused, hasActiveCall: true) == .paused, "a pause is untouched")
        try expect(
            InterruptionPolicy.refined(.interrupted(.call, awaitingEnd: true), hasActiveCall: false)
                == .interrupted(.call, awaitingEnd: true),
            "a call ending doesn't rename it; the interruption's end does the rest"
        )
    }

    private static func titlesNameTheCause() throws {
        try expect(InterruptionCopy.title(.call) == "Interrupted by a call", "call title")
        try expect(InterruptionCopy.title(.otherApp) == "Another app is using the microphone", "other app title")
        try expect(InterruptionCopy.title(.unknown) == "Interrupted", "neutral title")
    }

    private static func hintsSayWhatHappensNext() throws {
        try expect(
            InterruptionCopy.hint(.call, awaitingEnd: true, resumesAutomatically: true)
                == "Recording carries on when the call ends. The gap is marked in the recording.",
            "call hint, automatic"
        )
        try expect(
            InterruptionCopy.hint(.otherApp, awaitingEnd: true, resumesAutomatically: true)
                == "Recording carries on when the microphone is free. The gap is marked in the recording.",
            "other app hint, automatic"
        )
        try expect(
            InterruptionCopy.hint(.call, awaitingEnd: true, resumesAutomatically: false)
                == "Tap Resume Now when the call ends. What was recorded so far is safe.",
            "call hint, manual"
        )
        try expect(
            InterruptionCopy.hint(.call, awaitingEnd: false, resumesAutomatically: true)
                == "Tap Resume Now to carry on. What was recorded so far is safe.",
            "over without resuming"
        )
    }

    private static func announcementsCoverInterruptionAndResume() throws {
        let announce = { (old: RecordingPhase, new: RecordingPhase) in
            InterruptionCopy.announcement(from: old, to: new, resumesAutomatically: true, clock: "0:42")
        }
        try expect(
            announce(.recording, .interrupted(.call, awaitingEnd: true))
                == "Interrupted by a call. Recording carries on when the call ends. The gap is marked in the recording.",
            "interruption is announced with what happens next"
        )
        try expect(
            announce(.interrupted(.call, awaitingEnd: false), .recording) == "Recording resumed. The gap is marked at 0:42.",
            "resume is announced with the gap"
        )
        try expect(
            announce(.interrupted(.call, awaitingEnd: true), .interrupted(.call, awaitingEnd: false))
                == "The call has ended. Tap Resume Now to carry on.",
            "an end that doesn't resume says so"
        )
        try expect(
            announce(.interrupted(.otherApp, awaitingEnd: true), .interrupted(.otherApp, awaitingEnd: false))
                == "The interruption is over. Tap Resume Now to carry on.",
            "a non-call end that doesn't resume says so"
        )
        try expect(
            announce(.interrupted(.otherApp, awaitingEnd: true), .interrupted(.call, awaitingEnd: true)) == "Interrupted by a call.",
            "a late call is announced"
        )
        try expect(announce(.recording, .paused) == nil, "the user's own pause isn't announced")
        try expect(announce(.interrupted(.call, awaitingEnd: true), .paused) == nil, "pausing an interruption isn't announced")
        try expect(announce(.paused, .recording) == nil, "the user's own resume isn't announced")
        try expect(announce(.recording, .idle) == nil, "stopping isn't announced")
    }
}
