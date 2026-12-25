import Foundation

/// Where the user stopped listening to each recording, for the Mac's and the
/// iPhone's players alike. A place within a few seconds of either end isn't
/// worth keeping, and only the most recent `positionCap` are.
nonisolated enum PlaybackMemory {
    static let positionsKey = "playbackPositions"
    private static let orderKey = "playbackPositionsOrder"
    static let positionCap = 200
    static let resumeMargin: Double = 5

    /// Where to carry on from, or nil to start at the beginning.
    static func resumePosition(for id: UUID, duration: Double, in defaults: UserDefaults = .standard) -> Double? {
        // One key out of the stored list, not a copy of it: rows ask on every redraw.
        guard let saved = (defaults.object(forKey: positionsKey) as? NSDictionary)?[id.uuidString] as? Double,
              saved > resumeMargin, saved < duration - resumeMargin else { return nil }
        return saved
    }

    static func record(_ seconds: Double, for id: UUID, duration: Double, in defaults: UserDefaults = .standard) {
        guard seconds > resumeMargin, seconds < duration - resumeMargin else { return forget(id, in: defaults) }
        let key = id.uuidString
        var saved = positions(in: defaults)
        saved[key] = seconds
        var order = (defaults.stringArray(forKey: orderKey) ?? []).filter { $0 != key && saved[$0] != nil }
        let tracked = Set(order)
        order = saved.keys.filter { $0 != key && !tracked.contains($0) } + order + [key]
        while order.count > positionCap { saved[order.removeFirst()] = nil }
        defaults.set(saved, forKey: positionsKey)
        defaults.set(order, forKey: orderKey)
    }

    static func forget(_ id: UUID, in defaults: UserDefaults = .standard) {
        forget([id], in: defaults)
    }

    static func forget(_ ids: [UUID], in defaults: UserDefaults = .standard) {
        let saved = positions(in: defaults)
        let gone = Set(ids.map(\.uuidString)).intersection(saved.keys)
        guard !gone.isEmpty else { return }
        defaults.set(saved.filter { !gone.contains($0.key) }, forKey: positionsKey)
        let order = (defaults.stringArray(forKey: orderKey) ?? []).filter { !gone.contains($0) }
        defaults.set(order, forKey: orderKey)
    }

    private static func positions(in defaults: UserDefaults) -> [String: Double] {
        (defaults.dictionary(forKey: positionsKey) ?? [:]).compactMapValues { $0 as? Double }
    }
}
