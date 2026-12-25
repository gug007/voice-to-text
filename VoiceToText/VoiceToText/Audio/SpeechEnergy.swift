import Foundation

/// Where in a stretch of audio the energy VAD hears speech — used to tell a
/// transcription that came back empty over real speech from one that was
/// empty because the audio was.
///
/// `EnergyVAD.isVoiced` asks whether enough of a buffer is loud, which a long
/// buffer with a single short remark fails. So the audio is judged in short
/// windows, and the span runs from the first voiced window to the end of the
/// last one.
nonisolated enum SpeechEnergy {
    /// Short enough that one sentence fills enough of a window to count.
    static let windowSeconds: Double = 5

    /// Seconds from the start of `samples`; nil when no window is voiced.
    static func voicedSpan(
        in samples: [Float],
        sampleRate: Int,
        isVoiced: (ArraySlice<Float>) -> Bool
    ) -> ClosedRange<Double>? {
        let voiced = windows(count: samples.count, sampleRate: sampleRate).filter { isVoiced(samples[$0]) }
        guard let first = voiced.first, let last = voiced.last else { return nil }
        return Double(first.lowerBound) / Double(sampleRate)...Double(last.upperBound) / Double(sampleRate)
    }

    /// How much of `samples` lies in voiced windows, by `EnergyVAD`.
    static func voicedSeconds(in samples: [Float], sampleRate: Int) -> Double {
        guard sampleRate > 0 else { return 0 }
        let vad = EnergyVAD()
        let voiced = windows(count: samples.count, sampleRate: sampleRate)
            .filter { vad.isVoiced(samples[$0], sampleRate: sampleRate) }
            .reduce(0) { $0 + $1.count }
        return Double(voiced) / Double(sampleRate)
    }

    /// `count` samples in windows of `windowSeconds`; the last is what is left.
    private static func windows(count: Int, sampleRate: Int) -> [Range<Int>] {
        guard sampleRate > 0 else { return [] }
        let length = max(1, Int(windowSeconds * Double(sampleRate)))
        return stride(from: 0, to: count, by: length).map { $0..<min($0 + length, count) }
    }

    /// `voicedSpan` judged by the app's `EnergyVAD` at its current tuning.
    static func voicedSpan(in samples: [Float], sampleRate: Int) -> ClosedRange<Double>? {
        let vad = EnergyVAD()
        return voicedSpan(in: samples, sampleRate: sampleRate) { vad.isVoiced($0, sampleRate: sampleRate) }
    }
}
