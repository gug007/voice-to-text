import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Exports what History's Select… has selected: one Markdown file, a file for
/// each recording, or copies of their audio or screen videos. Writes the same
/// documents and names as a row's Export menu (`RecordingExport`), never over
/// a file already there, and never touches the originals.
@Observable
@MainActor
final class SelectionExport {
    /// One for the app: an export outlives the pane it was started from, which
    /// has to find its progress, Stop and outcome again on coming back.
    static let shared = SelectionExport()

    enum Phase: Equatable {
        case idle
        case running(done: Int, total: Int)
        case finished(Outcome)
    }

    struct Outcome: Equatable {
        let result: TranscriptExport.BatchResult
        let files: [URL]
        /// Why the first file that failed did.
        let failureReason: String?
    }

    private(set) var phase: Phase = .idle
    /// Set once a running export has taken long enough to be worth showing.
    private(set) var showsProgress = false

    @ObservationIgnored private var work: Task<Written, Never>?
    @ObservationIgnored private var dismissal: Task<Void, Never>?

    private init() {}

    /// Whether the bar gives its place to the export's progress or outcome.
    var takesBar: Bool {
        switch phase {
        case .idle: return false
        case .running: return showsProgress
        case .finished: return true
        }
    }

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    /// Asks where, then writes `entries`, given in the list's order, off the
    /// main actor.
    func export(_ entries: [RecordingHistoryEntry], as kind: TranscriptExport.BatchKind) {
        guard !isRunning else { return }
        let included = TranscriptExport.batch(entries, as: kind)
        guard !included.isEmpty else { return }
        let store = RecordingHistoryStore.shared
        let items = included.map { entry -> Item in
            switch kind {
            case .oneMarkdown, .markdownFiles:
                let header = RecordingExport.header(for: entry, modelLabel: RecordingRow.modelLabel(for: entry))
                return Item(fileName: Self.fileName(for: entry, "md"), content: .document(entry, header))
            case .audio:
                let url = store.audioURL(for: entry)
                return Item(fileName: Self.fileName(for: entry, url.pathExtension), content: .file(url))
            case .screenVideo:
                let url = store.videoURL(for: entry) ?? store.audioURL(for: entry)
                return Item(fileName: Self.fileName(for: entry, url.pathExtension), content: .file(url))
            }
        }
        guard let destination = kind == .oneMarkdown ? Self.chooseFile() : Self.chooseFolder(for: kind, count: items.count)
        else { return }

        let result = TranscriptExport.BatchResult(kind: kind, selected: entries.count, skipped: entries.count - items.count)
        phase = .running(done: 0, total: items.count)
        RecordingExport.running += 1
        showsProgress = false
        dismissal?.cancel()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if isRunning { showsProgress = true }
        }
        let advance: @Sendable (Int) -> Void = { [weak self] done in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.phase = .running(done: done, total: items.count)
            }
        }
        let work = Task.detached(priority: .userInitiated) {
            kind == .oneMarkdown
                ? Self.writeOne(items, to: destination)
                : Self.writeEach(items, into: destination, advance: advance)
        }
        self.work = work
        Task { finish(await work.value, result) }
    }

    /// Lets the file being copied finish, then stops.
    func stop() {
        work?.cancel()
    }

    func dismiss() {
        guard !isRunning else { return }
        dismissal?.cancel()
        phase = .idle
    }

    private func finish(_ written: Written, _ planned: TranscriptExport.BatchResult) {
        work = nil
        RecordingExport.running -= 1
        showsProgress = false
        var result = planned
        result.exported = written.exported
        result.failed = written.failed
        result.wasStopped = written.wasStopped
        if written.exported == 0, let error = written.error {
            phase = .idle
            RecordingExport.presentFailure(
                error,
                title: planned.selected == 1 ? "The recording couldn't be exported" : "The recordings couldn't be exported"
            )
            return
        }
        phase = .finished(Outcome(
            result: result,
            files: written.files,
            failureReason: written.error?.localizedDescription
        ))
        AccessibilityNotification.Announcement(result.message).post()
        // A failure stays until it is read.
        guard result.failed == 0 else { return }
        dismissal = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }

    // MARK: - Panels

    private static func fileName(for entry: RecordingHistoryEntry, _ fileExtension: String) -> String {
        TranscriptExport.fileName(
            source: entry.source ?? .dictation,
            createdAt: entry.createdAt,
            fileExtension: fileExtension
        )
    }

    private static func chooseFile() -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = TranscriptExport.combinedFileName(exportedAt: Date())
        if let type = UTType(filenameExtension: TranscriptExport.Format.markdown.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.prompt = "Export"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    private static func chooseFolder(for kind: TranscriptExport.BatchKind, count: Int) -> URL? {
        let noun: String
        switch kind {
        case .oneMarkdown, .markdownFiles: noun = "Markdown file"
        case .audio: noun = "audio file"
        case .screenVideo: noun = "screen video"
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = count == 1 ? "Choose a folder for the \(noun)." : "Choose a folder for the \(count) \(noun)s."
        panel.prompt = "Export"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    // MARK: - Writing

    private nonisolated struct Item: Sendable {
        enum Content: Sendable {
            case document(RecordingHistoryEntry, TranscriptExport.Header)
            case file(URL)
        }

        let fileName: String
        let content: Content
    }

    private nonisolated struct Written: Sendable {
        var exported = 0
        var failed = 0
        var files: [URL] = []
        var error: (any Error)?
        var wasStopped = false
    }

    private nonisolated static func text(_ item: Item) -> String? {
        guard case .document(let entry, let header) = item.content else { return nil }
        return TranscriptExport.markdown(entry, header: header, turns: TranscriptExport.turns(of: entry))
    }

    /// The save panel has already asked before replacing a file.
    private nonisolated static func writeOne(_ items: [Item], to destination: URL) -> Written {
        var written = Written()
        do {
            try TranscriptExport.combined(items.compactMap(text))
                .write(to: destination, atomically: true, encoding: .utf8)
            written.exported = items.count
            written.files = [destination]
        } catch {
            written.failed = items.count
            written.error = error
        }
        return written
    }

    private nonisolated static func writeEach(
        _ items: [Item],
        into folder: URL,
        advance: (Int) -> Void
    ) -> Written {
        let fileManager = FileManager.default
        var taken = Set(((try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.lowercased() })
        var written = Written()
        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                written.wasStopped = true
                break
            }
            let destination = folder.appendingPathComponent(
                TranscriptExport.availableName(item.fileName, taken: &taken),
                isDirectory: false
            )
            do {
                switch item.content {
                case .document:
                    try Data((text(item) ?? "").utf8).write(to: destination, options: .withoutOverwriting)
                case .file(let source):
                    try copy(source, to: destination)
                }
                written.exported += 1
                written.files.append(destination)
            } catch {
                written.failed += 1
                if written.error == nil { written.error = error }
            }
            advance(index + 1)
        }
        return written
    }

    /// A copy that fails halfway (a full disk) leaves nothing behind.
    private nonisolated static func copy(_ source: URL, to destination: URL) throws {
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            if (error as? CocoaError)?.code != .fileWriteFileExists {
                try? FileManager.default.removeItem(at: destination)
            }
            throw error
        }
    }
}

