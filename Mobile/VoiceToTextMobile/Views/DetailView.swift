import SwiftUI

enum DetailTab: String, CaseIterable, Identifiable {
    case transcript = "Transcript"
    case summary = "Summary"
    case actionItems = "Action Items"
    var id: String { rawValue }

    /// Nil for a place this screen has no tab for.
    init?(_ place: HistorySearch.Passage.Place) {
        switch place {
        case .insight(.summary): self = .summary
        case .insight(.actionItems): self = .actionItems
        case .insight(.custom), .earlierVersion: return nil
        }
    }
}

struct DetailView: View {
    let id: UUID
    /// The tab a search found this recording by; it opens there.
    var matchedTab: DetailTab?
    let openSettings: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tab: DetailTab = .transcript
    @State private var pickedTab = false
    @State private var confirmDelete = false
    @State private var showShare = false
    @State private var player = RecordingPlayer()

    private var library: Library { Library.shared }

    var body: some View {
        if let entry = library.entry(id: id) {
            content(entry)
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }

    private func content(_ entry: RecordingHistoryEntry) -> some View {
        PlayerScrollView(player: player) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(RecordingDateFormat.rowLabel(entry.createdAt))
                        .font(.title3.weight(.semibold))
                    Text(subtitle(entry))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                PlayerCard(
                    player: player,
                    source: .init(entry, url: library.audioURL(for: entry)),
                    markers: entry.markers ?? []
                )

                Picker("Section", selection: tabSelection) {
                    ForEach(DetailTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch tab {
                case .transcript: TranscriptPane(entry: entry)
                case .summary: SummaryPane(entry: entry, openSettings: openSettings)
                case .actionItems: ActionItemsPane(entry: entry, openSettings: openSettings)
                }
            }
            .padding(20)
            .frame(maxWidth: ReadableWidth.text, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Share", systemImage: "square.and.arrow.up") { showShare = true }
                Menu {
                    if let text = tabText(entry) {
                        Button("Copy \(tab.rawValue)", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
                    }
                    ShareLink(item: library.audioURL(for: entry)) { Label("Share audio", systemImage: "waveform") }
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Delete this recording?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete recording", role: .destructive) {
                player.stop()
                library.delete(id: id)
            }
        } message: {
            Text("The audio and its transcript will be removed from this \(ThisDevice.name).")
        }
        .sheet(isPresented: $showShare) {
            ShareNotesSheet(entry: entry, audioURL: library.audioURL(for: entry))
        }
        .onDisappear { player.stop() }
        .onChange(of: Insights.shared.isRunning(id, .summary)) { _, running in
            if running, !pickedTab, Insights.summarizesNewRecordings { tab = .summary }
        }
        .task {
            if let matchedTab {
                tab = matchedTab
                pickedTab = true
            } else if Insights.summarizesNewRecordings, entry.summary != nil || Insights.shared.isRunning(id, .summary) {
                tab = .summary
            }
            #if DEBUG
            if let raw = DebugLaunch.tab, let wanted = DetailTab(rawValue: raw) { tab = wanted }
            #endif
        }
    }

    private var tabSelection: Binding<DetailTab> {
        Binding(get: { tab }, set: { tab = $0; pickedTab = true })
    }

    private func subtitle(_ entry: RecordingHistoryEntry) -> String {
        var parts = [entry.sourceFileName, DurationFormat.clock(entry.durationSeconds)].compactMap { $0 }
        if let model = entry.modelName { parts.append("\(model) · on this \(ThisDevice.name)") }
        return parts.joined(separator: " · ")
    }

    private func tabText(_ entry: RecordingHistoryEntry) -> String? {
        var parts = MeetingNotes.Parts()
        switch tab {
        case .transcript: parts.transcript = true
        case .summary: parts.summary = true
        case .actionItems: parts.actionItems = true
        }
        let text = MeetingNotes.compose(entry, parts: parts, markdown: false)
        return text.isEmpty ? nil : text
    }
}

/// A recording's notes as one piece of text: whichever of Summary, Action
/// Items and Transcript were picked, as plain text or Markdown.
enum MeetingNotes {
    enum Format: String, CaseIterable, Identifiable {
        case text, markdown, file
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    struct Parts: Equatable {
        var summary = false
        var actionItems = false
        var transcript = false

        var isEmpty: Bool { !summary && !actionItems && !transcript }
    }

    static func available(in entry: RecordingHistoryEntry) -> Parts {
        Parts(
            summary: entry.summary != nil,
            actionItems: !(entry.actionItems?.items.isEmpty ?? true),
            transcript: !entry.transcriptIsPlaceholder
        )
    }

    /// The date, after an imported file's name.
    static func title(of entry: RecordingHistoryEntry) -> String {
        [entry.sourceTitle, RecordingDateFormat.rowLabel(entry.createdAt)].compactMap { $0 }.joined(separator: " · ")
    }

    /// Plain text with a single part is just that part, as Share used to
    /// send it; more parts get the recording's title and a heading each.
    static func compose(_ entry: RecordingHistoryEntry, parts: Parts, markdown: Bool) -> String {
        var sections: [(heading: String, body: String)] = []
        if parts.summary, let summary = entry.summary {
            sections.append(("Summary", markdown ? markdownSummary(summary.text) : summary.text))
        }
        if parts.actionItems, let items = entry.actionItems?.items, !items.isEmpty {
            sections.append(("Action Items", items.map { line(for: $0, markdown: markdown) }.joined(separator: "\n")))
        }
        if parts.transcript, !entry.transcriptIsPlaceholder {
            sections.append(("Transcript", entry.transcript))
        }
        guard !sections.isEmpty else { return "" }

        let title = title(of: entry)
        let length = DurationFormat.clock(entry.durationSeconds)
        if markdown {
            let body = sections.map { "## \($0.heading)\n\n\($0.body)" }.joined(separator: "\n\n")
            return "# \(title)\n\n\(length)\n\n\(body)\n"
        }
        if sections.count == 1 { return sections[0].body }
        return (["\(title) · \(length)"] + sections.map { "\($0.heading)\n\($0.body)" }).joined(separator: "\n\n")
    }

    static func line(for item: ActionItem, markdown: Bool) -> String {
        let meta = [item.owner, item.due].compactMap { $0 }.joined(separator: ", ")
        let suffix = meta.isEmpty ? "" : " (\(meta))"
        if markdown { return "- [\(item.isDone ? "x" : " ")] \(item.text)\(suffix)" }
        return "\(item.isDone ? "☑" : "☐") \(item.text)\(suffix)"
    }

    private static func markdownSummary(_ text: String) -> String {
        var out = ""
        var previous: SummaryLayout.Block.Shape?
        for block in SummaryLayout.blocks(of: text) {
            if !out.isEmpty { out += (previous == .bullet && block.shape == .bullet) ? "\n" : "\n\n" }
            switch block.shape {
            case .heading:
                let heading = block.text.hasSuffix(":") ? String(block.text.dropLast()) : block.text
                out += "### \(heading)"
            case .bullet:
                out += "- \(block.text)"
            case .paragraph:
                out += block.text
            }
            previous = block.shape
        }
        return out
    }
}

/// What Share sends: the parts the user picks, in the format they pick,
/// with a preview. The choices are remembered for next time.
struct ShareNotesSheet: View {
    let entry: RecordingHistoryEntry
    /// The recording's audio on this iPhone, or nil when there is none to send.
    let audioURL: URL?

    @Environment(\.dismiss) private var dismiss
    @AppStorage("share.summary") private var wantsSummary = true
    @AppStorage("share.actionItems") private var wantsActionItems = true
    @AppStorage("share.transcript") private var wantsTranscript = false
    @AppStorage("share.audio") private var wantsAudio = false
    @AppStorage("share.format") private var format = MeetingNotes.Format.text
    @State private var notesFile: URL?
    @State private var audioSize: String?

    private struct FileKey: Equatable {
        let notes: String
        let format: MeetingNotes.Format
        let asFile: Bool
    }

    var body: some View {
        let available = MeetingNotes.available(in: entry)
        let notes = MeetingNotes.compose(entry, parts: chosen(available), markdown: format == .markdown)
        NavigationStack {
            List {
                Section {
                    if available.summary {
                        choice("Summary", detail: nil, isOn: $wantsSummary)
                    }
                    if available.actionItems, let count = entry.actionItems?.items.count {
                        choice("Action Items", detail: "\(count)", isOn: $wantsActionItems)
                    }
                    if available.transcript {
                        choice("Transcript", detail: DurationFormat.clock(entry.durationSeconds), isOn: $wantsTranscript)
                    }
                    if audioURL != nil {
                        choice("Audio", detail: audioSize, isOn: $wantsAudio)
                    }
                }

                Section {
                    Picker("Format", selection: $format) {
                        ForEach(MeetingNotes.Format.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text(formatNote)
                }

                if !notes.isEmpty {
                    Section("Preview") {
                        Text(notes.prefix(2000))
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(12)
                            .accessibilityLabel("Preview")
                            .accessibilityValue(String(notes.prefix(400)))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Share Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                shareButton(notes)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.bar)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { chooseSomethingIfNothing(available) }
        .onChange(of: audioURL, initial: true) { audioSize = audioURL.flatMap(Self.fileSize) }
        .task(id: FileKey(notes: notes, format: format, asFile: sendsFiles)) {
            notesFile = sendsFiles ? writeNotesFile(notes) : nil
        }
    }

    private func chosen(_ available: MeetingNotes.Parts) -> MeetingNotes.Parts {
        MeetingNotes.Parts(
            summary: available.summary && wantsSummary,
            actionItems: available.actionItems && wantsActionItems,
            transcript: available.transcript && wantsTranscript
        )
    }

    private var includesAudio: Bool { audioURL != nil && wantsAudio }

    /// Files go out when asked for, or when audio rides along: a message
    /// can't carry text and an attachment as one item.
    private var sendsFiles: Bool { format == .file || includesAudio }

    private var formatNote: String {
        let base: String
        switch format {
        case .text: base = "Plain text, ready to paste into a message."
        case .markdown: base = "Headings and checkboxes, for notes apps and documents."
        case .file: base = "A .txt file, for Files, Mail or AirDrop."
        }
        guard includesAudio, format != .file else { return base }
        return base + " With audio, the notes go as a file beside it."
    }

    private static func fileSize(_ url: URL) -> String? {
        guard let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    @ViewBuilder
    private func shareButton(_ notes: String) -> some View {
        let label = Label("Share", systemImage: "square.and.arrow.up")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .foregroundStyle(Color(.systemBackground))
            .background(Color(.label), in: Capsule())
        if sendsFiles {
            let items = [notes.isEmpty ? nil : notesFile, includesAudio ? audioURL : nil].compactMap { $0 }
            ShareLink(items: items) { label }
                .disabled(items.isEmpty)
                .opacity(items.isEmpty ? 0.4 : 1)
        } else {
            ShareLink(item: notes) { label }
                .disabled(notes.isEmpty)
                .opacity(notes.isEmpty ? 0.4 : 1)
        }
    }

    private func choice(_ title: String, detail: String?, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn.wrappedValue ? Color.primary : Color.secondary)
                Text(title)
                    .foregroundStyle(Color.primary)
                Spacer()
                if let detail {
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
        .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    /// A first share, or one where every remembered part is missing from this
    /// recording, starts with something picked rather than an empty sheet.
    private func chooseSomethingIfNothing(_ available: MeetingNotes.Parts) {
        guard chosen(available).isEmpty, !includesAudio else { return }
        if available.summary { wantsSummary = true }
        if available.actionItems { wantsActionItems = true }
        if !available.summary, !available.actionItems {
            if available.transcript { wantsTranscript = true } else if audioURL != nil { wantsAudio = true }
        }
    }

    private func writeNotesFile(_ notes: String) -> URL? {
        guard !notes.isEmpty else { return nil }
        let name = entry.sourceTitle ?? RecordingDateFormat.rowLabel(entry.createdAt)
            .replacingOccurrences(of: ":", with: ".")
            .replacingOccurrences(of: "/", with: "-")
        return try? SharedNotes.app.write(notes, of: entry.id, named: "\(name).\(format == .markdown ? "md" : "txt")")
    }
}

struct TranscriptPane: View {
    let entry: RecordingHistoryEntry

    var body: some View {
        if entry.transcriptIsPlaceholder {
            pending
        } else {
            Text(entry.transcript)
                .font(.body)
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var pending: some View {
        let transcriber = Transcriber.shared
        VStack(alignment: .leading, spacing: 12) {
            if transcriber.activeID == entry.id {
                Text("Transcribing on this \(ThisDevice.name)…").font(.headline)
                if let progress = transcriber.progress, progress.total > 1 {
                    ProgressView(value: progress.fraction)
                    Text("Part \(min(progress.done + 1, progress.total)) of \(progress.total)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            } else if transcriber.queue.contains(entry.id) {
                switch transcriber.modelState {
                case .preparing(let fraction, let message):
                    Text("Preparing the speech model").font(.headline)
                    ProgressView(value: min(max(fraction, 0), 1))
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                case .failed(let message):
                    Text("The speech model couldn't be prepared").font(.headline)
                    Text(message).font(.subheadline).foregroundStyle(.secondary)
                    Button("Try again") { transcriber.prepareModel() }.buttonStyle(.borderedProminent)
                case .missing where !Transcriber.isModelDownloaded:
                    Text("This recording is saved").font(.headline)
                    Text("Download the speech model (about \(Transcriber.approxDownloadMB) MB) to transcribe it on this \(ThisDevice.name).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Download") { transcriber.prepareModel() }.buttonStyle(.borderedProminent)
                default:
                    Text("Waiting to be transcribed").font(.headline)
                    ProgressView()
                }
            } else if entry.isSavedForLater {
                Text(HistorySearch.notTranscribedYetLabel).font(.headline)
                Text("This recording was saved without a transcript. Transcribe it whenever you're ready, right on this \(ThisDevice.name).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Transcribe") { transcriber.enqueue(entry.id) }.buttonStyle(.borderedProminent)
            } else {
                Text(HistorySearch.notTranscribedLabel).font(.headline)
                Text(entry.status?.message ?? HistorySearch.savedWithoutTranscriptReason)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Transcribe") { transcriber.enqueue(entry.id) }.buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct InsightGate: View {
    let entry: RecordingHistoryEntry
    let kind: InsightKind
    let title: String
    let explanation: String
    let action: String
    let openSettings: () -> Void

    var body: some View {
        let insights = Insights.shared
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            if insights.isRunning(entry.id, kind) {
                HStack(spacing: 10) {
                    ProgressView()
                    if let progress = insights.progress(entry.id, kind) {
                        Text("Part \(min(progress.done + 1, progress.total)) of \(progress.total)")
                    } else {
                        Text("Asking OpenAI…")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            } else if entry.transcriptIsPlaceholder {
                Text("Available once this recording has a transcript.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if !OpenAIKeyStore.shared.hasKey {
                Text("\(explanation) It uses your own OpenAI API key and sends the transcript text, not the audio.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Add OpenAI key", action: openSettings).buttonStyle(.borderedProminent)
            } else {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(action) {
                    Task { await insights.generate(entryID: entry.id, kind: kind) }
                }
                .buttonStyle(.borderedProminent)
            }
            if let failure = insights.failure(entry.id, kind) {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Palette.live)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct InsightFooter: View {
    let entry: RecordingHistoryEntry
    let kind: InsightKind

    var body: some View {
        let insights = Insights.shared
        VStack(alignment: .leading, spacing: 8) {
            if entry.isStale(kind) {
                Text("The transcript changed after this was written.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let failure = insights.failure(entry.id, kind) {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Palette.live)
            }
            if insights.isRunning(entry.id, kind) {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Asking OpenAI…").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Button("Regenerate", systemImage: "arrow.clockwise") {
                    Task { await insights.generate(entryID: entry.id, kind: kind) }
                }
                .font(.footnote)
                .buttonStyle(.bordered)
            }
        }
        .padding(.top, 8)
    }
}

struct SummaryPane: View {
    let entry: RecordingHistoryEntry
    let openSettings: () -> Void

    var body: some View {
        if let summary = entry.summary {
            VStack(alignment: .leading, spacing: 10) {
                SummaryText(text: summary.text)
                InsightFooter(entry: entry, kind: .summary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            InsightGate(
                entry: entry,
                kind: .summary,
                title: "Summary",
                explanation: "A short summary of what was said.",
                action: "Summarize",
                openSettings: openSettings
            )
        }
    }
}

struct ActionItemsPane: View {
    let entry: RecordingHistoryEntry
    let openSettings: () -> Void

    var body: some View {
        if let actionItems = entry.actionItems {
            VStack(alignment: .leading, spacing: 0) {
                if actionItems.items.isEmpty {
                    Text("No action items came out of this recording.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
                ForEach(actionItems.items) { item in
                    Button {
                        Library.shared.update(id: entry.id) {
                            $0.updatingActionItems($0.actionItems?.toggling(itemID: item.id))
                        }
                    } label: {
                        ActionItemRow(item: item)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.text), \(item.isDone ? "done" : "not done")")
                    Divider()
                }
                InsightFooter(entry: entry, kind: .actionItems)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            InsightGate(
                entry: entry,
                kind: .actionItems,
                title: "Action Items",
                explanation: "A checklist of the tasks people agreed to.",
                action: "Find action items",
                openSettings: openSettings
            )
        }
    }
}

struct SummaryText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(SummaryLayout.blocks(of: text)) { block in
                switch block.shape {
                case .heading:
                    Text(block.text).font(.headline).padding(.top, 4)
                case .bullet:
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                        Text(block.text)
                    }
                case .paragraph:
                    Text(block.text)
                }
            }
        }
        .font(.body)
        .lineSpacing(4)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ActionItemRow: View {
    let item: ActionItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(item.isDone ? Palette.ready : Color.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.text)
                    .strikethrough(item.isDone)
                    .foregroundStyle(item.isDone ? Color.secondary : Color.primary)
                    .multilineTextAlignment(.leading)
                let meta = [item.owner, item.due].compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
