import Accelerate
import Foundation

/// The arithmetic behind History's player strip: the speed menu, the clocks
/// beside the waveform, the ±15-second skips and where a click on the
/// waveform lands. Foundation-only and `nonisolated` so
/// `Tests/HistoryPlaybackHarness.swift` can drive it without AVFoundation.
nonisolated enum HistoryPlayback {
    /// The speed menu, slowest first.
    static let rates: [Double] = [0.75, 1, 1.25, 1.5, 2, 3]
    static let defaultRate: Double = 1
    /// How far the skip buttons move, either way.
    static let skipInterval: Double = 15
    /// The speed is one setting for every recording, kept across launches.
    static let rateDefaultsKey = "history.playbackRate"
    /// Within this of the end, Play starts over rather than finishing at once.
    static let endTolerance: Double = 0.05
    /// The shortest recording whose place is remembered. Anything shorter, a
    /// dictation above all, plays from the start every time.
    static let minimumRememberedDuration: Double = 180

    /// A stored speed as one the menu offers: the nearest of `rates`, or 1×
    /// when nothing usable is stored (a missing key reads as 0).
    static func rate(stored: Double?) -> Double {
        guard let stored, stored.isFinite, stored > 0 else { return defaultRate }
        return rates.min { abs($0 - stored) < abs($1 - stored) } ?? defaultRate
    }

    /// "0.75×", "1×", "1.25×", "2×".
    static func rateLabel(_ rate: Double) -> String {
        var text = String(format: "%.2f", (rate * 100).rounded() / 100)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text + "\u{00D7}"
    }

    /// "0:07", "4:32", "1:02:09". Rounds down, so the clock reaches a second
    /// only once it has played.
    static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    /// "Resume from 41:07": Play on a recording left part way through.
    static func resumeLabel(_ seconds: Double) -> String {
        "Resume from " + clock(seconds)
    }

    /// `clock(seconds)` with every digit a 0 — laid out hidden behind a clock
    /// so the waveform beside it doesn't shift as the digits change.
    static func clockTemplate(_ seconds: Double) -> String {
        String(clock(seconds).map { $0.isNumber ? "0" : $0 })
    }

    /// Listening time left at `rate`, as the iPhone's player counts it.
    static func remaining(position: Double, duration: Double, rate: Double) -> Double {
        max(0, duration - position) / max(rate, 0.01)
    }

    /// "−4:32": the time left, with a real minus sign.
    static func remainingLabel(position: Double, duration: Double, rate: Double) -> String {
        "\u{2212}" + clock(remaining(position: position, duration: duration, rate: rate))
    }

    /// `seconds` inside the recording. An unknown duration (0, before the
    /// file's length is read) only bounds it below.
    static func clamped(_ seconds: Double, duration: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        guard duration > 0 else { return max(0, seconds) }
        return min(max(seconds, 0), duration)
    }

    /// Where a skip of `delta` seconds from `position` lands: never before the
    /// start or past the end.
    static func skipping(from position: Double, by delta: Double, duration: Double) -> Double {
        clamped(position + delta, duration: duration)
    }

    /// The time under `x` on a waveform `width` points wide.
    static func time(atX x: Double, width: Double, duration: Double) -> Double {
        guard width > 0, duration > 0, x.isFinite else { return 0 }
        return min(max(x / width, 0), 1) * duration
    }

    /// How much of the recording has played, 0…1.
    static func progress(position: Double, duration: Double) -> Double {
        guard duration > 0, position.isFinite else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    /// Whether a recording this long keeps its place between listens (see
    /// `PlaybackMemory`).
    static func remembersPlace(duration: Double) -> Bool {
        duration >= minimumRememberedDuration
    }

    /// At the end, so Play starts over.
    static func isAtEnd(position: Double, duration: Double) -> Bool {
        duration > 0 && position >= duration - endTolerance
    }
}

/// The waveform's bar heights. A recording is read once into `peakCount`
/// loudness buckets (`Accumulator`), then drawn at however many bars the
/// strip's width holds (`bars`). Ported from the iPhone's `WaveformReader`.
nonisolated enum WaveformLevels {
    /// Buckets read per recording; the strip draws fewer bars at any width a
    /// History row reaches, so each bar averages a few buckets.
    static let peakCount = 240
    /// The flat height drawn while the waveform loads, or when it can't be read.
    static let placeholder: Float = 0.12

    /// How many bars `barWidth` wide with `spacing` between them fit in
    /// `width`; always at least one.
    static func barCount(width: Double, barWidth: Double, spacing: Double) -> Int {
        guard width > 0, barWidth > 0 else { return 1 }
        return max(1, Int((width + spacing) / (barWidth + spacing)))
    }

    /// `count` bar heights from `peaks`, each the mean of the peaks that fall
    /// in its span (a peak repeats when bars outnumber peaks). Placeholder
    /// bars when there are no peaks.
    static func bars(_ peaks: [Float]?, count: Int) -> [Float] {
        let count = max(1, count)
        guard let peaks, !peaks.isEmpty else { return Array(repeating: placeholder, count: count) }
        return (0..<count).map { bar in
            let start = min(bar * peaks.count / count, peaks.count - 1)
            let end = min(max(start + 1, (bar + 1) * peaks.count / count), peaks.count)
            let slice = peaks[start..<end]
            return slice.reduce(0, +) / Float(slice.count)
        }
    }

    /// Folds a recording's samples, as they are read, into `count` buckets of
    /// RMS loudness. The last bucket takes whatever runs past the expected
    /// length, so a file a little longer than its header says loses nothing.
    struct Accumulator {
        let count: Int
        let framesPerBucket: Int
        private var energy: [Double]
        private var frames: [Int]
        private var index = 0

        init(count: Int, expectedFrames: Int) {
            self.count = max(1, count)
            framesPerBucket = max(1, Int((Double(max(expectedFrames, 1)) / Double(self.count)).rounded(.up)))
            energy = Array(repeating: 0, count: self.count)
            frames = Array(repeating: 0, count: self.count)
        }

        mutating func add(_ samples: UnsafeBufferPointer<Float>) {
            guard let base = samples.baseAddress else { return }
            let available = samples.count
            var offset = 0
            while offset < available {
                let bucket = min(index / framesPerBucket, count - 1)
                let room = bucket == count - 1 ? available - offset : framesPerBucket - index % framesPerBucket
                let take = min(room, available - offset)
                var sum: Float = 0
                vDSP_svesq(base + offset, 1, &sum, vDSP_Length(take))
                energy[bucket] += Double(sum)
                frames[bucket] += take
                offset += take
                index += take
            }
        }

        /// RMS per bucket, scaled so the loudest is 1 and lifted by a 0.7
        /// power so quiet speech still reads beside a loud laugh. All zeros
        /// for silence.
        func levels() -> [Float] {
            let rms = zip(energy, frames).map { $1 > 0 ? Float(($0 / Double($1)).squareRoot()) : 0 }
            guard let loudest = rms.max(), loudest > 0 else { return rms }
            return rms.map { pow($0 / loudest, 0.7) }
        }
    }
}
