import Foundation

struct ConversationSavedNoticeHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ actual: String?, _ expected: String?, _ message: String) throws {
    if actual != expected {
        throw ConversationSavedNoticeHarnessFailure(
            description: "\(message): expected “\(expected ?? "nil")”, got “\(actual ?? "nil")”"
        )
    }
}

@main
struct ConversationSavedNoticeHarness {
    static func main() throws {
        try recordings()
        try files()
        print("ConversationSavedNoticeHarness passed")
    }

    static func recordings() throws {
        let plain = ConversationSavedNotice.recording(length: "12:05", trimNote: nil, videoNote: nil)
        try expect(plain.title, "Saved 12:05 to History", "the length and where it went")
        try expect(plain.detail, nil, "nothing to add")
        try expect(plain.sentence, "Saved a 12:05 recording to History.", "the iPhone's sentence")

        let full = ConversationSavedNotice.recording(
            length: "1:02:14",
            trimNote: "silence removed from 1:10:40, original kept",
            videoNote: "Screen video included."
        )
        try expect(full.title, "Saved 1:02:14 to History", "the title stays short")
        try expect(full.detail, "Silence removed from 1:10:40, original kept. Screen video included.", "two sentences under it")
        try expect(
            full.sentence,
            "Saved a 1:02:14 recording to History (silence removed from 1:10:40, original kept). Screen video included.",
            "the iPhone's sentence is as it was"
        )

        let video = ConversationSavedNotice.recording(length: "4:00", trimNote: nil, videoNote: "Screen video included.")
        try expect(video.detail, "Screen video included.", "the video alone")
        try expect(video.sentence, "Saved a 4:00 recording to History. Screen video included.", "the iPhone's, with a video")
    }

    static func files() throws {
        let plain = ConversationSavedNotice.file(named: "board.m4a", length: "42:10", trimNote: nil)
        try expect(plain.title, "Transcribed “board.m4a” (42:10) — saved to History.", "a file")
        try expect(plain.detail, nil, "nothing under it")
        try expect(plain.sentence, plain.title, "the same for the iPhone")
        let trimmed = ConversationSavedNotice.file(named: "board.m4a", length: "40:00", trimNote: "silence removed from 42:10")
        try expect(
            trimmed.sentence,
            "Transcribed “board.m4a” (40:00, silence removed from 42:10) — saved to History.",
            "a trimmed file's sentence is as it was"
        )
    }
}
