import Foundation
import Observation
import OSLog
import SwiftUI

/// Transcribes recordings already in History, one at a time and in the order
/// asked for (`TranscriptQueue`): a conversation just recorded, whose row is
/// filed ahead of its transcript, and any row the user asks to transcribe
/// (again) with a chosen model. An import runs itself but takes its turn here,
/// because all three share `ModelRegistry`'s background engines, one instance
/// per model, and two on one would race its internal state. Dictation has its
/// own pool and never waits.
///
/// A row without a transcript is the replace-mode case: its placeholder is
/// replaced outright and its status cleared, rather than kept as an alternate
/// beside the real text. When that attempt fails too, the row's stored reason
/// is replaced with this one, so what it says is about the model just tried,
/// not the one that failed days ago.
@Observable
@MainActor
final class TranscriptRegenerator {
    static let shared = TranscriptRegenerator()

    /// What a conversation filed ahead of its transcript says went wrong, if
    /// the app never comes back to it. See `RecordingHistoryStore.writeAheadStatus`.
    nonisolated static let writeAheadStatus = RecordingHistoryEntry.Status(
        kind: .failed,
        message: "VoiceToText closed before this conversation was transcribed."
    )

    private(set) var queue = TranscriptQueue() {
        didSet { MeetingController.shared.updateSleepActivity() }
    }
    /// How far the running job is; an import keeps its own.
    let progress = TranscriptionProgress()
    /// Why a row the user asked to transcribe got nothing new, by row, for
    /// its inline note.
    private(set) var failures: [UUID: RegenerationFailure] = [:]
    /// The model on this Mac being fetched before the running job can start,
    /// or nil once it is here (or when nothing needed fetching). A first
    /// download runs for minutes, so the row reads the registry's progress
    /// for it rather than spin with nothing to show.
    private(set) var downloadingModelID: String?

    @ObservationIgnored private var activeTask: Task<Void, Never>?
    /// The import waiting for its turn; resumed with false if it is stopped first.
    @ObservationIgnored private var importTurn: CheckedContinuation<Bool, Never>?
    private var lastFailedConversation: FailedConversation?

    struct FailedConversation: Equatable {
        let id: UUID
        let message: String
    }

    private init() {}

    /// The conversation whose transcript last failed with nobody watching.
    /// Gone once its row has a transcript, is being transcribed, or is deleted.
    var failedConversation: FailedConversation? {
        guard let failed = lastFailedConversation, queue.phase(of: failed.id) == nil,
              RecordingHistoryStore.shared.entry(failed.id)?.needsTranscript == true else { return nil }
        return failed
    }

    func dismissFailedConversation() { lastFailedConversation = nil }

    func dismissFailure(of id: UUID) { failures[id] = nil }

    // MARK: - Queueing

    /// Queues the transcript of a conversation just filed with
    /// `writeAheadStatus`. The row reads as being transcribed from here on.
    func transcribeConversation(id: UUID, modelID: String?) {
        guard queue.add(.init(id: id, kind: .conversation, modelID: modelID)) else { return }
        RecordingHistoryStore.shared.markInFlight(id)
        advance()
    }

    func regenerate(entry: RecordingHistoryEntry, modelId: String) {
        guard queue.phase(of: entry.id) == nil else { return }

        // The dictation that saved this row is still transcribing it; a second
        // request would race it for the same transcript.
        guard !RecordingHistoryStore.shared.inFlightIDs.contains(entry.id) else {
            failures[entry.id] = .init(message: "This recording is still being transcribed.", modelID: modelId)
            return
        }

        // The dictation card (or a failed Resume's banner) holds this row for
        // its Retry; both running would bill twice for one take and race to
        // fill the row, and the card would go on offering a Retry for audio
        // already transcribed here.
        guard DictationController.shared.heldTakeRowID != entry.id else {
            failures[entry.id] = .init(
                message: "The dictation card is holding this recording. Use the card, or close it first.",
                modelID: modelId
            )
            return
        }

        failures[entry.id] = nil
        if lastFailedConversation?.id == entry.id { lastFailedConversation = nil }
        guard queue.add(.init(id: entry.id, kind: .again, modelID: modelId)) else { return }
        advance()
    }

    /// Stops the job for `id`: at once if it is waiting, otherwise as soon as
    /// its engine returns, until when it reads as stopping.
    func stop(_ id: UUID) {
        switch queue.stop(id) {
        case .removed(let job) where job.kind == .file: resumeImport(false)
        case .removed(let job): settleStopped(job)
        case .stopping: activeTask?.cancel()
        case .notQueued: break
        }
    }

    // MARK: - An import's turn

    /// Waits until nothing else is being transcribed, and holds the queue from
    /// then until `endImportTurn`. False when the import was stopped while it
    /// waited; it then holds nothing.
    func waitForImportTurn(id: UUID, modelID: String?) async -> Bool {
        guard queue.add(.init(id: id, kind: .file, modelID: modelID)) else { return false }
        return await withCheckedContinuation { continuation in
            importTurn = continuation
            advance()
        }
    }

