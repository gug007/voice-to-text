import AppKit
import UniformTypeIdentifiers

/// A recording's Export ▸ items: asks where to save through the system save
/// panel, then writes the file. Nothing leaves the Mac — the panel is the
/// only destination. What goes in each file is `TranscriptExport`'s job.
@MainActor
enum RecordingExport {
    /// Exports being written now, a selection's included. An update that would
    /// quit the app by itself waits for them.
    static var running = 0

    /// Writes the active transcript as `format`. `modelLabel` is the row's own
    /// spelling of the model, so the document names it as the row does.
    static func save(
        _ entry: RecordingHistoryEntry,
        as format: TranscriptExport.Format,
        modelLabel: String?
    ) {
        let turns = TranscriptExport.turns(of: entry)
        let text: String
        switch format {
        case .markdown:
            text = TranscriptExport.markdown(entry, header: header(for: entry, modelLabel: modelLabel), turns: turns)
        case .plainText:
            text = TranscriptExport.plainText(turns)
        }
        let name = TranscriptExport.documentName(for: entry, as: format)
        guard let destination = chooseDestination(suggesting: name, fileExtension: format.fileExtension) else { return }
        do {
            try text.write(to: destination, atomically: true, encoding: .utf8)
        } catch {
            presentFailure(error)
        }
    }

    /// Copies the recording's audio file as it is on disk — the format History
    /// keeps it in, untouched.
    static func saveAudio(_ entry: RecordingHistoryEntry) {
        copyFile(RecordingHistoryStore.shared.audioURL(for: entry), of: entry)
    }

    /// Copies a conversation's screen video as it is on disk.
    static func saveVideo(_ entry: RecordingHistoryEntry) {
        guard let source = RecordingHistoryStore.shared.videoURL(for: entry) else { return }
        copyFile(source, of: entry)
    }

    /// Asks where, then copies one of the recording's own files there.
    private static func copyFile(_ source: URL, of entry: RecordingHistoryEntry) {
        guard FileManager.default.fileExists(atPath: source.path) else {
            presentFailure(CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: source.path]))
            return
        }
        let name = TranscriptExport.fileName(for: entry, fileExtension: source.pathExtension)
        guard let destination = chooseDestination(suggesting: name, fileExtension: source.pathExtension) else { return }
        // Off the main actor: an hour of audio or video copied to another volume takes
        // long enough to stall the window.
        running += 1
        Task.detached(priority: .userInitiated) {
            defer { Task { @MainActor in running -= 1 } }
            do {
                let fileManager = FileManager.default
                // The panel has already asked before replacing; `copyItem`
                // refuses an existing file.
                if fileManager.fileExists(atPath: destination.path) {
                    try fileManager.removeItem(at: destination)
                }
                try fileManager.copyItem(at: source, to: destination)
            } catch {
                await presentFailure(error)
            }
        }
    }

    /// The audio item's title, naming the file type it will save.
    static func audioMenuTitle(for entry: RecordingHistoryEntry) -> String {
        let fileExtension = (entry.audioFileName as NSString).pathExtension
        return fileExtension.isEmpty ? "Audio…" : "Audio (.\(fileExtension))…"
    }

    static let videoMenuTitle = "Screen Video (.\(RecordingHistoryEntry.videoExtension))…"

    // MARK: - Shared with a selection's export (`SelectionExport`)

    static func header(for entry: RecordingHistoryEntry, modelLabel: String?) -> TranscriptExport.Header {
        TranscriptExport.Header(
            source: entry.source ?? .dictation,
            dateLine: RecordingDateFormat.fullLabel(entry.createdAt),
            duration: RecordingRow.durationLabel(entry.durationSeconds),
            model: modelLabel
        )
    }

    // MARK: - Private

    /// Nil when the user cancels.
    private static func chooseDestination(suggesting name: String, fileExtension: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        if let type = UTType(filenameExtension: fileExtension) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.prompt = "Export"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func presentFailure(_ error: Error, title: String = "The recording couldn't be exported") {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
