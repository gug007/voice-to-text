import Foundation

// Pins which audio tracks of a file are read, and that mixing them stays
// within full scale without turning a lone voice down.

@main
private enum AudioTrackMixHarness {
    typealias Track = AudioTrackChoice.Track

    static func main() throws {
        try choosesTracks()
        try readsLanguageTags()
        try limits()
        print("Audio track mix harness passed")
    }

    private static func choosesTracks() throws {
        func expect(_ tracks: [Track], _ ids: [Int32], _ why: String) throws {
            let chosen = AudioTrackChoice.tracksToRead(tracks)
            try check(chosen == ids, "\(why): read \(chosen)")
        }
        try expect([], [], "no tracks")
        try expect([Track(id: 1, language: "eng", isSpatial: true, isAuxiliary: true)], [1], "a lone track, whatever it is")
        try expect([Track(id: 1), Track(id: 2)], [1, 2], "no languages named")
        try expect([Track(id: 1, language: "und"), Track(id: 2, language: "eng")], [1, 2], "one language named")
        try expect([Track(id: 1, language: "en-US"), Track(id: 2, language: "eng")], [1, 2], "one language, spelled two ways")
        try expect([Track(id: 3, language: "fra"), Track(id: 1, language: "eng")], [3], "a dubbed film keeps its first")
        try expect(
            [Track(id: 1), Track(id: 2, language: "eng"), Track(id: 3, language: "spa")], [1],
            "languages differ behind an untagged first track"
        )

        try expect([Track(id: 1), Track(id: 2, isSpatial: true)], [1], "an iPhone video's spatial copy")
        try expect(
            [Track(id: 1), Track(id: 2, isSpatial: true), Track(id: 3)], [1, 3],
            "a second microphone beside the spatial copy"
        )
        try expect([Track(id: 1, isSpatial: true), Track(id: 2, isSpatial: true)], [1, 2], "nothing but spatial")
        try expect([Track(id: 1, fallbackIDs: [2]), Track(id: 2)], [2], "a surround track with its own fallback")
        try expect([Track(id: 1, fallbackIDs: [9]), Track(id: 2)], [1, 2], "a fallback the file doesn't hold")

        try expect([Track(id: 1), Track(id: 2, isAuxiliary: true)], [1], "commentary")
        try expect(
            [Track(id: 1, language: "eng"), Track(id: 2, language: "spa", isAuxiliary: true), Track(id: 3, language: "eng")],
            [1, 3], "commentary in another language doesn't make it a dubbed film"
        )
    }

    private static func readsLanguageTags() throws {
        for (tag, expected) in [
            ("eng", "en"), ("en", "en"), ("en-GB", "en"), ("deu", "de"), ("zh-Hans", "zh"), ("hy", "hy"), ("yue", "yue"),
        ] {
            try check(AudioTrackChoice.baseLanguage(tag) == expected, "\(tag) is \(AudioTrackChoice.baseLanguage(tag) ?? "nil")")
        }
        for tag in [nil, "", "und", "mul", "zxx", "mis"] {
            try check(AudioTrackChoice.baseLanguage(tag) == nil, "\(tag ?? "nil") names no language")
        }
    }

    private static func limits() throws {
        func sine(_ frequency: Float, _ amplitude: Float, count: Int) -> [Float] {
            (0..<count).map { sin(2 * .pi * frequency * Float($0) / 16_000) * amplitude }
        }
        var limiter = MixLimiter(sampleRate: 16_000)
        let quiet = sine(200, 0.95, count: 16_000)
        var untouched = quiet
        limiter.process(&untouched)
        try check(untouched == quiet, "sound within full scale isn't changed")

        var loud = sine(200, 1.8, count: 16_000)
        limiter.process(&loud)
        try check(loud.allSatisfy { abs($0) <= 1 }, "never over full scale")
        let steady = loud[8_000...]
        try check(steady.filter { abs($0) > 0.99 }.count < steady.count / 5, "turned down rather than flattened")

        var after = quiet
        limiter.process(&after)
        try check(abs(after[..<200].max()! - 0.95) > 0.2, "still down right after")
        try check(abs(after[15_000...].max()! - 0.95) < 0.02, "back to full level within a second")
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(description: message) }
    }

    private struct Failure: Error, CustomStringConvertible { let description: String }
}
