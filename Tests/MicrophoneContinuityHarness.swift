import Foundation

struct MicrophoneContinuityHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw MicrophoneContinuityHarnessFailure(description: message)
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw MicrophoneContinuityHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private let rate = 16_000.0
private let bufferSeconds = 0.02
private let bufferSamples = 320

/// Both sides of a recording, delivered 20 ms at a time. A microphone sample
/// is its own capture time in samples (0 being silence), so where it lands
/// says how far it slipped.
private struct Take {
    var continuity = MicrophoneContinuity(sampleRate: rate)
    var microphone: [Double] = []
    var systemCount = 0
    /// Seconds after capture that a microphone buffer arrives.
    var latency = 0.0
    /// Where the capture clock stands as the recording starts.
    let epoch: Double

    init(epoch: Double = 5_000) {
        self.epoch = epoch
    }

    mutating func system(at time: Double, stamped: Bool = true) {
        systemCount += bufferSamples
        let silence = continuity.systemArrived(count: bufferSamples, from: stamped ? epoch + time : .nan)
        microphone.append(contentsOf: repeatElement(0, count: silence))
    }

    @discardableResult
    mutating func microphone(at time: Double, clock: Double? = nil) -> MicrophoneContinuity.Adjustment {
        let start = clock ?? epoch + time
        let adjustment = continuity.microphoneArrived(count: bufferSamples, from: start, to: start + bufferSeconds)
        microphone.append(contentsOf: repeatElement(0, count: adjustment.silence))
        let first = (time * rate).rounded()
        microphone.append(contentsOf: (0..<bufferSamples).dropFirst(adjustment.dropped).map { first + Double($0) })
        return adjustment
    }

    /// Runs the clock over `range`, with the microphone there where `present`.
    mutating func run(_ range: Range<Double>, present: (Double) -> Bool = { _ in true }) {
        for step in Int((range.lowerBound / bufferSeconds).rounded())..<Int((range.upperBound / bufferSeconds).rounded()) {
            let time = Double(step) * bufferSeconds
            system(at: time)
            let captured = time - latency
            if captured >= -0.001, present(captured + 0.001) { microphone(at: captured) }
        }
    }

    /// The most any microphone sample is out of place, in seconds.
    var worstSlip: Double {
        let slips = microphone.enumerated().map { $1 == 0 ? 0 : abs(Double($0) - $1) }
        return (slips.max() ?? 0) / rate
    }
}

@main
struct MicrophoneContinuityHarness {
    static func main() throws {
        try nothingMissing()
        try startGrace()
        try stall()
        try stoppedForGood()
        try recovery()
        try shortGap()
        try lateStart()
        try lateAudioIsNotDoubled()
        try repeatedLosses()
        try bothSidesStopped()
        try unusableTimestamps()
        try unfilled()
        try message()
        print("MicrophoneContinuityHarness passed")
    }

    /// Only arrival counts, never what is in a buffer: a muted microphone
    /// still delivers, and nothing is said or filled.
    static func nothingMissing() throws {
        var take = Take()
        take.latency = 0.2
        take.run(0..<60)
        try expect(!take.continuity.isLost, "a microphone that delivers is not lost")
        try expect(!take.microphone.dropFirst().contains(0), "nothing is filled while it delivers")

        // Buffers stamped a few milliseconds early and late.
        var jittery = MicrophoneContinuity(sampleRate: rate)
        for step in 0..<500 {
            let time = Double(step) * bufferSeconds
            _ = jittery.systemArrived(count: bufferSamples, from: time)
            let start = time + (step.isMultiple(of: 2) ? 0.03 : -0.03)
            try expectEqual(
                jittery.microphoneArrived(count: bufferSamples, from: start, to: start + bufferSeconds),
                .init(),
                "wandering timestamps are not gaps"
            )
        }
    }

    static func startGrace() throws {
        var take = Take()
        take.run(0..<7.9) { _ in false }
        try expect(!take.continuity.isLost, "a microphone gets eight seconds to start")
        try expect(!take.continuity.hasHeardMicrophone, "nothing came from it")
        take.run(7.9..<8.1) { _ in false }
        try expect(take.continuity.isLost, "one that never starts is lost")
    }

    static func stall() throws {
        var take = Take()
        take.run(0..<12.9) { $0 < 10 }
        try expect(!take.continuity.isLost, "under three seconds is not a loss")
        try expect(!take.microphone.dropFirst().contains(0), "and nothing is filled yet")
        take.run(12.9..<13.1) { _ in false }
        try expect(take.continuity.isLost, "three seconds without a buffer is")
        try expect(abs(take.continuity.missingSeconds - 3.1) < 0.03, "it knows when the microphone stopped")
    }

