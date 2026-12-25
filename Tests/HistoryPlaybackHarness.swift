import Foundation

struct HistoryPlaybackHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw HistoryPlaybackHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private func expectClose(_ actual: Double, _ expected: Double, _ message: String, tolerance: Double = 1e-6) throws {
    if abs(actual - expected) > tolerance {
        throw HistoryPlaybackHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

extension WaveformLevels.Accumulator {
    mutating func add(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { add($0) }
    }
}

@main
struct HistoryPlaybackHarness {
    static func main() throws {
        try clocksReadLikeAPlayer()
        try templatesHoldTheWidestReading()
        try remainingCountsAtTheChosenSpeed()
        try skipsStopAtTheEnds()
        try clicksLandProportionally()
        try progressAndEndAreBounded()
        try onlyLongRecordingsKeepTheirPlace()
        try storedSpeedsSnapToTheMenu()
        try speedLabelsDropTrailingZeros()
        try barsAverageThePeaks()
        try barsFitTheWidth()
        try accumulatorBucketsLoudness()
        try accumulatorKeepsOverrunInTheLastBucket()
        print("HistoryPlaybackHarness: all checks passed")
    }

    private static func clocksReadLikeAPlayer() throws {
        try expect(HistoryPlayback.clock(0), "0:00", "zero")
        try expect(HistoryPlayback.clock(7.9), "0:07", "rounds down until the second has played")
        try expect(HistoryPlayback.clock(272), "4:32", "minutes and seconds")
        try expect(HistoryPlayback.clock(2400), "40:00", "forty minutes")
        try expect(HistoryPlayback.clock(3729), "1:02:09", "hours appear past an hour")
        try expect(HistoryPlayback.clock(-3), "0:00", "never negative")
        try expect(HistoryPlayback.clock(.nan), "0:00", "NaN reads as zero")
    }

    private static func templatesHoldTheWidestReading() throws {
        try expect(HistoryPlayback.clockTemplate(272), "0:00", "short recording")
        try expect(HistoryPlayback.clockTemplate(2400), "00:00", "two-digit minutes")
        try expect(HistoryPlayback.clockTemplate(3729), "0:00:00", "hours")
    }

    private static func remainingCountsAtTheChosenSpeed() throws {
        try expectClose(HistoryPlayback.remaining(position: 60, duration: 120, rate: 1), 60, "1× leaves the rest")
        try expectClose(HistoryPlayback.remaining(position: 60, duration: 120, rate: 2), 30, "2× halves it")
        try expectClose(HistoryPlayback.remaining(position: 0, duration: 90, rate: 0.75), 120, "0.75× stretches it")
        try expectClose(HistoryPlayback.remaining(position: 150, duration: 120, rate: 1), 0, "past the end is zero")
        try expect(HistoryPlayback.remainingLabel(position: 0, duration: 272, rate: 1), "\u{2212}4:32", "labelled with a minus sign")
    }

    private static func skipsStopAtTheEnds() throws {
        try expectClose(HistoryPlayback.skipping(from: 30, by: 15, duration: 100), 45, "+15 moves on")
        try expectClose(HistoryPlayback.skipping(from: 30, by: -15, duration: 100), 15, "−15 moves back")
        try expectClose(HistoryPlayback.skipping(from: 10, by: -15, duration: 100), 0, "−15 near the start stops at 0")
        try expectClose(HistoryPlayback.skipping(from: 95, by: 15, duration: 100), 100, "+15 near the end stops at the end")
        try expectClose(HistoryPlayback.skipping(from: 0, by: 15, duration: 0), 15, "an unread length bounds only below")
        try expectClose(HistoryPlayback.clamped(.infinity, duration: 100), 0, "a non-finite time reads as the start")
    }

    private static func clicksLandProportionally() throws {
        try expectClose(HistoryPlayback.time(atX: 150, width: 300, duration: 3600), 1800, "the middle of the waveform is half way")
        try expectClose(HistoryPlayback.time(atX: -20, width: 300, duration: 3600), 0, "left of the waveform is the start")
        try expectClose(HistoryPlayback.time(atX: 400, width: 300, duration: 3600), 3600, "right of it is the end")
        try expectClose(HistoryPlayback.time(atX: 100, width: 0, duration: 3600), 0, "no width, no seek")
    }

    private static func onlyLongRecordingsKeepTheirPlace() throws {
        try expect(HistoryPlayback.remembersPlace(duration: 40), false, "a dictation plays from the start")
        try expect(HistoryPlayback.remembersPlace(duration: 179), false, "so does anything under three minutes")
        try expect(HistoryPlayback.remembersPlace(duration: 180), true, "three minutes is long enough")
        try expect(HistoryPlayback.remembersPlace(duration: 0), false, "an unread length isn't")
        try expect(HistoryPlayback.resumeLabel(2_467.8), "Resume from 41:07", "Play says where it starts")
    }

    private static func progressAndEndAreBounded() throws {
        try expectClose(HistoryPlayback.progress(position: 30, duration: 120), 0.25, "a quarter")
        try expectClose(HistoryPlayback.progress(position: 200, duration: 120), 1, "capped at 1")
        try expectClose(HistoryPlayback.progress(position: 30, duration: 0), 0, "unknown length is 0")
        try expect(HistoryPlayback.isAtEnd(position: 119.97, duration: 120), true, "a hair from the end is the end")
        try expect(HistoryPlayback.isAtEnd(position: 119, duration: 120), false, "a second short is not")
        try expect(HistoryPlayback.isAtEnd(position: 0, duration: 0), false, "nothing loaded is not at its end")
    }

    private static func storedSpeedsSnapToTheMenu() throws {
        try expectClose(HistoryPlayback.rate(stored: nil), 1, "nothing stored is 1×")
        try expectClose(HistoryPlayback.rate(stored: 0), 1, "a missing key reads 0, which is 1×")
        try expectClose(HistoryPlayback.rate(stored: -2), 1, "nonsense is 1×")
        try expectClose(HistoryPlayback.rate(stored: 1.5), 1.5, "a menu speed is kept")
        try expectClose(HistoryPlayback.rate(stored: 1.8), 2, "an off-menu speed snaps to the nearest")
        try expectClose(HistoryPlayback.rate(stored: 5), 3, "too fast snaps to the fastest")
        try expectClose(HistoryPlayback.rate(stored: 0.5), 0.75, "too slow snaps to the slowest")
        try expect(HistoryPlayback.rates, [0.75, 1, 1.25, 1.5, 2, 3], "the menu")
    }

    private static func speedLabelsDropTrailingZeros() throws {
        try expect(HistoryPlayback.rateLabel(1), "1\u{00D7}", "1×")
        try expect(HistoryPlayback.rateLabel(0.75), "0.75\u{00D7}", "0.75×")
        try expect(HistoryPlayback.rateLabel(1.5), "1.5\u{00D7}", "1.5×")
        try expect(HistoryPlayback.rateLabel(3), "3\u{00D7}", "3×")
    }

    private static func barsAverageThePeaks() throws {
        try expect(WaveformLevels.bars([0.25, 0.75, 0.5, 1], count: 2), [0.5, 0.75], "two peaks per bar are averaged")
        try expect(WaveformLevels.bars([0.2, 0.8], count: 4), [0.2, 0.2, 0.8, 0.8], "more bars than peaks repeat them")
        try expect(WaveformLevels.bars([0.5], count: 3), [0.5, 0.5, 0.5], "a single peak fills every bar")
        try expect(
            WaveformLevels.bars(nil, count: 3),
            Array(repeating: WaveformLevels.placeholder, count: 3),
            "no peaks draw the flat placeholder"
        )
        try expect(WaveformLevels.bars([], count: 0).count, 1, "always at least one bar")
        let many = (0..<240).map { Float($0) / 240 }
        try expect(WaveformLevels.bars(many, count: 150).count, 150, "any width gets its own bar count")
    }

    private static func barsFitTheWidth() throws {
        try expect(WaveformLevels.barCount(width: 398, barWidth: 2, spacing: 2), 100, "100 bars and 99 gaps fill 398pt")
        try expect(WaveformLevels.barCount(width: 1, barWidth: 2, spacing: 2), 1, "a sliver still has a bar")
        try expect(WaveformLevels.barCount(width: 0, barWidth: 2, spacing: 2), 1, "no width still has a bar")
    }

    private static func accumulatorBucketsLoudness() throws {
        var accumulator = WaveformLevels.Accumulator(count: 4, expectedFrames: 8)
        // Fed in uneven chunks, as an asset reader hands them over.
        accumulator.add([0, 0, 0.5])
        accumulator.add([0.5, 0.25, 0.25, 1, 1])
        let levels = accumulator.levels()
        try expect(levels.count, 4, "one level per bucket")
        try expectClose(Double(levels[0]), 0, "silence stays at zero")
        try expectClose(Double(levels[3]), 1, "the loudest bucket is 1")
        try expectClose(Double(levels[1]), pow(0.5, 0.7), "quieter buckets are lifted by the 0.7 power", tolerance: 1e-5)
        try expectClose(Double(levels[2]), pow(0.25, 0.7), "a quarter-loud bucket", tolerance: 1e-5)

        let silent = WaveformLevels.Accumulator(count: 3, expectedFrames: 30)
        try expect(silent.levels(), [0, 0, 0], "nothing read is all zeros")
    }

    private static func accumulatorKeepsOverrunInTheLastBucket() throws {
        var accumulator = WaveformLevels.Accumulator(count: 2, expectedFrames: 4)
        accumulator.add([1, 1, 0.5, 0.5, 0.5, 0.5])
        let levels = accumulator.levels()
        try expect(levels.count, 2, "still two buckets")
        try expectClose(Double(levels[1]), pow(0.5, 0.7), "frames past the expected length join the last bucket", tolerance: 1e-5)
    }
}
