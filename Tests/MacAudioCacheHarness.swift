import Foundation

struct MacAudioCacheHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw MacAudioCacheHarnessFailure(description: message)
    }
}

@main
struct MacAudioCacheHarness {
    static func main() throws {
        try removesWhatTheMacNoLongerLists()
        try keepsWhatArrivedDuringTheRefresh()
        try removesAMacWithItsFolder()
        try dropsTheOldFlatFiles()
        try staysInsideItsFolder()
        print("Mac audio cache harness passed")
    }

    private static func withCache(_ body: (MacAudioCache) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mac-audio-harness-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(MacAudioCache(root: root.appendingPathComponent("MacAudio", isDirectory: true)))
    }

    @discardableResult
    private static func store(_ cache: MacAudioCache, on macID: String) throws -> UUID {
        let id = UUID()
        try write(cache.url(for: id, on: macID))
        return id
    }

    private static func write(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: url)
    }

    private static func removesWhatTheMacNoLongerLists() throws {
        try withCache { cache in
            let listed = try store(cache, on: "studio")
            let deleted = try store(cache, on: "studio")
            let playing = try store(cache, on: "studio")
            let other = try store(cache, on: "laptop")
            try expect(cache.ids(on: "studio") == [listed, deleted, playing], "reads back what it holds")
            cache.removeUnlisted(cache.ids(on: "studio"), listed: [listed], inUse: [playing], on: "studio")
            try expect(cache.ids(on: "studio") == [listed, playing], "only the deleted recording's audio goes")
            try expect(cache.ids(on: "laptop") == [other], "another Mac's audio isn't judged by this Mac's list")
            cache.removeUnlisted(cache.ids(on: "studio"), listed: [listed], inUse: [], on: "studio")
            try expect(cache.ids(on: "studio") == [listed], "it goes at a later refresh, once closed")
        }
    }

    private static func keepsWhatArrivedDuringTheRefresh() throws {
        try withCache { cache in
            let before = cache.ids(on: "studio")
            let new = try store(cache, on: "studio")
            cache.removeUnlisted(before, listed: [], inUse: [], on: "studio")
            try expect(cache.ids(on: "studio") == [new], "audio newer than the list stays")
        }
    }

    private static func removesAMacWithItsFolder() throws {
        try withCache { cache in
            let kept = try store(cache, on: "studio")
            let gone = try store(cache, on: "laptop")
            cache.removeMacs(except: ["studio"], inUse: [gone])
            try expect(cache.ids(on: "laptop") == [gone], "a folder with audio playing waits")
            cache.removeMacs(except: ["studio"], inUse: [])
            try expect(cache.ids(on: "studio") == [kept], "the other Mac keeps its audio")
            let folders = try FileManager.default.contentsOfDirectory(atPath: cache.root.path)
            try expect(folders == ["studio"], "the folder goes too, got \(folders)")
            cache.removeMacs(except: [], inUse: [])
            try expect(cache.ids(on: "studio") == [kept], "not connected yet deletes nothing")
        }
    }

    private static func dropsTheOldFlatFiles() throws {
        try withCache { cache in
            cache.removeUnsorted()
            let kept = try store(cache, on: "studio")
            try write(cache.root.appendingPathComponent("\(UUID().uuidString).m4a"))
            cache.removeUnsorted()
            let left = try FileManager.default.contentsOfDirectory(atPath: cache.root.path)
            try expect(left == ["studio"], "only the Mac's folder is left, got \(left)")
            try expect(cache.ids(on: "studio") == [kept], "what is in it stays")
        }
    }

    private static func staysInsideItsFolder() throws {
        try withCache { cache in
            let id = UUID()
            for macID in ["../escape", "..", "a/b", "nAbC123CNTRL"] {
                let url = cache.url(for: id, on: macID)
                try expect(
                    url.standardizedFileURL.deletingLastPathComponent().deletingLastPathComponent().path
                        == cache.root.standardizedFileURL.path,
                    "\(macID) is one folder inside the cache, got \(url.path)"
                )
                try write(url)
                try expect(cache.ids(on: macID) == [id], "\(macID) reads back")
            }
            cache.removeMacs(except: ["../escape", "..", "a/b", "nAbC123CNTRL"], inUse: [])
            try expect(cache.ids(on: "a/b") == [id], "an unusual id still matches its own folder")
        }
    }
}
