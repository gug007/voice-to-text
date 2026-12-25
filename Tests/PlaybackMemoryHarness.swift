import Foundation

struct PlaybackMemoryHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw PlaybackMemoryHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

@main
struct PlaybackMemoryHarness {
    static func main() throws {
        let suite = "PlaybackMemoryHarness.\(ProcessInfo.processInfo.processIdentifier)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            throw PlaybackMemoryHarnessFailure(description: "could not open a defaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        try aPlaceIsKeptUntilTheEnds(defaults)
        defaults.removePersistentDomain(forName: suite)
        try onlyTheMostRecentAreKept(defaults)
        defaults.removePersistentDomain(forName: suite)
        try placesSavedByEarlierVersionsAreRead(defaults)
        print("PlaybackMemoryHarness: all checks passed")
    }

    private static func aPlaceIsKeptUntilTheEnds(_ defaults: UserDefaults) throws {
        let id = UUID(), hour = 3_600.0
        func saved() -> Double? { PlaybackMemory.resumePosition(for: id, duration: hour, in: defaults) }
        try expect(saved(), nil, "nothing saved plays from the start")

        PlaybackMemory.record(2_467, for: id, duration: hour, in: defaults)
        try expect(saved(), 2_467, "a place part way through is kept")
        try expect(PlaybackMemory.resumePosition(for: UUID(), duration: hour, in: defaults), nil, "for that recording only")
        try expect(PlaybackMemory.resumePosition(for: id, duration: 2_470, in: defaults), nil, "not past the end of a shorter file")
        try expect(PlaybackMemory.resumePosition(for: id, duration: 0, in: defaults), nil, "nor in a file of unknown length")

        PlaybackMemory.record(4, for: id, duration: hour, in: defaults)
        try expect(saved(), nil, "going back to the first seconds forgets it")
        PlaybackMemory.record(2_467, for: id, duration: hour, in: defaults)
        PlaybackMemory.record(hour - 3, for: id, duration: hour, in: defaults)
        try expect(saved(), nil, "so does reaching the last ones")

        PlaybackMemory.record(2_467, for: id, duration: hour, in: defaults)
        PlaybackMemory.forget(id, in: defaults)
        try expect(saved(), nil, "a deleted recording leaves nothing")
        try expect(defaults.dictionary(forKey: "playbackPositions")?.count, 0, "in the stored list either")
    }

    private static func onlyTheMostRecentAreKept(_ defaults: UserDefaults) throws {
        let ids = (0...PlaybackMemory.positionCap).map { _ in UUID() }
        for id in ids.dropLast() { PlaybackMemory.record(60, for: id, duration: 600, in: defaults) }
        PlaybackMemory.record(90, for: ids[0], duration: 600, in: defaults)
        PlaybackMemory.record(60, for: ids[PlaybackMemory.positionCap], duration: 600, in: defaults)
        func saved(_ index: Int) -> Double? {
            PlaybackMemory.resumePosition(for: ids[index], duration: 600, in: defaults)
        }
        try expect(defaults.dictionary(forKey: "playbackPositions")?.count, PlaybackMemory.positionCap, "the list is capped")
        try expect(saved(1), nil, "the one heard longest ago goes")
        try expect(saved(0), 90, "one heard again since stays")
        try expect(saved(PlaybackMemory.positionCap), 60, "and so does the newest")

        PlaybackMemory.forget([ids[0], ids[2], UUID()], in: defaults)
        try expect(saved(0), nil, "several deleted at once are all forgotten")
        try expect(saved(2), nil, "each of them")
        try expect(saved(3), 60, "and no others")
        try expect(defaults.dictionary(forKey: "playbackPositions")?.count, PlaybackMemory.positionCap - 2, "in the stored list")
        try expect(defaults.stringArray(forKey: "playbackPositionsOrder")?.count, PlaybackMemory.positionCap - 2, "and in its order")
    }

    /// The iPhone app has stored places under these keys since it could.
    private static func placesSavedByEarlierVersionsAreRead(_ defaults: UserDefaults) throws {
        let id = UUID()
        defaults.set([id.uuidString: 125.5], forKey: "playbackPositions")
        defaults.set([id.uuidString], forKey: "playbackPositionsOrder")
        try expect(PlaybackMemory.resumePosition(for: id, duration: 600, in: defaults), 125.5, "an existing place still resumes")
    }
}
