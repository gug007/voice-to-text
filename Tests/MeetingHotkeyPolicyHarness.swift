import Foundation

struct MeetingPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(
    _ actual: MeetingHotkeyAction,
    _ expected: MeetingHotkeyAction,
    _ message: String
) throws {
    if actual != expected {
        throw MeetingPolicyHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

@main
struct MeetingHotkeyPolicyHarness {
    static func main() throws {
        try expect(
            MeetingHotkeyPolicy.action(state: .idle),
            .start,
            "press starts a conversation from idle"
        )
        try expect(
            MeetingHotkeyPolicy.action(state: .recording),
            .stopAndTranscribe,
            "press stops and transcribes while recording"
        )
        try expect(
            MeetingHotkeyPolicy.action(state: .busy),
            .none,
            "press is swallowed while saving, importing or mid-transition"
        )
        try recorderIsFreeWhileATranscriptRuns()
        try aRecordingLeavesItsModelOpen()
        print("Meeting hotkey policy harness passed")
    }

    /// The two meanings of busy: what may start, and what quitting cuts off.
    static func recorderIsFreeWhileATranscriptRuns() throws {
        func check(_ work: ConversationWork, busy: Bool, pending: Bool, press: MeetingHotkeyAction, _ what: String) throws {
            guard work.isRecorderBusy == busy else {
                throw MeetingPolicyHarnessFailure(description: "\(what): recorder busy should be \(busy)")
            }
            guard work.isPending == pending else {
                throw MeetingPolicyHarnessFailure(description: "\(what): work pending should be \(pending)")
            }
            try expect(MeetingHotkeyPolicy.action(state: work.hotkeyState), press, "a press while \(what)")
        }
        try check(.init(recorder: .free), busy: false, pending: false, press: .start, "nothing runs")
        try check(.init(recorder: .free, hasTranscripts: true), busy: false, pending: true, press: .start, "the last call transcribes")
        try check(.init(recorder: .recording), busy: true, pending: true, press: .stopAndTranscribe, "recording")
        try check(.init(recorder: .recording, hasTranscripts: true), busy: true, pending: true, press: .stopAndTranscribe, "recording the next call")
        try check(.init(recorder: .saving), busy: true, pending: true, press: .none, "a recording is saved")
        try check(.init(recorder: .importing), busy: true, pending: true, press: .none, "a file is imported")
        try check(.init(recorder: .free, isTransitioning: true), busy: true, pending: true, press: .none, "a recording starts")
        try check(.init(recorder: .recording, isTransitioning: true), busy: true, pending: true, press: .none, "a recording stops")
    }

    /// A recording takes its model as it stops, an import as it starts.
    static func aRecordingLeavesItsModelOpen() throws {
        for (work, holds) in [
            (ConversationWork(recorder: .free), false),
            (ConversationWork(recorder: .free, isTransitioning: true), false),
            (ConversationWork(recorder: .free, hasTranscripts: true), false),
            (ConversationWork(recorder: .recording), false),
            (ConversationWork(recorder: .saving, isTransitioning: true), true),
            (ConversationWork(recorder: .importing, isTransitioning: true), true),
        ] where work.holdsModel != holds {
            throw MeetingPolicyHarnessFailure(description: "\(work): the model should be \(holds ? "held" : "free to change")")
        }
    }
}
