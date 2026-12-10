import Foundation

/// What Discard on a recording conversation asks first, and how long its Undo
/// lasts. Discard stops the capture at once; the audio is only deleted when
/// the Undo window lapses.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone.
nonisolated enum ConversationDiscardPolicy {
    /// How long a discarded recording waits for Undo. Twice History's own
    /// window: a conversation is often an hour that can't be had again.
    static let undoSeconds: TimeInterval = 10

    /// Past this, Discard asks first, naming the length; under it, the Undo
    /// is enough.
    static let confirmationThreshold: TimeInterval = 5 * 60

    static func needsConfirmation(recordedSeconds: TimeInterval) -> Bool {
        recordedSeconds > confirmationThreshold
    }

    /// "Discard this 42-minute recording?"
    static func confirmationTitle(recordedSeconds: TimeInterval) -> String {
        "Discard this \(lengthModifier(recordedSeconds: recordedSeconds)) recording?"
    }

    static var confirmationMessage: String {
        "It stops recording now and is deleted after \(Int(undoSeconds)) seconds, unless you undo."
    }

    /// The length as it goes before "recording", in whole minutes counted
    /// down: "42-minute", "1-hour", "1-hour 12-minute".
    static func lengthModifier(recordedSeconds: TimeInterval) -> String {
        let minutes = Int(max(0, recordedSeconds)) / 60
        let hours = minutes / 60
        let rest = minutes % 60
        guard hours > 0 else { return "\(minutes)-minute" }
        return rest == 0 ? "\(hours)-hour" : "\(hours)-hour \(rest)-minute"
    }
}
