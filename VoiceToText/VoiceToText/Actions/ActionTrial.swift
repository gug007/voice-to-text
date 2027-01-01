import Foundation
import Observation
import OSLog

/// "Try It" in the action editor: runs the instruction as typed on the last
/// dictation and holds what came back. Nothing else hears of it: the result
/// isn't pasted, copied or filed, and the action needn't be saved.
@Observable
@MainActor
final class ActionTrial {
    enum Outcome: Equatable {
        case text(String)
        case failed(String)
    }

    /// Of the last finished run; the next one replaces it.
    private(set) var outcome: Outcome?
    private(set) var isRunning = false

    @ObservationIgnored private var task: Task<Void, Never>?

    /// The newest dictation with a transcript, the text an action would run on.
    static var lastDictation: String? {
        RecordingHistoryStore.shared.entries.first {
            ($0.source ?? .dictation) == .dictation && !$0.transcriptIsPlaceholder
                && !$0.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }?.transcript
    }

    static var obstacle: ActionTrialCopy.Obstacle? {
        ActionTrialCopy.obstacle(
            hasKey: CloudProvider.openAI.hasAPIKey,
            hasDictation: lastDictation != nil,
            savesDictations: RecordingHistoryStore.shared.isEnabled
        )
    }

    func run(instruction: String, onFinish: @escaping @MainActor (Outcome) -> Void) {
        guard !isRunning, let dictation = Self.lastDictation else { return }
        isRunning = true
        let keySuffix = CloudProvider.openAI.apiKeySuffix
        task = Task {
            let outcome: Outcome
            do {
                outcome = .text(try await ActionRunner.run(instruction: instruction, on: dictation))
                CloudKeyChecks.shared.noteSuccess(provider: .openAI, keySuffix: keySuffix)
            } catch is CancellationError {
                return
            } catch {
                AppLog.dictation.error("Action trial failed: \(error.localizedDescription)")
                CloudKeyChecks.shared.noteFailure(
                    (error as? ActionRequestError)?.cause,
                    provider: .openAI,
                    keySuffix: keySuffix
                )
                outcome = .failed(ActionTrialCopy.failure(error))
            }
            guard !Task.isCancelled else { return }
            isRunning = false
            self.outcome = outcome
            onFinish(outcome)
        }
    }

    /// The editor closed: the answer has nowhere to go.
    func cancel() {
        task?.cancel()
        task = nil
        isRunning = false
    }
}
