import AVFoundation
import Foundation
import Observation
import UIKit

/// Turns audio and video files into recordings, one at a time in the order
/// they came: from the file picker, or shared by other apps.
@Observable
final class Importer {
    static let shared = Importer()

    /// The file being converted now.
    struct Current {
        let id: UUID
        let fileName: String
        var fraction = 0.0
    }

    private(set) var current: Current?
    private(set) var waiting: [URL] = []
    /// The recording a run of imports ended with, for the home screen to open.
    private(set) var lastImported: UUID?
    var failure: String?

    var isImporting: Bool { current != nil }

    @ObservationIgnored private var isDraining = false
    @ObservationIgnored private var background: UIBackgroundTaskIdentifier = .invalid

    /// Where a file is converted. The library only gets a finished recording:
    /// launch files any audio it finds there, so half of one would come back
    /// looking whole.
    private static let workFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("Importing", isDirectory: true)

    private init() {
        // What an import the app was closed in the middle of left behind.
        try? FileManager.default.removeItem(at: Self.workFolder)
    }

    func add(_ source: URL) {
        waiting.append(source)
        guard !isDraining else { return }
        isDraining = true
        // People share a file and go straight back to the app it came from.
        background = UIApplication.shared.beginBackgroundTask(withName: "import") { [weak self] in
            self?.endBackgroundTask()
        }
        Task {
            var last: UUID?
            while !waiting.isEmpty {
                last = await importFile(waiting.removeFirst()) ?? last
            }
            isDraining = false
            if let last { lastImported = last }
            endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private func importFile(_ source: URL) async -> UUID? {
        let id = UUID()
        current = Current(id: id, fileName: source.lastPathComponent)
        defer { current = nil }

        let scoped = source.startAccessingSecurityScopedResource()
        defer {
            if scoped { source.stopAccessingSecurityScopedResource() }
            if SharedInbox.app.holds(source) { try? FileManager.default.removeItem(at: source) }
        }

        let converted = Self.workFolder.appendingPathComponent("\(id.uuidString).wav")
        defer { try? FileManager.default.removeItem(at: converted) }
        do {
            try FileManager.default.createDirectory(at: Self.workFolder, withIntermediateDirectories: true)
            let recordedAt = await Self.recordedAt(source)
            try await AudioFileExtractor.extractToWAV(source: source, destination: converted) { value in
                Task { @MainActor in
                    guard Importer.shared.current?.id == id else { return }
                    Importer.shared.current?.fraction = value
                }
            }
            let file = try AVAudioFile(forReading: converted)
            let duration = Double(file.length) / file.fileFormat.sampleRate
            guard duration > 0 else {
                report("\(source.lastPathComponent) has no audio to transcribe.")
                return nil
            }
            try FileManager.default.moveItem(at: converted, to: Library.newAudioURL(id: id))
            Library.shared.addPending(
                id: id,
                durationSeconds: duration,
                createdAt: recordedAt ?? Date(),
                sourceFileName: source.lastPathComponent
            )
            Transcriber.shared.enqueue(id)
            return id
        } catch {
            report((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            return nil
        }
    }

    /// Added to a failure still on screen, so a second bad file isn't lost
    /// behind the first.
    private func report(_ message: String) {
        failure = failure.map { "\($0)\n\(message)" } ?? message
    }

    /// When the file was recorded, by its own metadata. The two written tags
    /// come first: they survive an edit or an export, which gives the file
    /// itself a new creation date. The file system's dates are never asked,
    /// since for a shared copy they are often the moment it was copied.
    private nonisolated static func recordedAt(_ source: URL) async -> Date? {
        let asset = AVURLAsset(url: source)
        let metadata = (try? await asset.load(.metadata)) ?? []
        var candidates: [RecordedDate.Candidate] = []
        for identifier in [AVMetadataIdentifier.quickTimeMetadataCreationDate, .iTunesMetadataReleaseDate] {
            guard let tag = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first else { continue }
            candidates.append(.init(date: try? await tag.load(.dateValue), text: try? await tag.load(.stringValue)))
        }
        if let created = try? await asset.load(.creationDate) {
            candidates.append(.init(date: try? await created.load(.dateValue)))
        }
        return RecordedDate.first(of: candidates)
    }
}