    /// The import holding the queue has really returned.
    func endImportTurn() {
        _ = queue.finish()
        advance()
    }

    private func resumeImport(_ hasTurn: Bool) {
        importTurn?.resume(returning: hasTurn)
        importTurn = nil
    }

    // MARK: - Running

    private enum Outcome {
        case text(String)
        case failed(Error)
        case notReady(afterDownload: Bool)
        case audioMissing
        /// Its row was deleted while it waited.
        case rowGone
    }

    private func advance() {
        guard let job = queue.startNext() else { return }
        guard job.kind != .file else { return resumeImport(true) }
        activeTask = Task { await run(job) }
    }

    private func run(_ job: TranscriptQueue.Job) async {
        let model = job.modelID.flatMap { ModelCatalog.openModel(for: $0) }
        let provider = model?.backend.cloudProvider
        let keySuffix = provider?.apiKeySuffix
        let outcome = await transcribe(job, model: model)
        switch outcome {
        case .text:
            CloudKeyChecks.shared.noteSuccess(provider: provider, keySuffix: keySuffix)
        case .failed(let error):
            CloudKeyChecks.shared.noteFailure(
                (error as? CloudTranscriptionError)?.cause,
                provider: provider,
                keySuffix: keySuffix
            )
        case .notReady, .audioMissing, .rowGone:
            break
        }
        progress.reset()
        activeTask = nil
        if queue.finish() {
            settleStopped(job)
        } else {
            settle(job, model: model, outcome: outcome)
        }
        advance()
    }

    private func transcribe(_ job: TranscriptQueue.Job, model: ModelDescriptor?) async -> Outcome {
        // A conversation just filed is still on its way into History.
        let store = RecordingHistoryStore.shared
        await store.waitForWrites()
        guard let entry = store.entry(job.id) else { return .rowGone }
        let url = store.audioURL(for: entry)
        guard FileManager.default.fileExists(atPath: url.path) else { return .audioMissing }
        guard let model else { return .notReady(afterDownload: false) }

        // Asked of the disk, as the model menu asks it: a model whose folder
        // a download is still filling isn't here yet either.
        let registry = ModelRegistry.shared
        let needsDownload = !model.isCloud
            && !ModelStorage.isDownloaded(model, readiness: registry.readiness(for: model.id))
        if needsDownload { downloadingModelID = model.id }
        let prepared = await registry.prepareBackgroundEngine(id: model.id)
        downloadingModelID = nil
        guard let engine = prepared else { return .notReady(afterDownload: needsDownload) }

        do {
            return .text(try await MeetingTranscriber.transcribe(
                url: url,
                engine: engine,
                corrections: TermCorrectionStore.shared.corrections,
                inParagraphs: entry.source == .meeting,
                onProgress: { [weak self] done, total in
                    // A late report must not count toward the next job.
                    guard let self, self.queue.phase(of: job.id) == .running else { return }
                    self.progress.note(completed: done, total: total)
                },
                onFixes: { TermCorrectionStore.shared.noteFixes($0) }
            ))
        } catch {
            return .failed(error)
        }
    }

    // MARK: - Settling

    private func settleStopped(_ job: TranscriptQueue.Job) {
        AppLog.history.notice("Transcription stopped by the user")
        // Any other row keeps the transcript, or the reason, it had.
        guard job.kind == .conversation else { return }
        let store = RecordingHistoryStore.shared
        store.updateFailedStatus(id: job.id, status: .savedForLater)
        store.endInFlight(job.id)
    }

    private func settle(_ job: TranscriptQueue.Job, model: ModelDescriptor?, outcome: Outcome) {
        // The provider answered, so its balance isn't empty, even when what
        // it heard was silence.
        if case .text = outcome { CloudCreditStatus.shared.noteSuccess(provider: model?.backend.cloudProvider) }
        if job.kind == .conversation {
            settleConversation(job.id, model: model, outcome: outcome)
        } else {
            settleAgain(job.id, model: model, outcome: outcome)
        }
    }

    private func settleConversation(_ id: UUID, model: ModelDescriptor?, outcome: Outcome) {
        let store = RecordingHistoryStore.shared
        defer { store.endInFlight(id) }
        let issue: MeetingTranscriptionIssue
        var message: String?
        switch outcome {
        case .rowGone:
            return
        case .text(let text):
            store.resolveFailedTranscript(id: id, transcript: RecordingHistoryEntry.storedTranscript(text).text, model: model)
            return
        case .failed(let error):
            CloudCreditStatus.shared.noteFailure(TranscriptionFailure.classify(error), provider: model?.backend.cloudProvider)
            issue = .failed(error, provider: model?.backend.cloudProvider?.displayName)
        case .notReady:
            issue = MeetingController.unavailableModelIssue(model)
        case .audioMissing:
            // It never landed, so it is still where launch recovery looks.
            issue = .failed(reason: "The audio couldn't be moved into History.")
            message = "Couldn't transcribe the conversation: its audio couldn't be moved into History. VoiceToText will try to recover it the next time it opens."
        }
        AppLog.history.error("Conversation transcription failed: \(issue.historyReason ?? "", privacy: .public)")
        store.updateFailedStatus(id: id, status: .init(kind: .failed, message: issue.historyReason ?? ""))
        // Nobody asked to see this: the user is in another app, maybe in the
        // next call. The menu bar, the row and the pane carry it.
        let failed = FailedConversation(id: id, message: message ?? issue.message())
        lastFailedConversation = failed
        RecentFailures.shared.record(failed.message)
        AccessibilityNotification.Announcement(failed.message).post()
    }

