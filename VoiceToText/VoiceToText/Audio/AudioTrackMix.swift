import Foundation

/// Which of a file's audio tracks are transcribed.
///
/// A screen recorder can write the microphone and the computer's sound as two
/// tracks, and a transcript needs both. A film can carry one track per
/// language, and mixing those would garble every line. The language tags tell
/// the two apart. Whether a track is switched on, or listed as an alternative
/// of another, does not: OBS and ffmpeg put every audio track of a file in one
/// alternate group with only the first switched on.
///
/// Foundation-only so `Tests/AudioTrackMixHarness.swift` can compile it alone.
nonisolated enum AudioTrackChoice {
    struct Track: Equatable, Sendable {
        let id: Int32
        /// A language code or tag, in any of the forms a file may hold:
        /// "eng", "en", "en-US", or "und" and nil for none.
        var language: String?
        /// Apple Positional Audio, the spatial track of an iPhone video. The
        /// file's ordinary track holds the same sound.
        var isSpatial = false
        /// Commentary or audio description: other people talking over the main
        /// sound.
        var isAuxiliary = false
        /// Tracks that hold this one's sound in a simpler format.
        var fallbackIDs: [Int32] = []
    }

    /// The ids of the tracks to mix, in the file's order; a single id is read
    /// alone. Empty only for a file without audio tracks.
    static func tracksToRead(_ tracks: [Track]) -> [Int32] {
        let ids = Set(tracks.map(\.id))
        let main = keeping(tracks) { !$0.isAuxiliary }
        let distinct = keeping(main) { !$0.isSpatial && ids.isDisjoint(with: $0.fallbackIDs) }
        let languages = Set(distinct.compactMap { baseLanguage($0.language) })
        return (languages.count > 1 ? Array(distinct.prefix(1)) : distinct).map(\.id)
    }

    /// The tracks that pass, or all of them when none does.
    private static func keeping(_ tracks: [Track], where passes: (Track) -> Bool) -> [Track] {
        let kept = tracks.filter(passes)
        return kept.isEmpty ? tracks : kept
    }

    /// "en" for "eng", "en" and "en-US". Nil when the tag names no language:
    /// undetermined, uncoded, several at once, or no speech.
    static func baseLanguage(_ tag: String?) -> String? {
        guard let tag, let code = Locale.Language(identifier: tag).languageCode else { return nil }
        let name = (code.identifier(.alpha2) ?? code.identifier).lowercased()
        return ["", "und", "mis", "mul", "zxx"].contains(name) ? nil : name
    }
}

/// Keeps a sum of tracks within full scale. Each voice stays as loud as it was
/// on its own track; only where the sum goes over is the level turned down, at
/// once, and let back up over the next few tenths of a second.
nonisolated struct MixLimiter {
    private var gain: Float = 1
    private let release: Float

    init(sampleRate: Int) {
        release = 1 / (0.2 * Float(sampleRate))
    }

    mutating func process(_ samples: inout [Float]) {
        for index in samples.indices {
            let peak = abs(samples[index])
            if peak * gain > 1 { gain = 1 / peak }
            samples[index] *= gain
            gain += (1 - gain) * release
        }
    }
}
