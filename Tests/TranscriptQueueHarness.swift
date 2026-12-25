import Foundation

struct TranscriptQueueHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw TranscriptQueueHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private func job(_ kind: TranscriptQueue.Kind, model: String? = "parakeet") -> TranscriptQueue.Job {
    .init(id: UUID(), kind: kind, modelID: model)
}

/// One transcription at a time, in the order asked for, and what stopping one
/// does to it and to the next.
@main
struct TranscriptQueueHarness {
    static func main() throws {
        try runsOneAtATimeInOrder()
        try refusesTheSameRecordingTwice()
        try importTakesItsTurn()
        try stoppingWaitsForTheEngine()
        try stoppingOneThatWaitsTakesItOut()
        try aStopDecidesHowItEnded()
        try knowsWhatIsInUse()
        try words()
        print("Transcript queue harness passed")
    }

    static func runsOneAtATimeInOrder() throws {
        var queue = TranscriptQueue()
        try expect(queue.isEmpty, true, "a new queue has no work")
        try expect(queue.startNext(), nil, "and nothing to start")
        let first = job(.conversation), second = job(.again), third = job(.conversation)
        for next in [first, second, third] { try expect(queue.add(next), true, "each is taken") }
        try expect(queue.phase(of: first.id), .waiting, "nothing runs until it is started")
        try expect(queue.startNext(), first, "first in, first out")
        try expect(queue.startNext(), nil, "one at a time")
        try expect(queue.phase(of: first.id), .running, "the first runs")
        try expect(queue.phase(of: second.id), .waiting, "the second waits")
        try expect(queue.finish(), false, "it ended by itself")
        try expect(queue.phase(of: first.id), nil, "and left")
        try expect(queue.startNext(), second, "Transcribe Again keeps its place between two conversations")
        _ = queue.finish()
        try expect(queue.startNext(), third, "then the third")
        try expect(queue.isEmpty, false, "the last one still running is work")
        _ = queue.finish()
        try expect(queue.isEmpty, true, "all done")
    }

    static func refusesTheSameRecordingTwice() throws {
        var queue = TranscriptQueue()
        let only = job(.conversation)
        let again = TranscriptQueue.Job(id: only.id, kind: .again, modelID: "whisper")
        _ = queue.add(only)
        try expect(queue.add(again), false, "not while it waits")
        _ = queue.startNext()
        try expect(queue.add(again), false, "not while it runs")
        _ = queue.stop(only.id)
        try expect(queue.add(again), false, "not while it stops")
        _ = queue.finish()
        try expect(queue.add(again), true, "but afterwards")
    }

    static func importTakesItsTurn() throws {
        let call = job(.conversation), file = job(.file)
        var queue = TranscriptQueue()
        _ = queue.add(call)
        _ = queue.startNext()
        _ = queue.add(file)
        try expect(queue.startNext(), nil, "a file waits for the transcript before it")
        _ = queue.finish()
        try expect(queue.startNext(), file, "and then has its turn")

        var other = TranscriptQueue()
        _ = other.add(file)
        _ = other.startNext()
        _ = other.add(call)
        try expect(other.startNext(), nil, "a call waits for the file before it")
    }

    static func stoppingWaitsForTheEngine() throws {
        var queue = TranscriptQueue()
        let first = job(.conversation), second = job(.conversation)
        _ = queue.add(first)
        _ = queue.add(second)
        _ = queue.startNext()
        try expect(queue.stop(first.id), .stopping, "a running one is asked to stop")
        try expect(queue.phase(of: first.id), .stopping, "and says so")
        try expect(queue.startNext(), nil, "the next one waits until the engine has returned")
        try expect(queue.stop(first.id), .stopping, "stopping twice changes nothing")
        _ = queue.finish()
        try expect(queue.startNext(), second, "then it starts")
        try expect(queue.phase(of: second.id), .running, "without inheriting the stop")
    }

    static func stoppingOneThatWaitsTakesItOut() throws {
        var queue = TranscriptQueue()
        let first = job(.conversation), second = job(.again), third = job(.file)
        for next in [first, second, third] { _ = queue.add(next) }
        _ = queue.startNext()
        try expect(queue.stop(second.id), .removed(second), "a waiting one leaves at once")
        try expect(queue.phase(of: first.id), .running, "and the running one goes on")
        _ = queue.finish()
        try expect(queue.startNext(), third, "the rest keep their order")
        try expect(queue.stop(UUID()), .notQueued, "a stranger is nobody's job")
    }

    static func aStopDecidesHowItEnded() throws {
        var queue = TranscriptQueue()
        let only = job(.conversation)
        _ = queue.add(only)
        _ = queue.startNext()
        _ = queue.stop(only.id)
        try expect(queue.finish(), true, "whatever the engine came back with, it was stopped")
        _ = queue.add(only)
        _ = queue.startNext()
        try expect(queue.finish(), false, "and the next try isn't")
    }

    static func knowsWhatIsInUse() throws {
        var queue = TranscriptQueue()
        let call = job(.conversation, model: "parakeet"), file = job(.file, model: "whisper")
        _ = queue.add(call)
        _ = queue.add(file)
        _ = queue.add(job(.conversation, model: nil))
        _ = queue.startNext()
        try expect(queue.uses(modelID: "parakeet"), true, "the running one's model")
        try expect(queue.uses(modelID: "whisper"), true, "a waiting one's model")
        try expect(queue.uses(modelID: "groq"), false, "nobody's model")
        try expect(queue.recordingCount, 2, "a file isn't a recording in History")
        try expect(queue.ids.isSuperset(of: [call.id, file.id]), true, "running and waiting alike")
        _ = queue.finish()
        try expect(queue.uses(modelID: "parakeet"), false, "free once it is done")
    }

    static func words() throws {
        try expect(TranscriptQueue.title(for: .waiting), "Waiting to transcribe", "waiting")
        try expect(TranscriptQueue.title(for: .running), "Transcribing…", "running")
        try expect(TranscriptQueue.title(for: .stopping), "Stopping…", "stopping")
        var queue = TranscriptQueue()
        for _ in 0..<3 { _ = queue.add(job(.conversation)) }
        _ = queue.startNext()
        try expect(queue.waitingNote, "2 more are waiting", "two behind it")
        _ = queue.stop(queue.waiting[0].id)
        try expect(queue.waitingNote, "1 more is waiting", "one behind it")
        _ = queue.stop(queue.waiting[0].id)
        try expect(queue.waitingNote, nil, "none")
    }
}
