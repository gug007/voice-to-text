import Foundation

struct SharedFileHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw SharedFileHarnessFailure(description: message)
    }
}

private func date(_ text: String) -> Date {
    ISO8601DateFormatter().date(from: text)!
}

@main
struct SharedFileHarness {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("shared-file-harness-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = SharedInbox(
            documents: root.appendingPathComponent("Documents", isDirectory: true),
            temporary: root.appendingPathComponent("tmp", isDirectory: true)
        )
        try knowsItsOwnCopies(inbox)
        try cleansOnlyWhatIsOld(inbox)
        try sharedNotesGoWithTheRecording(SharedNotes(root: root.appendingPathComponent("SharedNotes", isDirectory: true)))
        try datesARecording()
        print("Shared file harness passed")
    }

    private static func write(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: url)
        return url
    }

    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    private static func knowsItsOwnCopies(_ inbox: SharedInbox) throws {
        let shared = try write(inbox.documents.appendingPathComponent("Inbox/Memo.m4a"))
        let temporary = try write(inbox.temporary.appendingPathComponent("com.example.app-Inbox/Memo.m4a"))
        let own = try write(inbox.documents.appendingPathComponent("Memo.m4a"))
        let scratch = try write(inbox.temporary.appendingPathComponent("Memo.m4a"))
        let someoneElses = try write(inbox.documents.deletingLastPathComponent().appendingPathComponent("iCloud/Inbox/Memo.m4a"))
        try expect(inbox.holds(shared), "a copy in Documents/Inbox")
        try expect(inbox.holds(temporary), "a copy in tmp/<bundle id>-Inbox")
        try expect(!inbox.holds(own), "a file beside the inbox is not a copy")
        try expect(!inbox.holds(scratch), "a file loose in tmp is not a copy")
        try expect(!inbox.holds(someoneElses), "a folder of the user's own called Inbox is never deleted from")

        let link = inbox.documents.deletingLastPathComponent().appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: inbox.documents)
        try expect(inbox.holds(link.appendingPathComponent("Inbox/Memo.m4a")), "the same folder by its other path")
    }

    private static func cleansOnlyWhatIsOld(_ inbox: SharedInbox) throws {
        let shared = inbox.documents.appendingPathComponent("Inbox/Memo.m4a")
        let temporary = inbox.temporary.appendingPathComponent("com.example.app-Inbox/Memo.m4a")
        let own = inbox.documents.appendingPathComponent("Memo.m4a")
        let scratch = inbox.temporary.appendingPathComponent("Memo.m4a")
        let lastYear = Date(timeIntervalSinceNow: -365 * 86_400)
        try FileManager.default.setAttributes([.creationDate: lastYear, .modificationDate: lastYear], ofItemAtPath: shared.path)

        inbox.removeLeftovers(arrivedBefore: Date(timeIntervalSinceNow: -600))
        try expect(exists(shared), "a file shared just now stays, however old the recording is")
        try expect(exists(temporary), "a file shared just now stays")

        inbox.removeLeftovers(arrivedBefore: Date(timeIntervalSinceNow: 600))
        try expect(!exists(shared), "a leftover in Documents/Inbox goes")
        try expect(!exists(temporary), "a leftover in tmp goes")
        try expect(exists(own) && exists(scratch), "files outside the inbox stay")
    }

    private static func sharedNotesGoWithTheRecording(_ shared: SharedNotes) throws {
        let deleted = UUID(), kept = UUID()
        shared.remove(of: deleted)
        shared.removeAll()

        let name = "Today at 09.30.txt"
        let first = try shared.write("First", of: deleted, named: name)
        let second = try shared.write("Second", of: kept, named: name)
        let markdown = try shared.write("# First", of: deleted, named: "Today at 09.30.md")
        try expect(first.lastPathComponent == name, "the file goes out under the recording's name")
        try expect(try String(contentsOf: first, encoding: .utf8) == "First", "two recordings of one name don't share a file")
        _ = try shared.write("First, again", of: deleted, named: name)
        try expect(try String(contentsOf: first, encoding: .utf8) == "First, again", "other parts picked replace the file")

        shared.remove(of: deleted)
        try expect(!exists(first) && !exists(markdown), "every file of a deleted recording goes with it")
        try expect(exists(second), "and nobody else's")

        let loose = try write(shared.root.appendingPathComponent("Yesterday at 18.00.txt"))
        shared.removeAll()
        try expect(!exists(second) && !exists(loose), "launch removes the rest, and what earlier versions wrote")
        _ = try shared.write("Later", of: kept, named: name)
        try expect(exists(second), "sharing works after that")
    }

    private static func datesARecording() throws {
        let now = date("2026-12-25T12:00:00Z")
        let tagged = date("2026-12-20T09:15:00Z")
        let container = date("2026-12-24T18:00:00Z")
        let first = { (candidates: [RecordedDate.Candidate]) in RecordedDate.first(of: candidates, now: now) }

        try expect(
            first([.init(date: tagged, text: "2026-12-20T09:15:00Z"), .init(date: container)]) == tagged,
            "the written tag beats the file's own creation date"
        )
        try expect(first([.init(date: container)]) == container, "the creation date alone")
        try expect(
            first([.init(date: date("2026-12-25T09:00:00Z"), text: "2019"), .init(date: container)]) == container,
            "a bare year is skipped"
        )
        try expect(
            first([.init(date: date("2019-05-03T00:00:00Z"), text: "2019-05-03"), .init(date: container)]) == container,
            "a bare day is skipped"
        )
        try expect(first([.init(date: nil, text: "yesterday"), .init(date: container)]) == container, "an unreadable tag is skipped")
        try expect(first([.init(date: date("2036-01-01T00:00:00Z"))]) == nil, "never in the future")
        try expect(first([.init(date: date("1970-01-01T00:00:00Z"))]) == nil, "1970 is a clock that was never set")
        try expect(first([.init(date: date("1904-01-01T00:00:00Z"))]) == nil, "1904 is an empty field")
        try expect(first([]) == nil, "nothing written")
    }
}
