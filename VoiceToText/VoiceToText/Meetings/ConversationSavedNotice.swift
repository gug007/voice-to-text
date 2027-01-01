import Foundation

/// What is said once a conversation or a file is in History: two lines on the
/// pane, one sentence for the iPhone, from the same facts.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone.
nonisolated struct ConversationSavedNotice: Equatable, Sendable {
    /// "Saved 1:02:14 to History".
    let title: String
    /// "Silence removed from 1:10:40, original kept. Screen video included.";
    /// nil when there is nothing to add.
    let detail: String?
    /// Both in one line, for the iPhone's status.
    let sentence: String

    /// A recorded conversation, `length` long. `trimNote` is "silence removed
    /// from 1:10:40, original kept", and `videoNote` a sentence of its own.
    static func recording(length: String, trimNote: String?, videoNote: String?) -> Self {
        let trimmed = trimNote.map { "\($0.prefix(1).uppercased())\($0.dropFirst())." }
        let detail = [trimmed, videoNote].compactMap { $0 }.joined(separator: " ")
        let saved = "Saved a \(length) recording to History\(trimNote.map { " (\($0))" } ?? "")."
        return Self(
            title: "Saved \(length) to History",
            detail: detail.isEmpty ? nil : detail,
            sentence: [saved, videoNote].compactMap { $0 }.joined(separator: " ")
        )
    }

    /// An imported file, transcribed.
    static func file(named name: String, length: String, trimNote: String?) -> Self {
        let summary = "Transcribed “\(name)” (\(length)\(trimNote.map { ", \($0)" } ?? "")) — saved to History."
        return Self(title: summary, detail: nil, sentence: summary)
    }
}
