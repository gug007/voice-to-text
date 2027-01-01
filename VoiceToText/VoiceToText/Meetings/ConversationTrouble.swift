import Foundation

/// What a conversation's warning triangle in the menu bar is about, as the
/// menu's own row names it. The Conversations pane, where the row leads, has
/// the whole story.
///
/// Foundation-only and `nonisolated`, so a harness compiles it standalone.
nonisolated enum ConversationTrouble: Equatable, Sendable {
    /// A recording or an imported file is in History without its transcript.
    case notTranscribed
    /// Anything else: one that couldn't start, was cut short, had nothing to
    /// transcribe or couldn't be saved. No recording is waiting for a
    /// transcript, so the row mustn't send anyone looking for one.
    case other

    /// `untranscribedReason` is why the recording of the error on the pane has
    /// no transcript, nil without one; `transcriptFailed` is whether one filed
    /// earlier failed in the background.
    init(untranscribedReason: String?, transcriptFailed: Bool) {
        self = transcriptFailed || untranscribedReason != nil ? .notTranscribed : .other
    }

    var menuTitle: String {
        switch self {
        case .notTranscribed: return "Conversation Not Transcribed…"
        case .other: return "Conversation Needs Attention…"
        }
    }
}
