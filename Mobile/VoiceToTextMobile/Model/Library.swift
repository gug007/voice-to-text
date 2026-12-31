import AVFoundation
import Foundation
import Observation
import OSLog

@Observable
final class Library {
    static let shared = Library()

    private(set) var entries: [RecordingHistoryEntry] = []
    private(set) var saveError: String?
    private var passthrough: [HistoryIndexCodec.PassthroughRow] = []

    /// Recordings deleted from the list but still on disk and in the index
    /// for a few seconds, so Undo can bring them back. One at a time, as on
    /// the Mac: a new deletion commits the one before it.
    struct PendingDeletion: Equatable {
        let ids: [UUID]
        let deadline: Date
        let window: TimeInterval
    }

    private(set) var pendingDeletion: PendingDeletion?
    @ObservationIgnored private var deletionCommit: Task<Void, Never>?
    static let undoWindow: TimeInterval = 5

    static let waitingStatus = RecordingHistoryEntry.Status(kind: .failed, message: "Waiting to be transcribed.")
    static let modelName = "Parakeet TDT v3"
    static let modelId = "parakeet-tdt-v3"

    nonisolated static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("History", isDirectory: true)
    }

    private nonisolated static var indexURL: URL {
        directory.appendingPathComponent("index.json")
    }

    private init() {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        load()
        recoverOrphans()
    }

    func entry(id: UUID) -> RecordingHistoryEntry? {
        entries.first { $0.id == id }
    }

    /// What the list shows: every entry except the ones waiting out Undo.
    var visibleEntries: [RecordingHistoryEntry] {
        guard let pending = pendingDeletion else { return entries }
        return entries.filter { !pending.ids.contains($0.id) }
    }

    func audioURL(for entry: RecordingHistoryEntry) -> URL {
        Self.directory.appendingPathComponent(entry.audioFileName)
    }

    nonisolated static func newAudioURL(id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).wav")
    }

    @discardableResult
    func addPending(
        id: UUID,
        durationSeconds: Double,
        createdAt: Date = Date(),
        status: RecordingHistoryEntry.Status = Library.waitingStatus,
        markers: [Double] = [],
        sourceFileName: String? = nil
    ) -> RecordingHistoryEntry {
        let entry = RecordingHistoryEntry(
            id: id,
            createdAt: createdAt,
            transcript: RecordingHistoryEntry.placeholderTranscript,
            audioFileName: "\(id.uuidString).wav",
            durationSeconds: durationSeconds,
            sampleRate: Int(AudioConfig.targetSampleRate),
            modelId: nil,
            modelName: nil,
            source: .meeting,
            status: status,
            markers: markers.isEmpty ? nil : markers,
            sourceFileName: sourceFileName
        )
        entries.insert(entry, at: 0)
        entries.sort { $0.createdAt > $1.createdAt }
        save()
        return entry
    }

    func update(id: UUID, _ transform: (RecordingHistoryEntry) -> RecordingHistoryEntry?) {
        guard let index = entries.firstIndex(where: { $0.id == id }),
              let updated = transform(entries[index]) else { return }
        entries[index] = updated
        save()
    }

    func delete(id: UUID) {
        remove([id])
    }

    /// Hides the recordings from the list and deletes them for good once the
    /// undo window passes. Nothing is removed from disk or from the index
    /// until then, so a crash inside the window loses nothing.
    func deleteWithUndo(ids: [UUID], window: TimeInterval = Library.undoWindow) {
        let ids = ids.filter { entry(id: $0) != nil }
        guard !ids.isEmpty else { return }
        commitPendingDeletion()
        pendingDeletion = PendingDeletion(ids: ids, deadline: Date().addingTimeInterval(window), window: window)
        deletionCommit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(window))
            guard !Task.isCancelled else { return }
            self?.commitPendingDeletion()
        }
    }

    /// Brings back the recordings inside the undo window. Their audio and
    /// index rows were never touched, so this only unhides them.
    func undoPendingDeletion() {
        deletionCommit?.cancel()
        deletionCommit = nil
        pendingDeletion = nil
    }

    /// Deletes the recordings inside the undo window now: when it lapses, when
    /// another deletion replaces it, or when the app leaves the screen.
    func commitPendingDeletion() {
        guard let pending = pendingDeletion else { return }
        undoPendingDeletion()
        remove(pending.ids)
    }

    private func remove(_ ids: [UUID]) {
        let doomed = entries.filter { ids.contains($0.id) }
        guard !doomed.isEmpty else { return }
        entries.removeAll { ids.contains($0.id) }
        PlaybackMemory.forget(doomed.map(\.id))
        for entry in doomed {
            Transcriber.shared.forget(entry.id)
            SharedNotes.app.remove(of: entry.id)
            try? FileManager.default.removeItem(at: audioURL(for: entry))
        }
        save()
    }

    var diskUsageBytes: Int64 {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: Self.directory,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        return urls.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.indexURL) else { return }
        do {
            let decoded = try HistoryIndexCodec.decode(data)
            entries = decoded.entries.sorted { $0.createdAt > $1.createdAt }
            passthrough = decoded.passthrough
        } catch {
            let aside = Self.directory.appendingPathComponent("index.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: Self.indexURL, to: aside)
            AppLog.history.error("History index unreadable, moved aside: \(error.localizedDescription)")
        }
    }

    private func recoverOrphans() {
        let referenced = HistoryIndexCodec.referencedAudio(entries: entries, passthrough: passthrough)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Self.directory,
            includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        var recovered = false
        for url in files where url.pathExtension == "wav" && !referenced.contains(url.lastPathComponent) {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  StreamingWAVWriter.repairHeaderInPlace(at: url),
                  let file = try? AVAudioFile(forReading: url),
                  file.length > 0 else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            let duration = Double(file.length) / file.fileFormat.sampleRate
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            entries.append(RecordingHistoryEntry(
                id: id,
                createdAt: created,
                transcript: RecordingHistoryEntry.placeholderTranscript,
                audioFileName: url.lastPathComponent,
                durationSeconds: duration,
                sampleRate: Int(file.fileFormat.sampleRate),
                modelId: nil,
                modelName: nil,
                source: .meeting,
                status: Self.waitingStatus
            ))
            recovered = true
        }
        if recovered {
            entries.sort { $0.createdAt > $1.createdAt }
            save()
        }
    }

    private func save() {
        do {
            let data = try HistoryIndexCodec.encode(entries: entries, passthrough: passthrough)
            try data.write(to: Self.indexURL, options: .atomic)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
            AppLog.history.error("History index write failed: \(error.localizedDescription)")
        }
    }
}
