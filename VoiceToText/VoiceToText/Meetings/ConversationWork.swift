import Foundation

/// What conversations are busy with, and the two different things that being
/// busy means. The recorder can be free while transcripts still run, so what
/// starts a conversation and what quits the app must not ask the same question.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone;
/// `MeetingController` fills it in from its state.
nonisolated struct ConversationWork: Equatable {
    enum Recorder: Equatable {
        case free, recording
        /// A finished recording is being filed, or a file imported.
        case saving, importing
    }

    var recorder: Recorder
    /// A start, stop or discard is mid-flight, whatever `recorder` says.
    var isTransitioning = false
    /// Transcripts are running or waiting for conversations already filed.
    var hasTranscripts = false

    /// Whether a new conversation or file can't be taken: what gates anything
    /// that would start one, from the shortcut to the iPhone.
    var isRecorderBusy: Bool { isTransitioning || recorder != .free }

    /// Whether anything is left that quitting, an update or sleep would cut off.
    var isPending: Bool { isRecorderBusy || hasTranscripts }

    /// Whether the work under way has already taken its transcription model. A
    /// recording takes it as it stops, so until then the pick can change; an
    /// import takes it as it starts.
    var holdsModel: Bool { recorder == .saving || recorder == .importing }

    var hotkeyState: MeetingHotkeyState {
        if isTransitioning { return .busy }
        switch recorder {
        case .free: return .idle
        case .recording: return .recording
        case .saving, .importing: return .busy
        }
    }
}