    static func stoppedForGood() throws {
        var take = Take()
        take.run(0..<120) { $0 < 10 }
        let behind = Double(take.systemCount - take.microphone.count) / rate
        try expect(abs(behind - MicrophoneContinuity.holdSeconds) < 0.001, "silence follows the other side, half a second back")
        try expectEqual(take.microphone.count { $0 != 0 }, 160_000 - 1, "what was said before is all there")
        try expect(take.worstSlip < 0.001, "in its place")
    }

    static func recovery() throws {
        for latency in [0, 0.1, 0.3] {
            var take = Take()
            take.latency = latency
            take.run(0..<60) { $0 < 10 || $0 >= 25 }
            try expect(!take.continuity.isLost, "a microphone that is back is not lost")
            try expect(take.worstSlip < 0.001, "after a loss the voices line up (\(latency)s latency, off by \(take.worstSlip)s)")
            try expectEqual(take.microphone.dropFirst().count { $0 == 0 }, 240_000, "15 s missing is 15 s of silence")
        }
    }

    static func shortGap() throws {
        var take = Take()
        take.run(0..<20) { $0 < 10 || $0 >= 11.5 }
        try expect(take.worstSlip < 0.001, "a gap too short to warn about is filled too")
        try expectEqual(take.microphone.dropFirst().count { $0 == 0 }, 24_000, "with its own length")
    }

    static func lateStart() throws {
        for start in [1.5, 5, 20] {
            var take = Take()
            take.latency = 0.1
            take.run(0..<40) { $0 >= start }
            try expect(take.worstSlip < 0.001, "a microphone that starts \(start)s late is \(start)s in")
            try expect(!take.continuity.isLost, "and is not lost")
        }
    }

    /// The microphone's audio turns up a second behind, over silence already
    /// written for that second.
    static func lateAudioIsNotDoubled() throws {
        var take = Take()
        take.run(0..<20) { $0 < 10 }
        for step in 0..<100 { take.microphone(at: 19 + Double(step) * bufferSeconds) }
        try expect(!take.microphone.isEmpty && take.microphone.count == 21 * 16_000, "each moment is written once")
        try expectEqual(take.microphone.last, 21 * rate - 1, "and what follows is in its place")
    }

    static func repeatedLosses() throws {
        var take = Take()
        take.latency = 0.1
        take.run(0..<100) { $0 < 10 || (20..<30).contains($0) || (36..<37).contains($0) || $0 >= 55 }
        try expect(take.worstSlip < 0.001, "loss after loss leaves nothing behind")
    }

    /// The Mac slept, or the whole stream stalled: neither side has that time.
    static func bothSidesStopped() throws {
        var take = Take()
        take.run(0..<10)
        take.system(at: 600)
        try expect(!take.continuity.isLost, "both sides stopping is not a lost microphone")
        let adjustment = take.microphone(at: 600)
        try expect(adjustment.silence <= bufferSamples + Int(MicrophoneContinuity.toleranceSeconds * rate), "and isn't written into one side")
        try expectEqual(adjustment.dropped, 0, "nor taken out of it")
    }

    static func unusableTimestamps() throws {
        // Back on a clock that starts over: go by when it came back.
        var take = Take()
        take.run(0..<30) { $0 < 10 }
        take.microphone(at: 30, clock: 0)
        try expectEqual(take.microphone.count, take.systemCount + bufferSamples, "a new clock falls back to arrival")
        let next = take.microphone(at: 30.02, clock: bufferSeconds)
        try expectEqual(next, .init(), "and carries on from there")

        var unstamped = Take()
        unstamped.system(at: 0, stamped: false)
        try expectEqual(unstamped.microphone(at: 0, clock: .nan), .init(), "no timestamps, nothing to correct")
    }

    static func unfilled() throws {
        var take = Take()
        take.run(0..<12) { $0 < 10 }
        try expectEqual(take.continuity.unfilled, 2 * 16_000, "two seconds still wait for the microphone")
        take.run(12..<20) { _ in false }
        try expectEqual(take.continuity.unfilled, 8_000, "after filling, only the half second held back")
        take.microphone(at: 20)
        try expectEqual(take.continuity.unfilled, 0, "none once it is back")
    }

    static func message() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let time = date.formatted(date: .omitted, time: .shortened)
        try expectEqual(
            MicrophoneLoss(microphoneName: "AirPods Pro", stoppedAt: date).message,
            "AirPods Pro stopped at \(time). The other side is still being recorded.",
            "names the microphone and the time"
        )
        try expectEqual(
            MicrophoneLoss(microphoneName: nil, stoppedAt: date).message,
            "Your microphone stopped at \(time). The other side is still being recorded.",
            "without a name"
        )
        try expectEqual(
            MicrophoneLoss(microphoneName: "AirPods Pro", stoppedAt: nil).message,
            "Nothing is coming from AirPods Pro. The other side is still being recorded.",
            "one that never started has no time"
        )
    }
}
