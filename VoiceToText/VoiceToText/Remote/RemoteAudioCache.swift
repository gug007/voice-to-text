import AVFoundation
import Foundation
import OSLog
import Synchronization

/// AAC copies of conversation audio for the iPhone. History keeps 16-bit WAV
/// (about 115 MB an hour); AAC is a tenth of that, which is the difference
/// between a download that finishes over a phone's connection and one that
/// doesn't. The copy is made once per conversation, off the main actor, and
/// kept in Caches (the system may purge it; it is rebuilt on the next ask),
/// and goes when its conversation is deleted (`remove`). History's own files
/// are only ever read.
actor RemoteAudioCache {
    static let shared = RemoteAudioCache()

    /// Copies kept at once; older ones are deleted as new ones are made.
    nonisolated static let keptCopies = 5

    private var inFlight: [UUID: Task<URL, Error>] = [:]

    /// Conversations deleted for good. Held while a finished copy is moved into
    /// place and while one is deleted, so a conversion that outlives its
    /// recording can't put the copy back.
    private nonisolated static let deleted = Mutex<Set<UUID>>([])

    nonisolated static var directory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let bundle = Bundle.main.bundleIdentifier ?? "voice-to-text-ai.VoiceToText"
        return caches.appendingPathComponent(bundle, isDirectory: true)
            .appendingPathComponent("RemoteAudio", isDirectory: true)
    }

    private nonisolated static func copyURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).m4a", isDirectory: false)
    }

    /// Where `id`'s copy is written until it is whole.
    private nonisolated static func partialURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).partial.m4a", isDirectory: false)
    }

    /// Deletes the copies of recordings deleted for good, half-made ones too.
    /// Synchronous, so History can run it on its own queue and be sure of it
    /// before the app quits.
    nonisolated static func remove(_ ids: [UUID]) {
        deleted.withLock { deleted in
            deleted.formUnion(ids)
            for id in ids {
                try? FileManager.default.removeItem(at: copyURL(id))
                try? FileManager.default.removeItem(at: partialURL(id))
            }
        }
    }

    /// Deletes every file here but the copies of `ids`: what a deletion in an
    /// older build, or a conversion the app quit during, left behind. Launch
    /// only, before anything can be converting.
    nonisolated static func removeAll(except ids: Set<UUID>) {
        let kept = Set(ids.map { copyURL($0).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Stops the conversions still running for `ids`.
    func cancel(_ ids: [UUID]) {
        for id in ids { inFlight[id]?.cancel() }
    }

    /// The AAC copy of `source`, made now if there is none newer than it.
    func m4a(for id: UUID, source: URL) async throws -> URL {
        let destination = Self.copyURL(id)
        if Self.isFresh(destination, comparedTo: source) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
            return destination
        }
        if let running = inFlight[id] { return try await running.value }
        let task = Task.detached(priority: .userInitiated) {
            try await Self.export(source, for: id)
        }
        inFlight[id] = task
        defer { inFlight[id] = nil }
        let url = try await task.value
        Self.prune(keeping: destination)
        return url
    }

    private nonisolated static func isFresh(_ copy: URL, comparedTo source: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let made = try? copy.resourceValues(forKeys: keys),
              let original = try? source.resourceValues(forKeys: keys),
              let madeDate = made.contentModificationDate,
              let originalDate = original.contentModificationDate,
              (made.fileSize ?? 0) > 0 else { return false }
        return madeDate >= originalDate
    }

    private nonisolated static func export(_ source: URL, for id: UUID) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = copyURL(id)
        let partial = partialURL(id)
        try? fm.removeItem(at: partial)
        defer { try? fm.removeItem(at: partial) }
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw RemoteAudioError.exportUnavailable
        }
        let started = Date()
        try await session.export(to: partial, as: .m4a)
        try deleted.withLock { deleted in
            guard !deleted.contains(id) else { throw CancellationError() }
            try? fm.removeItem(at: destination)
            try fm.moveItem(at: partial, to: destination)
        }
        let seconds = Date().timeIntervalSince(started)
        AppLog.remote.notice("Made the iPhone's AAC copy of a conversation in \(seconds, format: .fixed(precision: 1), privacy: .public)s")
        return destination
    }

    private nonisolated static func prune(keeping current: URL) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let copies = files
            .filter { $0.pathExtension == "m4a" && !$0.lastPathComponent.contains(".partial.") }
            .sorted {
                let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left > right
            }
        for stale in copies.dropFirst(keptCopies) where stale != current {
            try? fm.removeItem(at: stale)
        }
    }
}

nonisolated enum RemoteAudioError: LocalizedError {
    case exportUnavailable

    var errorDescription: String? {
        "This Mac couldn't convert the recording for the iPhone."
    }
}
