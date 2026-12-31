import Foundation

/// The copies iOS makes of files other apps share with this one. They stay
/// until the app deletes them, and nothing on screen shows them.
nonisolated struct SharedInbox {
    let documents: URL
    let temporary: URL

    static var app: SharedInbox {
        SharedInbox(
            documents: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!,
            temporary: FileManager.default.temporaryDirectory
        )
    }

    /// `Documents/Inbox`, or `tmp/<bundle id>-Inbox` for some senders.
    private var folders: [URL] {
        let temporaryFolders = (try? FileManager.default.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? []
        return [documents.appendingPathComponent("Inbox", isDirectory: true)]
            + temporaryFolders.filter { $0.lastPathComponent.hasSuffix("-Inbox") }
    }

    func holds(_ url: URL) -> Bool {
        let parent = Self.path(url.deletingLastPathComponent())
        return folders.contains { Self.path($0) == parent }
    }

    /// Deletes what an import that never finished left behind. A file that
    /// arrived after `cutoff` stays: it may be the one that opened the app,
    /// not handed over yet. When it arrived is asked of the folder, since the
    /// copy keeps the original's own dates.
    func removeLeftovers(arrivedBefore cutoff: Date) {
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.addedToDirectoryDateKey]
            )) ?? []
            for file in files {
                guard let arrived = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate,
                      arrived < cutoff else { continue }
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// iOS writes the container's path both with and without `/private`.
    private static func path(_ url: URL) -> String {
        url.resolvingSymlinksInPath().path
    }
}

/// The files Share writes to send a recording's notes: `<recording id>/<name>`,
/// a folder for each recording, so deleting one takes its files along. They
/// outlive the sheet, since the app they went to may still be reading them, and
/// go with the recording, at sign-out or at the next launch.
nonisolated struct SharedNotes {
    let root: URL

    static let app = SharedNotes(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("SharedNotes", isDirectory: true)
    )

    func write(_ notes: String, of id: UUID, named name: String) throws -> URL {
        let folder = folder(of: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try notes.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func remove(of id: UUID) {
        try? FileManager.default.removeItem(at: folder(of: id))
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: root)
    }

    private func folder(of id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }
}

/// When an imported file was recorded, from the dates written inside it.
nonisolated enum RecordedDate {
    struct Candidate {
        let date: Date?
        /// The tag as written, for one that is text.
        var text: String?
    }

    /// The first candidate that can be a recording's date. Not one in the
    /// future, not the zero a device without a clock writes, and not a bare
    /// year or day: that is a release date, and a bare year is even misread
    /// as a time today.
    static func first(of candidates: [Candidate], now: Date = Date()) -> Date? {
        candidates.first { candidate in
            guard let date = candidate.date, date <= now, date > earliest else { return false }
            guard let text = candidate.text else { return true }
            return text.count >= "2026-01-01T00:00:00".count
        }?.date
    }

    private static let earliest = Date(timeIntervalSince1970: 366 * 86_400)
}
