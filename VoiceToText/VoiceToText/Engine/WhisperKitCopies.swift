import Foundation

/// The folders one WhisperKit model can be in, and which of them to load and
/// to remove. Most models have only the one they download to. Turbo can also
/// be there as an older variant with the same weights (`MergedModels`), and
/// whoever has that one shouldn't have to download it again.
nonisolated struct WhisperKitCopies: Sendable {
    struct Copy: Equatable, Sendable {
        let folder: URL
        /// What the Hub notes about `folder`'s files, and what it has so far
        /// of one it didn't finish.
        let downloadCache: URL

        var isWhole: Bool { WhisperKitModelFiles.hasRequiredModels(in: folder) }

        var isOnDisk: Bool {
            [folder, downloadCache].contains { FileManager.default.fileExists(atPath: $0.path) }
        }

        /// Files already gone are no error: the cleanup at launch and Delete
        /// Model may both be at it.
        func remove() throws {
            for url in [folder, downloadCache] {
                do {
                    try FileManager.default.removeItem(at: url)
                } catch CocoaError.fileNoSuchFile {}
            }
        }
    }

    /// The one the app downloads.
    let current: Copy
    let older: Copy?

    /// The copy to load, or nil when the model has to be downloaded.
    var loadable: Copy? {
        if current.isWhole { return current }
        return older.flatMap { $0.isWhole ? $0 : nil }
    }

    /// The older copy, once it only takes up room: the current one is whole,
    /// or it isn't whole itself, and nothing can finish it. While it is the
    /// only whole copy it is the model, and stays.
    var spareOlder: Copy? {
        guard let older, older.isOnDisk, current.isWhole || !older.isWhole else { return nil }
        return older
    }

    /// Whether the app with this bundle id removes spare copies at launch.
    /// Only the release does: every other build (the `.dev` one from
    /// scripts/dev.sh) shares its model folders, and a copy that is spare to
    /// one may be what the release runs from, or is downloading.
    static func areCleanedUp(by bundleIdentifier: String?) -> Bool {
        bundleIdentifier == "voice-to-text-ai.VoiceToText"
    }
}
