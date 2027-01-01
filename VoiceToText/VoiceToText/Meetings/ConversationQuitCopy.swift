import Foundation

/// The words of the quit prompt over a conversation that is still recording.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone.
nonisolated enum ConversationQuitCopy {
    /// "A 42-minute conversation is still recording". Under a minute there is
    /// no length worth naming.
    static func recordingTitle(recordedSeconds: TimeInterval) -> String {
        guard recordedSeconds >= 60 else { return "A conversation is still recording" }
        let length = ConversationDiscardPolicy.lengthModifier(recordedSeconds: recordedSeconds)
        return "\(article(before: length)) \(length) conversation is still recording"
    }

    /// Says when each one quits only as far as it is true: another transcript
    /// still running, or silence being removed, comes first.
    static let recordingMessage =
        "Stop & Transcribe quits once the transcript is done. Stop & Save keeps the audio in History, to transcribe later, then quits."

    /// The alert over the save that comes before the quit. Stop & Save makes
    /// no transcript, so there it promises none.
    static func finishingMessage(transcribing: Bool) -> String {
        "VoiceToText quits as soon as everything is \(transcribing ? "transcribed and " : "")saved to History. A long recording can take a few minutes. Quit Now keeps a recorded conversation, without a transcript."
    }

    /// "An 8-minute", "An 11-hour", "An 18-minute"; "A" before any other
    /// number a recording can be long.
    private static func article(before length: String) -> String {
        ["8", "11", "18"].contains(String(length.prefix { $0.isNumber })) ? "An" : "A"
    }
}