// MARK: - The bar's Export… and what it turns into

/// Export… on History's selection bar. An item is disabled when nothing
/// selected has what it exports; Screen Videos… is there only when a
/// selected recording has one.
struct SelectionExportMenu: View {
    /// The selection, in the list's order.
    let entries: [RecordingHistoryEntry]
    let export: SelectionExport

    var body: some View {
        Menu {
            item("One Markdown File…", .oneMarkdown)
            item("A File for Each…", .markdownFiles)
            Divider()
            item("Audio Files…", .audio)
            if entries.contains(where: TranscriptExport.BatchKind.screenVideo.includes) {
                item("Screen Videos…", .screenVideo)
            }
        } label: {
            Label("Export…", systemImage: "square.and.arrow.up")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(entries.isEmpty || export.isRunning)
        .help("Export the selected recordings")
        .accessibilityLabel("Export the selected recordings")
    }

    private func item(_ title: String, _ kind: TranscriptExport.BatchKind) -> some View {
        Button(title) { export.export(entries, as: kind) }
            .disabled(!entries.contains(where: kind.includes))
    }
}

/// What the selection bar shows while an export runs and once it is done:
/// "Exporting 3 of 10…" with Stop, then "Exported 9 of 10. 1 has no transcript
/// yet." with Show in Finder.
struct SelectionExportStatus: View {
    let export: SelectionExport

    var body: some View {
        HStack(spacing: Space.s4) {
            switch export.phase {
            case .idle:
                EmptyView()
            case .running(let done, let total):
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
                message(total == 1 ? "Exporting…" : "Exporting \(min(done + 1, total)) of \(total)…")
                if total > 1 {
                    Button("Stop") { export.stop() }
                        .buttonTier(.secondary)
                        .help("Stop after the file being exported")
                }
            case .finished(let outcome):
                Image(systemName: outcome.result.failed > 0 ? "exclamationmark.triangle.fill" : "checkmark")
                    .font(Typo.headline)
                    .foregroundStyle(outcome.result.failed > 0 ? Palette.signalWarn : Palette.signalReady)
                    .accessibilityHidden(true)
                message(outcome.result.message)
                    .help(outcome.failureReason ?? "")
                if !outcome.files.isEmpty {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting(outcome.files)
                    }
                    .buttonTier(.secondary)
                    .fixedSize()
                }
                IconButton("xmark", label: "Dismiss") { export.dismiss() }
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .typo(.headline)
            .monospacedDigit()
            .foregroundStyle(Palette.ink)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
