import Foundation

/// The microphone went quiet on a conversation that is still recording: no
/// audio arrives from it at all, which a muted microphone still sends.
nonisolated struct MicrophoneLoss: Equatable, Sendable {
    /// The pill has room for this and no more.
    static let title = "No microphone"

    let microphoneName: String?
    /// Nil when nothing ever came from it.
    let stoppedAt: Date?

    var message: String {
        let what: String
        if let stoppedAt {
            let time = stoppedAt.formatted(date: .omitted, time: .shortened)
            what = "\(microphoneName ?? "Your microphone") stopped at \(time)."
        } else {
            what = "Nothing is coming from \(microphoneName ?? "your microphone")."
        }
        return "\(what) The other side is still being recorded."
    }
}

/// Keeps a conversation's microphone side as long as its other side when the
/// microphone stops delivering, and says when that has gone on long enough to
/// tell the user. `MeetingRecorder` pairs the two sides sample by sample, so
/// anything missing from one shifts every later word against the other.
///
/// The other side's audio is the clock for a loss: it is counted in samples
/// received, never in time passed, so a Mac that slept or a stream that
/// stalled as a whole is not a lost microphone. What went missing is measured
/// between the microphone's own timestamps once it is back.
///
/// Counts are samples at `sampleRate`; times are seconds on the capture clock,
/// `nan` when a buffer has none.
nonisolated struct MicrophoneContinuity: Sendable {
    /// Without microphone audio for this long, its side is filled with silence.
    static let stallSeconds = 3.0
    /// How long a microphone that hasn't delivered yet may take before it
    /// counts as lost: a Bluetooth headset can need seconds to switch over.
    static let startGraceSeconds = 8.0
    /// How far the silence stays behind the other side, for audio from a
    /// returning microphone that is still on its way.
    static let holdSeconds = 0.5
    /// Timestamps wander by a buffer or two; less than this is not a gap.
    static let toleranceSeconds = 0.1

    /// What to do before queuing a microphone buffer: put `silence` samples
    /// ahead of it, or leave out its first `dropped`, whose place has already
    /// been written as silence.
    struct Adjustment: Equatable, Sendable {
        var silence = 0
        var dropped = 0
    }

    let sampleRate: Double

    private(set) var isLost = false
    private var systemStart = Double.nan
    /// When the newest microphone buffer ended; nil before the first.
    private var microphoneEnd: Double?
    /// The other side's samples since then.
    private var waiting = 0
    /// Silence already written for the microphone and not yet accounted for.
    private var filled = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// The other side's newest samples that have neither microphone audio nor
    /// silence to go with them yet, and will get one or the other.
    var unfilled: Int { max(0, waiting - filled) }

    var hasHeardMicrophone: Bool { microphoneEnd != nil }

    /// How long the microphone has been missing.
    var missingSeconds: Double { Double(waiting) / sampleRate }

    /// Notes a buffer of the other side's audio. Returns how much silence to
    /// queue for the microphone.
    mutating func systemArrived(count: Int, from start: Double) -> Int {
        if systemStart.isNaN { systemStart = start }
        waiting += count
        if waiting >= samples(hasHeardMicrophone ? Self.stallSeconds : Self.startGraceSeconds) {
            isLost = true
        }
        guard waiting >= samples(Self.stallSeconds) else { return 0 }
        let silence = max(0, waiting - samples(Self.holdSeconds) - filled)
        filled += silence
        return silence
    }

    /// Notes a buffer from the microphone.
    mutating func microphoneArrived(count: Int, from start: Double, to end: Double) -> Adjustment {
        let owed = missing(before: start) - filled
        let adjustment = Adjustment(silence: max(0, owed), dropped: min(count, max(0, -owed)))
        filled = max(0, -owed) - adjustment.dropped
        waiting = 0
        microphoneEnd = end
        isLost = false
        return adjustment
    }

    /// How much microphone audio there should have been, and wasn't, before a
    /// buffer that starts at `start`.
    private func missing(before start: Double) -> Int {
        let tolerance = Self.toleranceSeconds
        let gap = start - (microphoneEnd ?? systemStart)
        // No timestamps, or a microphone that came back on another clock. The
        // order things arrived in is all there is to go by.
        guard gap >= -tolerance else { return filled > 0 ? waiting : 0 }
        guard gap > tolerance else { return 0 }
        // Capped by what the other side delivered meanwhile, give or take a
        // buffer: time neither side recorded is in neither, and stays out.
        return Int(min((gap * sampleRate).rounded(), Double(waiting + samples(tolerance))))
    }

    private func samples(_ seconds: Double) -> Int {
        Int(seconds * sampleRate)
    }
}