    private func settleAgain(_ id: UUID, model: ModelDescriptor?, outcome: Outcome) {
        let store = RecordingHistoryStore.shared
        guard let model, let entry = store.entry(id) else { return }
        switch outcome {
        case .rowGone:
            return
        case .text(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                failures[id] = .init(message: "No speech was detected with \(model.displayName).", modelID: model.id)
                return
            }
            // Decided by the store's current copy: a retry from the dictation
            // card may have filled the transcript in while this one ran, and
            // then this is an ordinary regeneration.
            if !store.resolveFailedTranscript(id: id, transcript: trimmed, model: model) {
                store.addRegeneratedTranscript(id: id, transcript: trimmed, model: model)
            }
        case .failed(let error):
            recordFailure(error, entry: entry, model: model)
        case .notReady(let afterDownload):
            failures[id] = Self.notReady(model, afterDownload: afterDownload, hasTranscript: !entry.transcriptIsPlaceholder)
        case .audioMissing:
            failures[id] = .init(message: "The audio for this recording is missing.", modelID: model.id)
        }
    }

    /// A row that already has a transcript keeps it and only hears why the
    /// regeneration didn't land. A row still waiting for one gets its stored
    /// reason replaced — classified the way the dictation card classifies a
    /// failure, so an empty balance says so rather than echoing the
    /// provider's raw error. "Waiting for one" includes an older build's
    /// conversation saved with only a placeholder and no status
    /// (`transcriptIsPlaceholder`), which then gets the reason it never had.
    /// `updateFailedStatus` is a no-op when the transcript was filled in
    /// meanwhile, which is then the case it tells.
    ///
    /// An empty balance also flags the provider, as a refused dictation does,
    /// so every row it failed leads with the model on this Mac.
    private func recordFailure(_ error: Error, entry: RecordingHistoryEntry, model: ModelDescriptor) {
        let classified = TranscriptionFailure.classify(error)
        CloudCreditStatus.shared.noteFailure(classified, provider: model.backend.cloudProvider)
        let provider = model.backend.cloudProvider?.displayName
        let status = RecordingHistoryEntry.Status(
            kind: .failed,
            message: classified.message(provider: provider, fallback: Self.statusFallback(for: error))
        )
        let stillWaits = entry.transcriptIsPlaceholder
            && RecordingHistoryStore.shared.updateFailedStatus(id: entry.id, status: status)
        failures[entry.id] = .refused(
            classified,
            provider: model.backend.cloudProvider,
            description: error.localizedDescription,
            modelID: model.id,
            hasTranscript: !stillWaits
        )
    }

    /// The reason stored on the row, in the shape a failed dictation stores
    /// it, so a row reads the same whichever path last failed it.
    private static func statusFallback(for error: Error) -> String {
        if error is TranscriptionEngineError || error is CloudTranscriptionError {
            return error.localizedDescription
        }
        return "Transcription failed: \(error.localizedDescription)"
    }

    /// A cloud model is ready exactly when its provider has a key, so a
    /// missing key is named as one. A model this regeneration had to fetch
    /// failed in its download if it still isn't on disk, and otherwise in
    /// the load after it — told apart by asking the disk again, so a load
    /// that failed doesn't blame the connection. Either says why when the
    /// registry knows.
    private static func notReady(_ model: ModelDescriptor, afterDownload: Bool, hasTranscript: Bool) -> RegenerationFailure {
        if let provider = model.backend.cloudProvider, !provider.hasAPIKey {
            return .needsKey(
                provider, modelID: model.id, modelName: model.sectionedDisplayName, hasTranscript: hasTranscript
            )
        }
        func failed(_ message: String) -> RegenerationFailure {
            RegenerationFailure(message: message, modelID: model.id, remedy: .tryAgain)
        }
        if afterDownload {
            let readiness = ModelRegistry.shared.readiness(for: model.id)
            var reason: String?
            if case .failed(let message) = readiness { reason = message }
            guard ModelStorage.isDownloaded(model, readiness: readiness) else {
                return failed(FailureCardCopy.downloadFailed(modelName: model.displayName, reason: reason))
            }
            return failed(FailureCardCopy.loadFailed(modelName: model.displayName, reason: reason))
        }
        return failed("\(model.displayName) isn't ready. Check it in Models.")
    }
}
