import Foundation

/// The one line everything transcribed outside dictation waits in:
/// conversations just recorded, History's Transcribe Again, and a file being
/// imported. They share `ModelRegistry`'s background engines, one instance
/// per model, so exactly one of them runs at a time, in the order asked for.
///
/// Foundation-only: `TranscriptRegenerator` runs what this says is next.
nonisolated struct TranscriptQueue: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// A conversation just recorded, filed in History ahead of its transcript.
        case conversation
        /// A recording already in History, transcribed because the user asked.
        case again
        /// An imported file, which has no History row until it is done.
        case file
    }

    struct Job: Equatable, Sendable {
        /// The History row, or for a file an id of its own.
        let id: UUID
        let kind: Kind
        /// Nil for a conversation recorded with no model selected.
        let modelID: String?
    }

    enum Phase: Equatable, Sendable {
        case waiting, running
        /// Asked to stop, with the engine still finishing. The next job waits
        /// for it: two on one engine would race its state.
        case stopping
    }

    private(set) var active: Job?
    private(set) var isStopping = false
    private(set) var waiting: [Job] = []

    var isEmpty: Bool { active == nil && waiting.isEmpty }

    func phase(of id: UUID) -> Phase? {
        if active?.id == id { return isStopping ? .stopping : .running }
        return waiting.contains { $0.id == id } ? .waiting : nil
    }

    private var jobs: [Job] { [active].compactMap { $0 } + waiting }

    var ids: Set<UUID> { Set(jobs.map(\.id)) }

    /// Recordings already in History that are being transcribed or wait to be.
    var recordingCount: Int { jobs.count { $0.kind != .file } }

    /// A model a job is using or is about to must not be deleted under it.
    func uses(modelID: String) -> Bool {
        jobs.contains { $0.modelID == modelID }
    }

    /// Puts `job` at the end of the line. False when its recording is already
    /// in it: twice would bill twice for one transcript.
    mutating func add(_ job: Job) -> Bool {
        guard phase(of: job.id) == nil else { return false }
        waiting.append(job)
        return true
    }

    /// Takes the next job off the line, or nil while one is still running
    /// (or stopping) or none waits.
    mutating func startNext() -> Job? {
        guard active == nil, !waiting.isEmpty else { return nil }
        active = waiting.removeFirst()
        return active
    }

    enum StopResult: Equatable, Sendable {
        /// It hadn't started, and is out of the line.
        case removed(Job)
        /// It is running; it leaves with `finish` once the engine returns.
        case stopping
        case notQueued
    }

    mutating func stop(_ id: UUID) -> StopResult {
        if active?.id == id {
            isStopping = true
            return .stopping
        }
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return .notQueued }
        return .removed(waiting.remove(at: index))
    }

    /// The running job has really returned. True when it had been asked to
    /// stop, which then decides how it ended whatever it came back with: an
    /// error, or a transcript that beat the stop by a moment.
    mutating func finish() -> Bool {
        defer {
            active = nil
            isStopping = false
        }
        return isStopping
    }

    // MARK: - Words

    static func title(for phase: Phase) -> String {
        switch phase {
        case .waiting: return "Waiting to transcribe"
        case .running: return "Transcribing…"
        case .stopping: return "Stopping…"
        }
    }

    /// "1 more is waiting"; nil when nothing else is.
    var waitingNote: String? {
        switch waiting.count {
        case 0: return nil
        case 1: return "1 more is waiting"
        default: return "\(waiting.count) more are waiting"
        }
    }
}
