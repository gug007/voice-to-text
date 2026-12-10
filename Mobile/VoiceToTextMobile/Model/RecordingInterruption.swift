import Foundation

/// What took the microphone from a take the user didn't pause.
nonisolated enum InterruptionCause: Equatable, Sendable {
    case call
    case otherApp
    /// iOS gave no reason we can name, or the microphone couldn't restart.
    case unknown
}

nonisolated enum RecordingPhase: Equatable, Sendable {
    case idle
    case recording
    /// Stopped by the user's Pause; nothing is captured until Resume, and an
    /// interruption ending never restarts it.
    case paused
    /// Stopped by a call or another app. `awaitingEnd` stays true until iOS
    /// says the interruption is over, which is when a take can carry on by itself.
    case interrupted(InterruptionCause, awaitingEnd: Bool)

    var isInterrupted: Bool {
        if case .interrupted = self { return true }
        return false
    }
}

/// What a take does when iOS interrupts its audio session and when the
/// interruption ends, kept free of AVFoundation so a harness can check it.
nonisolated enum InterruptionPolicy {
    nonisolated enum Event: Equatable, Sendable {
        case began(InterruptionCause)
        case ended(shouldResume: Bool)
    }

    nonisolated enum Decision: Equatable, Sendable {
        case ignore
        /// Stop capturing, or stay stopped, and show the take as interrupted.
        case interrupt(InterruptionCause, awaitingEnd: Bool)
        /// Capture again and mark the gap.
        case resume
    }

    static func decide(_ event: Event, phase: RecordingPhase, resumesAutomatically: Bool) -> Decision {
        switch (event, phase) {
        case (_, .idle), (_, .paused):
            return .ignore
        case (.began(let cause), _):
            return .interrupt(cause, awaitingEnd: true)
        case (.ended, .recording):
            return .ignore
        case (.ended(let shouldResume), .interrupted(let cause, _)):
            return shouldResume && resumesAutomatically ? .resume : .interrupt(cause, awaitingEnd: false)
        }
    }

    /// `reason` is the raw `AVAudioSession.InterruptionReason`; 0 means
    /// another app's audio session took over.
    static func cause(hasActiveCall: Bool, reason: UInt?) -> InterruptionCause {
        if hasActiveCall { return .call }
        return reason == nil || reason == 0 ? .otherApp : .unknown
    }

    /// The phase after the microphone couldn't be started again. An
    /// interruption iOS hasn't ended yet can still end and resume the take.
    static func afterFailedResume(_ phase: RecordingPhase, hasActiveCall: Bool) -> RecordingPhase {
        switch phase {
        case .interrupted(let cause, let awaitingEnd):
            return .interrupted(hasActiveCall ? .call : cause, awaitingEnd: awaitingEnd)
        case .recording, .paused:
            return .interrupted(hasActiveCall ? .call : .unknown, awaitingEnd: false)
        case .idle:
            return .idle
        }
    }

    /// A call can reach CallKit just after its interruption reaches the app.
    static func refined(_ phase: RecordingPhase, hasActiveCall: Bool) -> RecordingPhase {
        guard hasActiveCall, case .interrupted(let cause, true) = phase, cause != .call else { return phase }
        return .interrupted(.call, awaitingEnd: true)
    }
}

nonisolated enum InterruptionCopy {
    static func title(_ cause: InterruptionCause) -> String {
        switch cause {
        case .call: return "Interrupted by a call"
        case .otherApp: return "Another app is using the microphone"
        case .unknown: return "Interrupted"
        }
    }

    static func hint(_ cause: InterruptionCause, awaitingEnd: Bool, resumesAutomatically: Bool) -> String {
        guard awaitingEnd else { return "Tap Resume Now to carry on. What was recorded so far is safe." }
        let end = cause == .call ? "the call ends" : "the microphone is free"
        return resumesAutomatically
            ? "Recording carries on when \(end). The gap is marked in the recording."
            : "Tap Resume Now when \(end). What was recorded so far is safe."
    }

    /// What VoiceOver says when Resume Now can't get the microphone back.
    static func refusal(_ cause: InterruptionCause) -> String {
        switch cause {
        case .call: return "Can't resume during the call."
        case .otherApp: return "Another app is still using the microphone."
        case .unknown: return "The microphone can't start right now."
        }
    }

    /// What VoiceOver says when the take moves from `old` to `new`, if
    /// anything. `clock` is the take's length, where a resume marks the gap.
    static func announcement(from old: RecordingPhase, to new: RecordingPhase, resumesAutomatically: Bool, clock: String) -> String? {
        switch (old, new) {
        case (.recording, .interrupted(let cause, let awaitingEnd)), (.paused, .interrupted(let cause, let awaitingEnd)):
            return "\(title(cause)). \(hint(cause, awaitingEnd: awaitingEnd, resumesAutomatically: resumesAutomatically))"
        case (.interrupted(let before, true), .interrupted(let cause, false)):
            let over = before == .call || cause == .call ? "The call has ended." : "The interruption is over."
            return "\(over) Tap Resume Now to carry on."
        case (.interrupted(let before, _), .interrupted(.call, _)) where before != .call:
            return "\(title(.call))."
        case (.interrupted, .recording):
            return "Recording resumed. The gap is marked at \(clock)."
        default:
            return nil
        }
    }
}
