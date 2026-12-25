import Foundation

/// The Macs' conversations downloaded to play here: `<mac id>/<id>.m4a`, a
/// folder for each Mac so one Mac's list never clears another's audio.
nonisolated struct MacAudioCache {
    let root: URL

    func url(for id: UUID, on macID: String) -> URL {
        folder(for: macID).appendingPathComponent("\(id.uuidString).m4a")
    }

    func ids(on macID: String) -> Set<UUID> {
        Self.ids(in: folder(for: macID))
    }

    /// Deletes the audio of `cached` recordings the Mac's list no longer has.
    /// `cached` is read before asking for the list, so audio downloaded while
    /// the reply was on its way isn't judged by it.
    func removeUnlisted(_ cached: Set<UUID>, listed: Set<UUID>, inUse: Set<UUID>, on macID: String) {
        for id in cached.subtracting(listed).subtracting(inUse) {
            try? FileManager.default.removeItem(at: url(for: id, on: macID))
        }
    }

    /// Deletes the folders of Macs that are no longer on the account. One
    /// holding audio in use stays for a later call. No Macs at all deletes
    /// nothing: that is also what the account looks like until the app has
    /// connected, each time it opens.
    func removeMacs(except macIDs: Set<String>, inUse: Set<UUID>) {
        guard !macIDs.isEmpty else { return }
        let kept = Set(macIDs.map(Self.folderName))
        for entry in contents() where entry.isFolder && !kept.contains(entry.url.lastPathComponent) {
            guard Self.ids(in: entry.url).isDisjoint(with: inUse) else { continue }
            try? FileManager.default.removeItem(at: entry.url)
        }
    }

    /// Deletes files lying outside any Mac's folder: earlier versions kept
    /// them all together, with nothing to say which Mac each came from.
    func removeUnsorted() {
        for entry in contents() where !entry.isFolder {
            try? FileManager.default.removeItem(at: entry.url)
        }
    }

    private func folder(for macID: String) -> URL {
        root.appendingPathComponent(Self.folderName(macID), isDirectory: true)
    }

    /// The id comes from outside, so nothing in it can name another folder.
    private static func folderName(_ macID: String) -> String {
        macID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    private func contents() -> [(url: URL, isFolder: Bool)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return urls.map { ($0, (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true) }
    }

    private static func ids(in folder: URL) -> Set<UUID> {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return Set(files.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
    }
}
