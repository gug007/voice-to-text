import Foundation

struct TranscriptionTimeEstimateHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw TranscriptionTimeEstimateHarnessFailure(description: message) }
}

@main
struct TranscriptionTimeEstimateHarness {
    static func main() throws {
        try saysNothingBeforeTheSecondPart()
        try onePartIsNeverEstimated()
        try aSlowFirstPartIsLeftOut()
        try countsDownBetweenParts()
        try smallWobblesDontRaiseIt()
        try aRealSlowdownDoes()
        try oneAbsurdPartIsIgnored()
        try lateReportsChangeNothing()
        try aNewRunStartsOver()
        try phrasesAreCoarseFarOff()
        print("Transcription time estimate harness: PASS")
    }

    /// Parts done after each of `durations`, from zero at 100 s.
    private static func run(_ durations: [Double], of total: Int) -> (estimate: TranscriptionTimeEstimate, now: Double) {
        var estimate = TranscriptionTimeEstimate()
        var now = 100.0
        estimate.note(completed: 0, total: total, at: now)
        for (index, duration) in durations.enumerated() {
            now += duration
            estimate.note(completed: index + 1, total: total, at: now)
        }
        return (estimate, now)
    }

    private static func saysNothingBeforeTheSecondPart() throws {
        let one = run([20], of: 12)
        try expect(one.estimate.secondsLeft(at: one.now) == nil, "one part says too little")
        let two = run([20, 20], of: 12)
        try expect(two.estimate.secondsLeft(at: two.now) == 200, "ten more at 20 s")
        let all = run([20, 20], of: 2)
        try expect(all.estimate.secondsLeft(at: all.now) == nil, "nothing is left of a finished one")
    }

    private static func onePartIsNeverEstimated() throws {
        let (estimate, now) = run([20], of: 1)
        try expect(estimate.phrase(at: now) == nil, "an engine that chunks for itself reports one part")
    }

    private static func aSlowFirstPartIsLeftOut() throws {
        let slow = run([90, 20], of: 12)
        try expect(slow.estimate.secondsLeft(at: slow.now) == 200, "the warm-up isn't work to come")
        let quick = run([10, 20], of: 12)
        try expect(quick.estimate.secondsLeft(at: quick.now) == 150, "a quick first part counts")
    }

    private static func countsDownBetweenParts() throws {
        let (estimate, now) = run([20, 20], of: 12)
        try expect(estimate.secondsLeft(at: now + 15) == 185, "it counts down within a part")
        try expect(estimate.secondsLeft(at: now + 500) == 180, "but not past the parts still to come")
    }

    private static func smallWobblesDontRaiseIt() throws {
        var (estimate, now) = run([20, 20, 20, 20], of: 40)
        var shown = estimate.secondsLeft(at: now)!
        for part in 5...39 {
            now += part.isMultiple(of: 2) ? 17 : 23
            estimate.note(completed: part, total: 40, at: now)
            guard let left = estimate.secondsLeft(at: now) else { break }
            try expect(left <= shown + 0.001, "it rose from \(shown) to \(left) at part \(part)")
            shown = left
        }
    }

    private static func aRealSlowdownDoes() throws {
        let before = run([20, 20, 20], of: 40)
        let after = run([20, 20, 20, 60, 60, 60, 60, 60, 60], of: 40)
        try expect(after.estimate.secondsLeft(at: after.now)! > before.estimate.secondsLeft(at: before.now)!, "slower work takes longer")
        try expect(after.estimate.secondsLeft(at: after.now) == 60 * 31, "and the old pace is forgotten")
    }

    private static func oneAbsurdPartIsIgnored() throws {
        let (estimate, now) = run([20, 20, 20, 3000, 20], of: 12)
        try expect(estimate.secondsLeft(at: now) == 140, "one stuck part isn't the pace: \(estimate.secondsLeft(at: now) ?? -1)")
        let twice = run([20, 20, 20, 3000, 3000, 3000, 3000, 3000], of: 12)
        try expect(twice.estimate.secondsLeft(at: twice.now)! > 5000, "several are")
    }

    private static func lateReportsChangeNothing() throws {
        var (estimate, now) = run([20, 20, 20], of: 12)
        let before = estimate
        estimate.note(completed: 2, total: 12, at: now + 1)
        try expect(estimate == before, "a count that goes back is out of order")
        estimate.note(completed: 3, total: 12, at: now + 1)
        try expect(estimate == before, "the same count is no news")
        now += 40
        estimate.note(completed: 5, total: 12, at: now)
        try expect(estimate.secondsLeft(at: now) == 140, "two parts at once share their time")
    }

    private static func aNewRunStartsOver() throws {
        var (estimate, now) = run([20, 20, 20], of: 12)
        estimate.note(completed: 0, total: 5, at: now)
        try expect(estimate.secondsLeft(at: now) == nil, "nothing carries over")
        for part in 1...2 {
            now += 50
            estimate.note(completed: part, total: 5, at: now)
        }
        try expect(estimate.secondsLeft(at: now) == 150, "it goes by its own parts")
    }

    private static func phrasesAreCoarseFarOff() throws {
        let expected: [(Double, String)] = [
            (0, "Less than a minute left"),
            (44, "Less than a minute left"),
            (45, "About a minute left"),
            (89, "About a minute left"),
            (90, "About 2 minutes left"),
            (240, "About 4 minutes left"),
            (20 * 60, "About 20 minutes left"),
            (23 * 60, "About 25 minutes left"),
            (59 * 60, "About 1 hour left"),
            (72 * 60, "About 1 h 10 min left"),
            (120 * 60, "About 2 hours left"),
        ]
        for (seconds, phrase) in expected {
            let said = TranscriptionTimeEstimate.phrase(secondsLeft: seconds)
            try expect(said == phrase, "\(seconds) s says “\(said)”, not “\(phrase)”")
        }
    }
}
