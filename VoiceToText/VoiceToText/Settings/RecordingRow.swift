import AppKit
import SwiftUI

/// History's hooks for one row: Select…'s multi-select, the keyboard selection
/// the arrow keys move, and the filter its app sets. Nil in Conversations,
/// which has none of them, so its rows keep every click they always had.
struct RecordingRowSelection {
    let isSelecting: Bool
    let isSelected: Bool
    /// A click while selecting, or a ⌘-click at any time.
    let onToggle: () -> Void
    /// A ⇧-click: selects through to this row.
    let onExtend: () -> Void
    /// The row the arrow keys are on, while the list has focus. Drawn as a
    /// ring; outside Select…, which has its own. Asked from the row's body, so
    /// a moving cursor redraws rows without redrawing the pane.
    var isCurrent: () -> Bool = { false }
    /// A plain click on the row's top line: puts the arrow keys on this row.
    var onClick: () -> Void = {}
    /// A click on the app in the row's meta line: shows only takes pasted there.
    var onShowApp: ((RecordingHistoryEntry.PasteDestination) -> Void)? = nil
}

// MARK: - Row date

/// How much of the date a row's title spells out. The section header above a
/// row already carries the day, so a row under "Today" shows only the time.
enum RecordingRowDateStyle {
    /// "19:08" — under Today / Yesterday.
    case time
    /// "Thursday 17:20" — under This Week.
    case weekdayTime
    /// "Thu 13 Nov, 17:20" — under a month header, which carries the year.
    case dayTime
    /// "Today at 19:08", "Thu 13 Nov, 17:20", "13 Nov 2025, 17:20" — a flat
    /// list (search results) with no date header.
    case full

    /// The style for rows under one of `HistoryDateGrouping`'s sections.
    static func forSection(id: String) -> RecordingRowDateStyle {
        switch id {
        case "today", "yesterday": return .time
        case "thisWeek": return .weekdayTime
        case _ where id.hasPrefix("month."): return .dayTime
        default: return .full
        }
    }

    func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch self {
        case .time:
            return Self.timeFormatter.string(from: date)
        case .weekdayTime:
            return Self.weekdayTimeFormatter.string(from: date)
        case .dayTime:
            return Self.dayTimeFormatter.string(from: date)
        case .full:
            if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
                return RecordingDateFormat.rowLabel(date)
            }
            if calendar.isDate(date, equalTo: now, toGranularity: .year) {
                return Self.dayTimeFormatter.string(from: date)
            }
            return Self.dayYearTimeFormatter.string(from: date)
        }
    }

    private static func formatter(template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()
    private static let weekdayTimeFormatter = formatter(template: "EEEEjmm")
    private static let dayTimeFormatter = formatter(template: "EEEdMMMjmm")
    private static let dayYearTimeFormatter = formatter(template: "dMMMyjmm")
}

// MARK: - Row

/// One saved recording, compact by default: play (or a selection checkbox),
/// then two lines — the time with its metadata, and a one-line preview of the
/// transcript — then an always-visible Copy · Favorite · ⋯ · disclosure
/// cluster. Clicking the text or the chevron opens the row: the full
/// transcript, and for a conversation the Transcript / Summary / Action Items
/// picker. One row is open at a time; the pane owns which.
///
/// A failed take is never folded away: its explanation and recovery buttons
/// always show. Shared by History and Conversations; `RecordingsList` draws the
/// plate and hairlines.
struct RecordingRow: View {
    let entry: RecordingHistoryEntry
    /// Hidden in the Conversations list, where every row is the same type.
    var showsTypeBadge: Bool = true
    var dateStyle: RecordingRowDateStyle = .full
    /// The live History search query, so matched substrings can be marked in
    /// the transcript. Empty everywhere else.
    var highlight: String = ""
    /// Whether the pane has a Stop button of its own for the transcription
    /// that is running, as Conversations does.
    var paneStopsTranscription: Bool = false
    var selection: RecordingRowSelection? = nil
    /// Whether this row is open. Owned by the pane (rows are lazy, and only
    /// one is open at a time).
    @Binding var isExpanded: Bool
    /// Which view an open conversation shows. Owned by the pane for the same
    /// reason.
    @Binding var selectedTab: InsightTab
    let onPlay: () -> Void
    let onDelete: () -> Void
    let onToggleFavorite: () -> Void
    /// Removes one transcript version (by variant id) from this recording.
    let onRemoveTranscript: (UUID) -> Void
    /// Makes an older transcript version (by variant id) the current one.
    let onUseTranscript: (UUID) -> Void
    /// Persists the canonical-label → name mapping for this recording.
    let onRenameSpeakers: ([String: String]) -> Void
    /// Flips one action item's done state on this recording.
    let onToggleActionItem: (UUID) -> Void
    /// Drops one generated insight (summary or checklist) from this recording.
    let onRemoveInsight: (InsightKind) -> Void

    @Environment(\.motion) private var motion
    @Environment(\.increaseContrast) private var increaseContrast

    @Bindable private var regenerator = TranscriptRegenerator.shared
    @Bindable private var insights = TranscriptInsightGenerator.shared
    @State private var copied = false
    @State private var copyResetTask: Task<Void, Never>?
    @State private var showRegenerateMenu = false
    /// The failed row's model list; built only while it is open.
    @State private var showOtherModelMenu = false
    /// The custom-prompt form, from the open row's Ask AI… button.
    @State private var showCustomPrompt = false
    /// The same form, from the ⋯ menu (anchored to it).
    @State private var showCustomPromptFromMenu = false
    @State private var showRenameSpeakers = false
    /// Draft names shown in the rename popover, seeded from the entry on open and
    /// committed to the store when the popover closes.
    @State private var speakerNameDrafts: [String: String] = [:]
    /// What the popover quotes each speaker with, read from the transcript as
    /// it opens rather than at every key typed into it.
    @State private var speakerQuotes: [String: String] = [:]
    @State private var speakerFieldsHeight: CGFloat = 0
    @State private var confirmingDeleteOriginal = false
    @State private var confirmingDeleteVideo = false
    /// What deleting the screen video frees, measured as the dialog is asked for.
    @State private var videoBytes: Int64 = 0
    /// The pointer is over the row, or keyboard focus is on one of its
    /// secondary controls: either reveals the empty star and ⋯.
    @State private var isHovering = false
    @FocusState private var focusedControl: RowControl?

    private enum RowControl: Hashable { case star, more }

    /// Width of the leading play / checkbox column. The text column — and
    /// `RecordingsList`'s hairlines — start after it and its gap.
    static let leadingColumn: CGFloat = 28
    static let textColumnInset: CGFloat = leadingColumn + Space.s5
    /// Lines of a conversation transcript shown in an open row before Show More.
    private static let openTranscriptLineLimit = 8

    /// Where this row's transcription is, when one was asked for in History or
    /// its conversation has just been filed.
    private var transcriptPhase: TranscriptQueue.Phase? { regenerator.queue.phase(of: entry.id) }

    private var isSelecting: Bool { selection?.isSelecting ?? false }

    private var isCurrent: Bool { selection?.isCurrent() == true && !isSelecting }

    /// Just recorded, with its first transcript still to come. Until then the
    /// row says it is working, and offers nothing that would race it.
    private var isInFlight: Bool {
        RecordingHistoryStore.shared.inFlightIDs.contains(entry.id)
    }

    private var isConversation: Bool { entry.source == .meeting }

    /// Conversations get the full Transcript · Summary · Action Items picker.
    /// A failed one has only a placeholder to send, so it gets none.
    private var offersInsightTabs: Bool {
        isConversation && !entry.transcriptIsPlaceholder
    }

    /// Every row with a transcript opens — to the full, selectable text, and
    /// for a conversation its views — so the disclosure column is the same on
    /// every row. A failed take shows its recovery without opening.
    private var canExpand: Bool { !entry.transcriptIsPlaceholder }

    /// ⋯ shows on hover, keyboard focus or an open row, and while one of its
    /// menu's popovers is up.
    private var revealsSecondaryActions: Bool {
        isHovering || focusedControl != nil || isExpanded
            || showRegenerateMenu || showRenameSpeakers || showCustomPromptFromMenu
    }

    private var showsOpenContent: Bool { isExpanded && canExpand && !isSelecting }

    /// Paused or finished but still loaded: the play button stays ink, as the
    /// one Play resumes rather than restarts.
    private var isLoadedInPlayer: Bool { HistoryAudioPlayer.shared.currentID == entry.id }

    /// This row's recording is playing (not merely loaded and paused).
    private var isPlaying: Bool { isLoadedInPlayer && HistoryAudioPlayer.shared.isPlaying }

    /// "Resume from 41:07" on a long recording left part way through; nil when
    /// Play starts at the beginning, or the player already has it.
    private var resumeLabel: String? {
        guard !isLoadedInPlayer else { return nil }
        return HistoryAudioPlayer.shared.savedPlace(for: entry).map(HistoryPlayback.resumeLabel)
    }

    private var hasAudio: Bool { RecordingHistoryStore.shared.hasPlayableAudio(entry) }

    /// Loaded counts too: a kept original can play in a row whose own audio is
    /// gone, and has to be paused from somewhere.
    private var canPlay: Bool { hasAudio || isLoadedInPlayer }

    /// Why a row has no audio, where its player would be.
    private var noAudioReason: String {
        if entry.isTextOnly { return "Audio removed to save space. The text is kept." }
        return entry.transcriptIsPlaceholder
            ? "Audio no longer on this Mac."
            : "Audio no longer on this Mac. The transcript is kept."
    }

    private var faintInk: Color {
        Palette.inkFaint(increaseContrast: increaseContrast)
    }

    /// Canonical speaker labels present in the stored transcript; non-empty
    /// only for a diarized recording.
    private var speakerLabels: [String] { SpeakerRelabeler.speakerLabels(in: entry.transcript) }

    /// Whether to offer Name Speakers. Every label starts "Speaker ", so a
    /// plain substring check spares the line-by-line parse on most rows.
    private var hasSpeakerLabels: Bool {
        entry.transcript.contains("Speaker ") && !speakerLabels.isEmpty
    }

    /// Applies the entry's speaker-name mapping for display and copy — the
    /// stored string keeps its canonical "Speaker N" labels.
    private func displayText(_ text: String) -> String {
        SpeakerRelabeler.apply(names: entry.speakerNames ?? [:], to: text)
    }

    var body: some View {
        // Parsed once per pass: the ⋯ menu and the context menu both need it.
        let hasSpeakers = hasSpeakerLabels
        VStack(alignment: .leading, spacing: Space.s4) {
            HStack(alignment: .center, spacing: Space.s5) {
                if let selection, selection.isSelecting {
                    selectionCheckbox(selection)
                } else if videoURL == nil {
                    playButton(symbol: "play.fill")
                }
                if let videoURL {
                    ScreenVideoThumbnail(
                        url: videoURL,
                        label: "Watch screen video from \(RecordingDateFormat.rowLabel(entry.createdAt))",
                        isInteractive: !isSelecting,
                        action: thumbnailClicked
                    )
                }

                summaryColumn
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])

                trailingActions(hasSpeakers: hasSpeakers)
            }
            // Any click on the top line — play, the text, a control — puts the
            // arrow keys here, alongside whatever the click does. The open
            // content below is left out, so selecting transcript text keeps
            // that text's own ⌘C.
            .simultaneousGesture(
                TapGesture().onEnded { if !isSelecting { selection?.onClick() } },
                including: selection != nil ? .all : .subviews
            )

            detailSection
        }
        .padding(.vertical, Space.s4 + Space.s1)
        .padding(.horizontal, Space.s6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if selection?.isSelected == true, isSelecting {
                ConcentricRectangle(inset: Space.s2) { $0.fill(Palette.wellFill) }
                    .padding(Space.s2)
            } else if isCurrent {
                keyboardSelectionRing
            }
        }
        .contentShape(Rectangle())
        // Selecting, the whole row is one target and nothing under it plays,
        // opens or selects text.
        .overlay {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    if NSEvent.modifierFlags.contains(.shift) {
                        selection?.onExtend()
                    } else {
                        selection?.onToggle()
                    }
                }
                .allowsHitTesting(isSelecting)
                .accessibilityHidden(true)
        }
        .gesture(
            TapGesture().modifiers(.command).onEnded { selection?.onToggle() },
            including: selection != nil && !isSelecting ? .all : .subviews
        )
        .gesture(
            TapGesture().modifiers(.shift).onEnded { selection?.onExtend() },
            including: selection != nil && !isSelecting ? .all : .subviews
        )
        .contextMenu {
            if !isSelecting { rowMenu(hasSpeakers: hasSpeakers) }
        }
        .onHover { isHovering = $0 }
        .animation(motion.hover, value: revealsSecondaryActions)
        // The row's controls as VoiceOver actions, so none needs hunting for.
        .accessibilityActions {
            if !isSelecting {
                if canPlay {
                    Button(isPlaying ? "Pause playback" : resumeLabel ?? "Play recording", action: onPlay)
                }
                if entry.videoFileName != nil {
                    Button("Watch screen video", action: watchVideo)
                }
                if !entry.transcriptIsPlaceholder {
                    Button("Copy transcript", action: copyActiveTranscript)
                    Button(isExpanded ? "Close recording" : "Open recording", action: toggleExpanded)
                }
                Button(entry.isFavorited ? "Remove from Favorites" : "Add to Favorites", action: onToggleFavorite)
                if let app = entry.pastedInto, let onShowApp = selection?.onShowApp {
                    Button(Self.showAppTitle(app)) { onShowApp(app) }
                }
                if let transcriptPhase, transcriptPhase != .stopping {
                    Button("Stop transcribing") { regenerator.stop(entry.id) }
                }
                if !isInFlight {
                    Button("Delete recording", role: .destructive, action: onDelete)
                }
            }
        }
        .confirmationDialog(
            "Delete the original recording?",
            isPresented: $confirmingDeleteOriginal
        ) {
            Button("Delete Original", role: .destructive, action: deleteOriginal)
        } message: {
            Text("The recording with silence removed and its transcript stay. This can't be undone.")
        }
        .confirmationDialog(
            "Delete the screen video?",
            isPresented: $confirmingDeleteVideo
        ) {
            Button("Delete Video", role: .destructive, action: deleteVideo)
        } message: {
            Text(videoBytes > 0
                ? "This frees \(videoBytes.formattedDiskSize). The audio and its transcript stay. This can't be undone."
                : "The audio and its transcript stay. This can't be undone.")
        }
        .onDisappear { copyResetTask?.cancel() }
    }

    private var videoURL: URL? { RecordingHistoryStore.shared.videoURL(for: entry) }

    /// The audio's play button: the head of a row, or beside its actions where
    /// the video's thumbnail has that place.
    private func playButton(symbol: String) -> some View {
        IconButton(
            isPlaying ? "pause.fill" : symbol,
            label: !canPlay
                ? noAudioReason
                : isPlaying
                ? "Pause playback"
                : isLoadedInPlayer
                    ? "Resume playback"
                    : resumeLabel ?? "Play recording from \(RecordingDateFormat.rowLabel(entry.createdAt))",
            tint: isPlaying || isLoadedInPlayer ? Palette.ink : nil,
            action: onPlay
        )
        .disabled(!canPlay)
    }

    // MARK: - Summary (the closed row)

    /// The two lines every row shows. When the row can open, they are the
    /// button that opens it.
    @ViewBuilder
    private var summaryColumn: some View {
        let lines = VStack(alignment: .leading, spacing: Space.s1) {
            titleLine
            secondLine
        }
        if canExpand && !isSelecting {
            Button(action: summaryClicked) {
                lines.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Closes this recording" : expandHint)
            .overlayPreferenceValue(PastedIntoBounds.self) { pastedIntoButton(at: $0) }
        } else {
            lines
        }
    }

    private var expandHint: String {
        if let passage = searchPassage, case .insight = passage.place { return "Opens its \(passage.label) tab" }
        return offersInsightTabs ? "Shows the transcript, summary and action items" : "Shows the full transcript"
    }

    private func toggleExpanded() {
        if !isExpanded, let passage = searchPassage { selectedTab = passage.tab }
        withAnimation(motion.layout) { isExpanded.toggle() }
    }

    /// A plain click opens the row; ⌘- and ⇧-click keep selecting it, as they
    /// do anywhere else on the row (the text is a button, so the row's own
    /// modifier taps never see them).
    private func summaryClicked() {
        if !selectedByModifier() { toggleExpanded() }
    }

    private func thumbnailClicked() {
        if !selectedByModifier() { watchVideo() }
    }

    private func selectedByModifier() -> Bool {
        let flags = NSEvent.modifierFlags
        if let selection, flags.contains(.command) {
            selection.onToggle()
        } else if let selection, flags.contains(.shift) {
            selection.onExtend()
        } else {
            return false
        }
        return true
    }

    /// "19:08  🎙 6 sec · GPT Transcribe · OpenAI  [☑ 3 action items]".
    /// VoiceOver reads the full date, since the visible time leans on the
    /// section header for the day.
    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
            Text(dateStyle.label(entry.createdAt))
                .typo(.headline)
                .foregroundStyle(Palette.ink)
                .fixedSize()
                .accessibilityLabel(RecordingDateFormat.rowLabel(entry.createdAt))

            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                if showsTypeBadge {
                    Image(systemName: (entry.source ?? .dictation).symbolName)
                        .font(Typo.micro)
                        .accessibilityLabel((entry.source ?? .dictation).displayName)
                }
                if let app = entry.pastedInto {
                    metaLine(pastedInto: app)
                } else if let fileName = entry.sourceFileName {
                    metaLine(fileName: fileName)
                } else {
                    Text(metaLine)
                        .typo(.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .truncationMode(.tail)
                        // The thumbnail shows it; VoiceOver is told.
                        .accessibilityLabel(entry.videoFileName == nil ? metaLine : "with screen video, \(metaLine)")
                }
            }
            .foregroundStyle(faintInk)
            .help(metaLine)
        }
        .accessibilityElement(children: .combine)
    }

    /// `metaLine` drawn with the app as its icon and name: "48 sec · ▣ Slack ·
    /// GPT Transcribe · OpenAI". On a narrow row the model gives way first:
    /// cut short, then left out.
    private func metaLine(pastedInto app: RecordingHistoryEntry.PasteDestination) -> some View {
        ViewThatFits(in: .horizontal) {
            if let model = modelMetaPart {
                metaLine(pastedInto: app, model: model)
            }
            metaLine(pastedInto: app, model: nil)
        }
        .typo(.caption)
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private func metaLine(pastedInto app: RecordingHistoryEntry.PasteDestination, model: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            Text(leadingMetaParts.joined(separator: " · "))
                .monospacedDigit()
                .layoutPriority(2)
            metaSeparator
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                AppIconView(bundleID: app.bundleID)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                Text(app.name)
            }
            .anchorPreference(key: PastedIntoBounds.self, value: .bounds) { $0 }
            .layoutPriority(1)
            if let model {
                metaSeparator
                Text(model)
                    .frame(minWidth: 60, idealWidth: 60, maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// `metaLine` for an imported file: "interview-anna.m4a · 48 min · Parakeet
    /// TDT v3 · On this Mac". A long name is cut in the middle, keeping its
    /// start and extension; only when that leaves too little of it does the
    /// model go.
    private func metaLine(fileName: String) -> some View {
        let facts = leadingMetaParts.joined(separator: " · ")
        let name = Text(HistorySearch.highlighted(fileName, query: highlight))
        return ViewThatFits(in: .horizontal) {
            if let model = modelMetaPart {
                metaLine(name: name, facts: "\(facts) · \(model)")
                metaLine(
                    name: name.frame(minWidth: 140, idealWidth: 140, maxWidth: .infinity, alignment: .leading),
                    facts: "\(facts) · \(model)"
                )
            }
            metaLine(name: name, facts: facts)
        }
        .typo(.caption)
        .lineLimit(1)
        .truncationMode(.middle)
    }

    private func metaLine(name: some View, facts: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            name
            metaSeparator
            Text(facts)
                .monospacedDigit()
                .layoutPriority(1)
        }
    }

    private var metaSeparator: some View {
        Text("·")
            .layoutPriority(2)
            .accessibilityHidden(true)
    }

    /// The click target over the app in the meta line. It lies over the
    /// button that opens the row, as a button inside that button's label
    /// would never get the click.
    @ViewBuilder
    private func pastedIntoButton(at bounds: Anchor<CGRect>?) -> some View {
        if let bounds, let app = entry.pastedInto, let selection, let onShowApp = selection.onShowApp {
            GeometryReader { proxy in
                let frame = proxy[bounds].insetBy(dx: -Space.s1, dy: -Space.s1)
                Button {
                    // ⌘ and ⇧ still select the row, as anywhere else on it.
                    if NSEvent.modifierFlags.isDisjoint(with: [.command, .shift]) {
                        onShowApp(app)
                    } else {
                        summaryClicked()
                    }
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .help(Self.showAppTitle(app))
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
            }
            // The row's text names the app, and its VoiceOver actions filter.
            .accessibilityHidden(true)
        }
    }

    private static func showAppTitle(_ app: RecordingHistoryEntry.PasteDestination) -> String {
        "Show only takes pasted into \(app.name)"
    }

    /// "31 min · 3 action items · GPT Transcribe · OpenAI", with an imported
    /// file's name ahead of it all and the app a take was pasted into before
    /// the model: most useful first, so
    /// a narrow row loses the provider, not the count; the kind is the glyph
    /// (VoiceOver names it) and the whole line is the tooltip. A row without
    /// a transcript leaves its model out — the notice names it where it can
    /// be acted on.
    private var metaLine: String {
        ([entry.sourceFileName] + leadingMetaParts + [entry.pastedInto?.name, modelMetaPart])
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// The meta line up to the app and the model.
    private var leadingMetaParts: [String] {
        var parts = [Self.durationLabel(entry.durationSeconds)]
        if let count = entry.actionItems?.items.count, count > 0 {
            parts.append(count == 1 ? "1 action item" : "\(count) action items")
        }
        return parts
    }

    /// What made the text the row shows: its model, or the user.
    private var modelMetaPart: String? {
        if entry.transcriptIsPlaceholder { return nil }
        return entry.transcriptIsEdited ? TranscriptEditor.editedTitle : modelLabel
    }

    /// "6 sec", "31 min", "1 h 05 min" — words, so a length never reads as
    /// a clock time beside the row's own time.
    static func durationLabel(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "\(total) sec" }
        if total < 3600 { return "\(max(1, Int((Double(total) / 60).rounded()))) min" }
        let minutes = (total % 3600) / 60
        return "\(total / 3600) h \(minutes < 10 ? "0" : "")\(minutes) min"
    }

    /// "GPT Transcribe · OpenAI" or "Parakeet TDT v3 · On this Mac" — the
    /// Models pane's spelling, so a cloud model always says where audio went.
    private var modelLabel: String? { Self.modelLabel(for: entry) }

    /// Nil for text the user edited: no model wrote it.
    static func modelLabel(for entry: RecordingHistoryEntry) -> String? {
        if entry.transcriptIsEdited { return nil }
        let stored = HistoryFilter.storedModelName(of: entry)
        guard let id = entry.modelId, let model = ModelCatalog.model(for: id) else { return stored }
        // Merged since into another model, it keeps the name it was saved with.
        return model.id == id ? model.nameWithSource : stored.map { "\($0) · \(model.sourceName)" }
    }

    /// The closed row's second line: the transcript's first line, or what the
    /// row is waiting on. Hidden while open — the transcript is right below.
    @ViewBuilder
    private var secondLine: some View {
        if entry.transcriptIsPlaceholder {
            if isInFlight {
                transcribingNotice
            } else if let status = HistorySearch.untranscribedStatus(of: entry) {
                failureSentence(status)
            }
        } else if !showsOpenContent {
            previewLine
        }
    }

    /// One line: the summary's first sentence when a conversation has one (the
    /// best handle on which meeting it was), otherwise the transcript. While
    /// searching it is the transcript, starting near the first match, or the
    /// passage that matched elsewhere, led by where: "Summary: …The date holds
    /// if the billing page is finished by Friday."
    private var previewLine: some View {
        (searchPassage.map(passageLine) ?? Text(HistorySearch.highlighted(previewText, query: highlight)))
            .typo(.body)
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var searchPassage: HistorySearch.Passage? {
        HistorySearch.passage(of: entry, query: highlight)
    }

    private func passageLine(_ passage: HistorySearch.Passage) -> Text {
        // A result's title is searched too; the other labels are the app's.
        let label = passage.tab.isCustom
            ? HistorySearch.highlighted(passage.label, query: highlight)
            : AttributedString(passage.label)
        return Text(label + AttributedString(": ")).foregroundStyle(Palette.inkMuted)
            + Text(HistorySearch.highlighted(passage.text, query: highlight))
    }

    /// Works on a window of a few hundred characters, never the whole
    /// transcript: an hour-long conversation is one line here.
    private var previewText: String {
        let isSearching = HistorySearch.isActive(highlight)
        if isConversation, !isSearching, let summary = entry.summary?.text,
           let sentence = Self.firstSentence(of: String(summary.prefix(Self.previewWindow))) {
            return sentence
        }
        let transcript = entry.transcript
        var start = transcript.startIndex
        if isSearching,
           let hit = HistorySearch.terms(in: highlight)
            .compactMap({ transcript.range(of: $0, options: HistorySearch.options)?.lowerBound })
            .min() {
            start = HistorySearch.previewStart(showing: hit, in: transcript, from: start)
        }
        let end = transcript.index(start, offsetBy: Self.previewWindow, limitedBy: transcript.endIndex) ?? transcript.endIndex
        let window = SearchSnippet.collapsed(displayText(String(transcript[start..<end]))[...])
        return start == transcript.startIndex ? window : "…" + window
    }

    /// Characters the preview reads; far more than one line ever shows.
    private static let previewWindow = 300

    /// The text up to and including its first ". ", or nil for an empty one.
    static func firstSentence(of text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        guard !trimmed.isEmpty else { return nil }
        guard let end = trimmed.range(of: ". ") else { return trimmed }
        return String(trimmed[..<end.lowerBound]) + "."
    }

    /// The keyboard selection: the plate's hover fill inside the HUD's focus
    /// ring (2pt of accent — ink — at 60%, solid under Increase Contrast), at
    /// the Select… wash's inset so the two selections share a shape.
    private var keyboardSelectionRing: some View {
        ConcentricRectangle(inset: Space.s2) { shape in
            shape.fill(Palette.plateHover(increaseContrast: increaseContrast))
                .overlay(shape.strokeBorder(Palette.accent.opacity(increaseContrast ? 1 : 0.6), lineWidth: 2))
        }
        .padding(Space.s2)
    }

    /// Stands in for the play tile while selecting, at the same size so the
    /// row doesn't shift. A real toggle named by the row's date, so VoiceOver
    /// and the keyboard can select without the click target over the row.
    private func selectionCheckbox(_ selection: RecordingRowSelection) -> some View {
        let label = RecordingDateFormat.rowLabel(entry.createdAt)
        return Toggle(label, isOn: Binding(
            get: { selection.isSelected },
            set: { _ in selection.onToggle() }
        ))
        .toggleStyle(.checkbox)
        .labelsHidden()
        .accessibilityLabel(label)
        .frame(width: Self.leadingColumn, height: Self.leadingColumn)
    }

    // MARK: - Actions

    /// ⋯ · the audio, on a row whose head is its video · star · Copy · disclosure. All
    /// but ⋯ are always shown, the star as an outline or filled; ⋯ appears on hover, keyboard focus or an
    /// open row (its slot is kept, so columns line up down the list).
    /// Everything is also in the context menu and the VoiceOver actions. A row
    /// still in flight offers neither re-transcription nor delete.
    @ViewBuilder
    private func trailingActions(hasSpeakers: Bool) -> some View {
        if isSelecting {
            if entry.isFavorited {
                Image(systemName: "star.fill")
                    .font(Typo.body)
                    .foregroundStyle(Palette.favorite)
                    .frame(width: FormMetrics.iconButton, height: FormMetrics.iconButton)
                    .accessibilityLabel("Favorite")
            }
        } else {
            HStack(spacing: Space.s1) {
                if let transcriptPhase, transcriptPhase != .waiting, !isInFlight {
                    regenerateProgress
                }
                IconMenu(label: "More actions for this recording") { rowMenu(hasSpeakers: hasSpeakers) }
                    .focused($focusedControl, equals: .more)
                    .opacity(revealsSecondaryActions ? 1 : 0)
                    .popover(isPresented: $showRegenerateMenu, arrowEdge: .bottom) {
                        regeneratePopup
                    }
                    .popover(isPresented: $showRenameSpeakers, arrowEdge: .bottom) {
                        speakerNamePopover
                            .onDisappear { onRenameSpeakers(speakerNameDrafts) }
                    }
                    .popover(isPresented: $showCustomPromptFromMenu, arrowEdge: .bottom) {
                        customPromptPopover { showCustomPromptFromMenu = false }
                    }
                if videoURL != nil {
                    playButton(symbol: "headphones")
                }
                IconToggle(
                    isOn: Binding(get: { entry.isFavorited }, set: { _ in onToggleFavorite() }),
                    on: ("star.fill", "Remove from Favorites"),
                    off: ("star", "Add to Favorites"),
                    onTint: Palette.favorite
                )
                .focused($focusedControl, equals: .star)
                if entry.transcriptIsPlaceholder {
                    actionSlot
                } else {
                    IconButton(
                        copied ? "checkmark" : "doc.on.doc",
                        label: copied ? "Copied" : "Copy transcript",
                        tint: copied ? Palette.signalReady : nil,
                        action: copyActiveTranscript
                    )
                }
                if canExpand {
                    IconButton(
                        isExpanded ? "chevron.up" : "chevron.down",
                        label: isExpanded ? "Close recording" : (offersInsightTabs ? "Open conversation" : "Show full transcript"),
                        action: toggleExpanded
                    )
                } else {
                    actionSlot
                }
            }
        }
    }

    /// An empty 28pt slot, so a row without a control there keeps the column.
    private var actionSlot: some View {
        Color.clear
            .frame(width: FormMetrics.iconButton, height: FormMetrics.iconButton)
            .accessibilityHidden(true)
    }

    /// The ⋯ menu, mirrored as the row's context menu.
    @ViewBuilder
    private func rowMenu(hasSpeakers: Bool) -> some View {
        Button("Copy Transcript", action: copyActiveTranscript)
            .disabled(entry.transcriptIsPlaceholder)
        Button(entry.isFavorited ? "Remove from Favorites" : "Add to Favorites", action: onToggleFavorite)

        Divider()

        if let transcriptPhase {
            Button("Stop Transcribing") { regenerator.stop(entry.id) }
                .disabled(transcriptPhase == .stopping)
        } else if !isInFlight {
            Button(entry.transcriptIsPlaceholder ? "Transcribe With…" : "Transcribe Again With…") {
                presentAfterMenu { showRegenerateMenu = true }
            }
            .disabled(!hasAudio)
        }
        if hasSpeakers {
            Button("Name Speakers…") {
                speakerNameDrafts = entry.speakerNames ?? [:]
                speakerQuotes = SpeakerRelabeler.quotes(in: entry.transcript)
                presentAfterMenu { showRenameSpeakers = true }
            }
        }

        if !entry.transcriptIsPlaceholder {
            Section("AI · sends the transcript to OpenAI") {
                Button(entry.hasInsight(.summary) ? "Regenerate Summary" : "Summarize") {
                    generate(.summary)
                }
                .disabled(insights.isRunning(entryID: entry.id, kind: .summary))
                Button(entry.hasInsight(.actionItems) ? "Regenerate Action Items" : "Find Action Items") {
                    generate(.actionItems)
                }
                .disabled(insights.isRunning(entryID: entry.id, kind: .actionItems))
                Button("Ask AI…") {
                    presentAfterMenu { showCustomPromptFromMenu = true }
                }
            }
        }

        Divider()

        exportMenu
        Button("Show in Finder", action: revealAudio)
            .disabled(!hasAudio)

        if let original = entry.originalAudio, RecordingHistoryStore.shared.hasOriginalAudio(entry) {
            Section("Original · \(Self.durationLabel(original.durationSeconds))") {
                Button("Play Original", action: playOriginal)
                Button("Show Original in Finder", action: revealOriginal)
                Button("Delete Original…", role: .destructive) {
                    presentAfterMenu { confirmingDeleteOriginal = true }
                }
                // Without the row's own audio, it is the only audio left.
                .disabled(!hasAudio)
            }
        }

        if entry.videoFileName != nil {
            Section("Screen Video") {
                Button("Watch Video", action: watchVideo)
                Button("Show Video in Finder", action: revealVideo)
                Button("Delete Video…", role: .destructive) {
                    videoBytes = RecordingHistoryStore.shared.videoBytes(for: entry)
                    presentAfterMenu { confirmingDeleteVideo = true }
                }
            }
        }

        if !isInFlight {
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
    }

    /// Export ▸: the active transcript as a document or as text, and the audio
    /// and screen video as they are on disk. A row without a transcript has
    /// only its recording to give.
    private var exportMenu: some View {
        Menu("Export") {
            Group {
                Button(TranscriptExport.Format.markdown.menuTitle) { export(.markdown) }
                Button(TranscriptExport.Format.plainText.menuTitle) { export(.plainText) }
            }
            .disabled(entry.transcriptIsPlaceholder)
            Divider()
            Button(RecordingExport.audioMenuTitle(for: entry)) { RecordingExport.saveAudio(entry) }
                .disabled(!hasAudio)
            if entry.videoFileName != nil {
                Button(RecordingExport.videoMenuTitle) { RecordingExport.saveVideo(entry) }
            }
        }
    }

    private func export(_ format: TranscriptExport.Format) {
        RecordingExport.save(entry, as: format, modelLabel: modelLabel)
    }

    /// A popover asked for while its menu is still closing is dropped, so the
    /// flag is set a beat after the menu goes away.
    private func presentAfterMenu(_ present: @escaping () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            present()
        }
    }

    private func revealAudio() {
        let url = RecordingHistoryStore.shared.audioURL(for: entry)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            HistoryFolder.reveal()
        }
    }

    /// The untouched recording "Remove silence" kept beside this one. Played
    /// under the row's id, so the row's play button pauses it and the open
    /// row's strip follows it.
    private func playOriginal() {
        guard let url = RecordingHistoryStore.shared.originalAudioURL(for: entry) else { return }
        HistoryAudioPlayer.shared.play(
            .init(id: entry.id, url: url, isOriginal: true),
            expectedDuration: entry.originalAudio?.durationSeconds ?? 0
        )
    }

    private func revealOriginal() {
        guard let url = RecordingHistoryStore.shared.originalAudioURL(for: entry),
              FileManager.default.fileExists(atPath: url.path) else {
            HistoryFolder.reveal()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func deleteOriginal() {
        let player = HistoryAudioPlayer.shared
        if player.source?.url == RecordingHistoryStore.shared.originalAudioURL(for: entry) { player.stop() }
        RecordingHistoryStore.shared.removeOriginalAudio(entryID: entry.id)
    }

    /// Opens the conversation's screen video in the Mac's own video player:
    /// full screen, scrubbing and picture in picture, all where the user knows
    /// them. The row's audio pauses first, as they are the same words.
    private func watchVideo() {
        guard let url = existingVideo() else { return }
        let player = HistoryAudioPlayer.shared
        if player.currentID == entry.id { player.pause() }
        if !NSWorkspace.shared.open(url) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func revealVideo() {
        guard let url = existingVideo() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// The video's file, or nil — and the folder it should be in, opened — when
    /// it has been moved or deleted behind the app's back.
    private func existingVideo() -> URL? {
        guard let url = RecordingHistoryStore.shared.videoURL(for: entry),
              FileManager.default.fileExists(atPath: url.path) else {
            HistoryFolder.reveal()
            return nil
        }
        return url
    }

    private func deleteVideo() {
        if let videoURL { ScreenVideoThumbnails.shared.forget(videoURL) }
        RecordingHistoryStore.shared.removeVideo(entryID: entry.id)
    }

    private func copyActiveTranscript() {
        guard !entry.transcriptIsPlaceholder else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(entry.displayTranscript, forType: .string)
        copied = true
        AccessibilityNotification.Announcement("Copied").post()
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }

    /// A spinner while this row re-transcribes; how far along is said under
    /// the row (`regenerateDetail`).
    private var regenerateProgress: some View {
        ProgressView()
            .controlSize(.small)
            .scaleEffect(0.7)
            .frame(width: Space.s6, height: Space.s6)
            .frame(minHeight: FormMetrics.iconButton)
            .padding(.horizontal, Space.s2)
            .help(regenerator.progress.detail.map { "Transcribing again. \($0)" } ?? "Transcribing again…")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Transcribing again")
            .accessibilityValue(regenerator.progress.detail ?? "")
    }

    /// "Transcribing again · About 4 minutes left" for a long recording, or that
    /// it is waiting or stopping. An in-flight row's own notice says all this.
    private var regenerateStatus: String? {
        guard let transcriptPhase, !isInFlight else { return nil }
        guard transcriptPhase == .running else { return TranscriptQueue.title(for: transcriptPhase) }
        return regenerator.progress.detail.map {
            "\(entry.transcriptIsPlaceholder ? "Transcribing" : "Transcribing again") · \($0)"
        }
    }

    private func regenerateDetail(_ status: String) -> some View {
        HStack(spacing: Space.s4) {
            Text(status)
                .typo(.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.inkMuted)
            stopButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Stops this row's transcription from the line that says how far it is:
    /// while it waits, and once it has something to say. A short one is over
    /// before anyone could press it.
    @ViewBuilder
    private var stopButton: some View {
        let isShown = switch transcriptPhase {
        case .waiting: true
        case .running: regenerator.progress.detail != nil && !paneStopsTranscription
        case .stopping, nil: false
        }
        if isShown {
            Button("Stop") { regenerator.stop(entry.id) }
                .buttonTier(.secondary)
                .controlSize(.small)
                .fixedSize()
                .help("Stop transcribing this recording")
                .accessibilityLabel("Stop transcribing")
        }
    }

    // MARK: - Detail (under the closed row)

    /// What sits under the two lines: the open row's content, a failed take's
    /// recovery buttons (always), and any job's progress or failure.
    @ViewBuilder
    private var detailSection: some View {
        let downloading = transcriptPhase == .running ? regenerator.downloadingModelID : nil
        let regenDetail = regenerateStatus
        let regenFailure = regenerator.failures[entry.id]
        let showsRecovery = entry.transcriptIsPlaceholder && !isInFlight && transcriptPhase == nil
        if showsOpenContent || showsRecovery || downloading != nil || regenDetail != nil || regenFailure != nil || !failedKinds.isEmpty {
            VStack(alignment: .leading, spacing: Space.s4) {
                if showsOpenContent {
                    openContent
                }
                if showsRecovery {
                    if !hasAudio { noAudioNote }
                    recoveryButtons
                        .disabled(!hasAudio)
                }
                if let downloading {
                    modelDownloadNotice(downloading)
                }
                if let regenDetail {
                    regenerateDetail(regenDetail)
                }
                insightFailures
                if let regenFailure {
                    regenerationFailureNote(regenFailure, showsRecovery: showsRecovery)
                }
            }
            .padding(.leading, Self.textColumnInset)
            .transition(.opacity)
        }
    }

    /// The open row: the full transcript, or — for a conversation, or a
    /// dictation that has an insight — a segmented picker over Transcript /
    /// Summary / Action Items / results, with Ask AI… beside it.
    @ViewBuilder
    private var openContent: some View {
        let tabs = InsightTab.visible(for: entry, generator: insights, includingBuiltIns: offersInsightTabs)
        VStack(alignment: .leading, spacing: Space.s4) {
            if !canPlay {
                noAudioNote
            } else {
                HistoryPlayerStrip(entry: entry, audioURL: RecordingHistoryStore.shared.audioURL(for: entry)) {
                    if !isSelecting { selection?.onClick() }
                }
            }
            if tabs.count > 1 {
                HStack(alignment: .center, spacing: Space.s4) {
                    InsightTabBar(entry: entry, tabs: tabs, selection: tabBinding(in: tabs))
                    Spacer(minLength: Space.s4)
                    if offersInsightTabs {
                        askAIButton
                    }
                }
            }
            switch shownTab(in: tabs) {
            case .transcript:
                transcriptSection
            case .summary:
                insightPane(.summary)
            case .actionItems:
                insightPane(.actionItems)
            case .custom(let id):
                insightPane(.custom(id))
            }
        }
        .animation(motion.layout, value: shownTab(in: tabs))
    }

    /// What went wrong, the way out of it, and a ✕.
    private func regenerationFailureNote(_ failure: RegenerationFailure, showsRecovery: Bool) -> some View {
        WarningNote(message: failure.message) {
            regenerationRemedy(failure, showsRecovery: showsRecovery)
                .buttonTier(.secondary)
                .controlSize(.small)
            IconButton("xmark", label: "Dismiss") { regenerator.dismissFailure(of: entry.id) }
        }
    }

    @ViewBuilder
    private func regenerationRemedy(_ failure: RegenerationFailure, showsRecovery: Bool) -> some View {
        switch failure.remedy {
        case .addKey(let provider) where !provider.hasAPIKey:
            Button("Add API Key…") { SettingsRouter.shared.showAPIKey(of: provider) }
                .help("Open Models to add \(provider.apiKeyPhrase)")
        case .checkKey(let provider):
            Button("Check API Key") { SettingsRouter.shared.showAPIKey(of: provider) }
                .help("Open Models to check your \(provider.displayName) API key")
        case .tryAgain, .addKey:
            // The buttons above may offer this very model already.
            let plan = showsRecovery ? recoveryPlan : RecoveryPlan()
            if ![plan.lead?.modelId, plan.secondary?.modelId].contains(failure.modelID) {
                Button("Try Again") { regenerate(with: failure.modelID) }
                    .disabled(!hasAudio)
                    .help(ModelCatalog.model(for: failure.modelID).map { "Try \($0.displayName) again" } ?? "Try again")
            }
        case nil:
            EmptyView()
        }
    }

    private var noAudioNote: some View {
        Label(noAudioReason, systemImage: "waveform.slash")
            .typo(.caption)
            .foregroundStyle(Palette.inkMuted)
    }

    private var askAIButton: some View {
        Button {
            showCustomPrompt = true
        } label: {
            Label("Ask AI…", systemImage: "sparkles")
        }
        .buttonTier(.secondary)
        .controlSize(.small)
        .fixedSize()
        .help("Run your own instruction on this transcript. \(Self.sendsTranscript)")
        .popover(isPresented: $showCustomPrompt, arrowEdge: .bottom) {
            customPromptPopover { showCustomPrompt = false }
        }
    }

    /// `.id(kind)` so two custom results don't share one pane's state (its
    /// copy confirmation) across a tab swap.
    private func insightPane(_ kind: InsightKind) -> some View {
        InsightPane(
            entry: entry,
            kind: kind,
            sendsTranscriptNote: Self.sendsTranscript,
            onToggleActionItem: onToggleActionItem,
            onRemove: { onRemoveInsight(kind) },
            onRegenerate: { generate(kind) }
        )
        .id(kind)
    }

    /// The tab actually drawn. A remembered choice can outlive what it points
    /// at, so a tab that is no longer on offer falls back to the transcript.
    private func shownTab(in tabs: [InsightTab]) -> InsightTab {
        tabs.contains(selectedTab) ? selectedTab : .transcript
    }

    private func tabBinding(in tabs: [InsightTab]) -> Binding<InsightTab> {
        Binding(
            get: { shownTab(in: tabs) },
            set: { selectedTab = $0 }
        )
    }

    /// Every insight leaves the Mac, even for a recording transcribed locally.
    private static let sendsTranscript = "Sends the transcript to OpenAI (\(ActionRunner.modelId))."

    /// Starts a generation and opens the row on its view right away, where
    /// the running tab shows progress. Finishing only selects the result: by
    /// then the user may have closed this row or opened another. Started from
    /// the action rather than a `.task`: rows are lazy, and scrolling this one
    /// away must not cancel a paid-for request.
    private func generate(_ kind: InsightKind) {
        selectedTab = kind.tab
        withAnimation(motion.layout) { isExpanded = true }
        Task {
            if await insights.generate(entry: entry, kind: kind) {
                selectedTab = kind.tab
            }
        }
    }

    /// Runs a newly typed instruction and opens the row on the view it landed
    /// in, by the id the generator hands back.
    private func runCustom(instruction: String) {
        withAnimation(motion.layout) { isExpanded = true }
        Task {
            guard let id = await insights.generateCustom(
                entry: entry,
                instruction: instruction,
                replacing: nil
            ) else { return }
            selectedTab = .custom(id)
        }
    }

    private func customPromptPopover(close: @escaping () -> Void) -> some View {
        CustomPromptPopover(
            usedCount: insights.usedCustomSlots(for: entry),
            maxCount: RecordingHistoryEntry.maxCustomInsights,
            failureMessage: insights.customFailure(entryID: entry.id),
            onDismissFailure: { insights.dismissCustomFailure(entryID: entry.id) }
        ) { instruction in
            close()
            runCustom(instruction: instruction)
        }
    }

    // MARK: - Failures

    /// One note per failing job: what went wrong, and the way out of it.
    @ViewBuilder
    private var insightFailures: some View {
        ForEach(failedKinds, id: \.self) { kind in
            if let message = insights.failure(entryID: entry.id, kind: kind) {
                WarningNote(message: message) {
                    Button("Dismiss") { dismissFailure(kind) }
                        .buttonTier(.secondary)
                        .controlSize(.small)
                        .help("Hide this message")
                    // A missing API key is the one failure this row cannot fix.
                    if !insights.hasAPIKey {
                        Button("Open Models") { SettingsRouter.shared.showAPIKey(of: .openAI) }
                            .buttonStyle(TextLinkButtonStyle(font: Typo.captionMedium))
                            .help("Open Models to add an OpenAI API key")
                    }
                }
            }
        }
    }

    /// Which jobs this row has a failure for, in a stable order: built-ins,
    /// then custom results in tab order, then refused new results (stored
    /// nowhere, so this is the only place they can be read).
    private var failedKinds: [InsightKind] {
        var ordered = InsightKind.builtIns.filter {
            insights.failure(entryID: entry.id, kind: $0) != nil
        }
        let customFailures = insights.customFailures(entryID: entry.id)
        guard !customFailures.isEmpty else { return ordered }

        let storedIDs = entry.customInsightList.map(\.id)
        ordered += storedIDs
            .filter { customFailures[$0] != nil }
            .map(InsightKind.custom)
        ordered += customFailures.keys
            .filter { !storedIDs.contains($0) }
            .sorted { $0.uuidString < $1.uuidString }
            .map(InsightKind.custom)
        return ordered
    }

    /// A custom failure is parked on its job and on the recording (where the
    /// form reads it), so dismissing it clears both.
    private func dismissFailure(_ kind: InsightKind) {
        insights.dismissFailure(entryID: entry.id, kind: kind)
        if kind.isCustom {
            insights.dismissCustomFailure(entryID: entry.id)
        }
    }

    // MARK: - Transcript

    /// The open row's transcript: all of a dictation; a conversation's first
    /// lines with Show More. With alternate versions, one labelled block each.
    @ViewBuilder
    private var transcriptSection: some View {
        let lineLimit = isConversation ? Self.openTranscriptLineLimit : nil
        let steppedID = steppedTranscriptID
        if entry.hasAlternateTranscripts {
            VStack(alignment: .leading, spacing: Space.s4) {
                ForEach(entry.transcriptVariants) { variant in
                    TranscriptBlockView(
                        text: displayText(variant.text),
                        shown: SpeakerRelabeler.layout(of: variant.text, names: entry.speakerNames ?? [:]),
                        highlight: highlight,
                        steppedRecordingID: variant.id == steppedID ? entry.id : nil,
                        collapsedLineLimit: lineLimit,
                        header: TranscriptBlockView.Header(
                            label: TranscriptEditor.title(of: variant, in: entry),
                            isActive: variant.id == entry.id,
                            onUse: { withAnimation(motion.layout) { onUseTranscript(variant.id) } },
                            onRemove: { onRemoveTranscript(variant.id) }
                        )
                    )
                }
            }
        } else {
            TranscriptBlockView(
                text: entry.displayTranscript,
                shown: SpeakerRelabeler.layout(of: entry.transcript, names: entry.speakerNames ?? [:]),
                highlight: highlight,
                steppedRecordingID: steppedID == nil ? nil : entry.id,
                collapsedLineLimit: lineLimit,
                header: nil
            )
        }
    }

    /// The version ⌘G steps through while searching: the current one, or when
    /// only an older version has the words, the first that does.
    private var steppedTranscriptID: UUID? {
        guard HistorySearch.isActive(highlight) else { return nil }
        guard entry.hasAlternateTranscripts else { return entry.id }
        return entry.transcriptVariants.first { HistorySearch.hasMatch(in: displayText($0.text), query: highlight) }?.id
    }

    private var transcribingNotice: some View {
        let phase = transcriptPhase ?? .running
        let detail = transcriptPhase == .running ? regenerator.progress.detail : nil
        return HStack(spacing: Space.s4) {
            HStack(spacing: Space.s3) {
                if phase != .waiting {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.6)
                        .frame(width: Space.s5, height: Space.s5)
                }
                Text([TranscriptQueue.title(for: phase), detail].compactMap { $0 }.joined(separator: " · "))
                    .typo(.body)
                    .monospacedDigit()
                    .foregroundStyle(Palette.inkMuted)
            }
            .accessibilityElement(children: .combine)
            stopButton
        }
    }

    /// "Downloading Parakeet TDT v3 · 42%" while this row's re-transcription
    /// waits on a model that isn't on this Mac yet.
    private func modelDownloadNotice(_ modelId: String) -> some View {
        let name = ModelCatalog.model(for: modelId)?.displayName ?? modelId
        let readiness = ModelRegistry.shared.readiness(for: modelId)
        let text: String
        switch readiness {
        case .preparing(let fraction, _) where !readiness.isLoadingOrCompiling:
            text = FailureCardCopy.historyDownloading(modelName: name, fraction: fraction)
        case .preparing, .installed:
            text = "\(FailureCardCopy.preparePhaseTitle(isLoading: true)) \(name)"
        case .notInstalled, .failed:
            text = FailureCardCopy.historyDownloading(modelName: name, fraction: nil)
        }
        return Text(text)
            .typo(.caption)
            .monospacedDigit()
            .foregroundStyle(Palette.inkMuted)
            .contentTransition(.numericText())
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Not transcribed

    /// "⚠ Not transcribed. You're offline…", in the failure card's own words.
    /// "⚠ Not transcribed. You're offline." — the reason's first sentence,
    /// without the lead that says the same as the label; the buttons below say
    /// the rest. The whole message is the tooltip and what VoiceOver reads. A
    /// recording saved for later (Stop & Save) says "Not transcribed yet"
    /// beside a plain waveform: nothing went wrong.
    private func failureSentence(_ status: RecordingHistoryEntry.Status) -> some View {
        let message = String(status.message.trimmingPrefix("Transcription failed: "))
        let reason = Self.firstSentence(of: message) ?? message
        let isDeferred = status.kind == .deferred
        let label = HistorySearch.label(for: status)
        return HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Image(systemName: isDeferred ? "waveform" : "exclamationmark.triangle.fill")
                .font(Typo.caption)
                .foregroundStyle(isDeferred ? Palette.inkMuted : Palette.signalWarn)
                .accessibilityHidden(true)
            (Text("\(label). ").foregroundStyle(Palette.ink)
                + Text(HistorySearch.highlighted(reason, query: highlight)).foregroundStyle(Palette.inkMuted))
                .typo(.body)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .help(status.message)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label). \(status.message)")
    }

    /// One recommended way out, prominent, then a quieter second choice and
    /// every other model in a menu. Worked out once per pass and handed to
    /// each candidate layout.
    private var recoveryButtons: some View {
        let plan = recoveryPlan
        return VStack(alignment: .leading, spacing: Space.s3) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s4) {
                    recoveryLead(plan)
                    recoverySecondary(plan)
                    otherModelButton
                }
                VStack(alignment: .leading, spacing: Space.s3) {
                    recoveryLead(plan)
                    HStack(spacing: Space.s4) {
                        recoverySecondary(plan)
                        otherModelButton
                    }
                }
            }
            .controlSize(.regular)
            // Attached once, outside the candidate layouts that each hold a
            // copy of the button; anchored at the trailing end, where Other
            // Model sits in either layout.
            .popover(isPresented: $showOtherModelMenu, attachmentAnchor: .point(.bottomTrailing), arrowEdge: .bottom) {
                DropdownPopup(
                    sections: regenerateModelSections,
                    selected: nil,
                    width: Self.modelListWidth
                ) { modelId in
                    showOtherModelMenu = false
                    regenerate(with: modelId)
                }
            }
            if let note = plan.note {
                Text(note)
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Prominent for a failed take, where it is the way out. Quiet for one
    /// saved for later: the user chose not to transcribe it, and a list of
    /// such rows must not be a column of primary buttons.
    @ViewBuilder
    private func recoveryLead(_ plan: RecoveryPlan) -> some View {
        if let lead = plan.lead {
            recoveryButton(lead).buttonTier(entry.isSavedForLater ? .secondary : .primary)
        }
    }

    @ViewBuilder
    private func recoverySecondary(_ plan: RecoveryPlan) -> some View {
        if let secondary = plan.secondary {
            recoveryButton(secondary).buttonTier(.secondary)
        }
    }

    private func recoveryButton(_ choice: RecoveryChoice) -> some View {
        Button {
            regenerate(with: choice.modelId)
        } label: {
            if let systemImage = choice.systemImage {
                Label(choice.title, systemImage: systemImage)
            } else {
                Text(choice.title)
            }
        }
        .fixedSize()
        .help(choice.help)
    }

    private struct RecoveryChoice {
        let title: String
        var systemImage: String?
        let help: String
        let modelId: String
    }

    private struct RecoveryPlan {
        var lead: RecoveryChoice?
        var secondary: RecoveryChoice?
        /// Said under the buttons, e.g. that the model on this Mac may not
        /// know every language the user speaks.
        var note: String?
    }

    /// Which model leads. The one on this Mac leads when it knows the user's
    /// languages, or when the provider is out of credit (a retry would only be
    /// refused again) — the dictation card's rule. A local model that doesn't
    /// know every language the user speaks is offered second, and says so.
    private var recoveryPlan: RecoveryPlan {
        guard let model = transcribeAgainModel else { return RecoveryPlan() }
        // Saved for later: nothing failed, so there is nothing to retry or
        // route around — just the model the recording was meant for.
        if entry.isSavedForLater {
            return RecoveryPlan(lead: RecoveryChoice(
                title: "Transcribe with \(model.sectionedDisplayName)",
                help: "Transcribe this recording with \(model.displayName)",
                modelId: model.id
            ))
        }
        let retry = RecoveryChoice(
            title: model.isCloud
                ? FailureCardCopy.historyRetryTitle(cloudModelName: model.sectionedDisplayName)
                : "Transcribe with \(model.displayName)",
            help: "Try \(model.displayName) again",
            modelId: model.id
        )
        guard let provider = model.backend.cloudProvider,
              let local = localAlternative(to: model)
        else { return RecoveryPlan(lead: retry) }

        let outOfCredit = CloudCreditStatus.shared.isOutOfCredit(provider)
        var coversLanguages = true
        if case .ready(_, let covers) = local.fallback { coversLanguages = covers }
        let localChoice = RecoveryChoice(
            title: FailureCardCopy.historyLocalTitle(local.fallback, modelName: local.model.displayName),
            help: coversLanguages
                ? "\(local.model.displayName) runs on this Mac — free, private and works offline"
                : "\(local.model.displayName) runs on this Mac, but may not know every language you speak",
            modelId: local.model.id
        )
        // Groq's Whisper shares its name with the local one, so the retry
        // keeps "(Groq)" when the two would read alike.
        let retryName = model.sectionedDisplayName == local.model.displayName
            ? model.displayName
            : model.sectionedDisplayName
        let namedRetry = RecoveryChoice(
            title: FailureCardCopy.historyRetryTitle(cloudModelName: retryName),
            help: outOfCredit ? "Try \(model.displayName) again once your balance is topped up" : "Try \(model.displayName) again",
            modelId: model.id
        )
        let note = coversLanguages
            ? nil
            : "\(local.model.displayName) may not know every language you speak."
        return coversLanguages || outOfCredit
            ? RecoveryPlan(lead: localChoice, secondary: namedRetry, note: note)
            : RecoveryPlan(lead: namedRetry, secondary: localChoice, note: note)
    }

    /// Every other model, in the same list as Transcribe Again With…: "On
    /// this Mac" first, then each provider, saying what picking one takes
    /// first (a download, a key). The list is built only while the popover
    /// (on `recoveryButtons`) is open — it reads the disk, and a failed row
    /// re-renders on every download tick.
    private var otherModelButton: some View {
        Button {
            showOtherModelMenu = true
        } label: {
            HStack(spacing: Space.s2) {
                Text("Other Model")
                Image(systemName: "chevron.down")
                    .font(Typo.micro)
                    .accessibilityHidden(true)
            }
        }
        .buttonTier(.secondary)
        .fixedSize()
        .help("Transcribe with another model. Models on this Mac work offline and cost nothing.")
    }

    private func regenerate(with modelId: String) {
        regenerator.regenerate(entry: entry, modelId: modelId)
    }

    /// The model on this Mac to lead with when the take was meant for a cloud
    /// model: one already downloaded, or — while that provider is out of
    /// credit — one to download first, the same choice the dictation card
    /// makes. Reads only cached state, so it is safe in the body.
    private func localAlternative(
        to model: ModelDescriptor
    ) -> (fallback: DictationTakePolicy.LocalFallback, model: ModelDescriptor)? {
        guard let provider = model.backend.cloudProvider else { return nil }
        let canDownload = CloudCreditStatus.shared.isOutOfCredit(provider)
        guard let fallback = ModelRegistry.shared.localFallback(replacing: model.id, canDownload: canDownload),
              let local = ModelCatalog.model(for: fallback.modelID)
        else { return nil }
        return (fallback, local)
    }

    /// The model the take was meant for, or what replaced it, otherwise
    /// the active dictation model.
    private var transcribeAgainModel: ModelDescriptor? {
        if let id = entry.modelId, let model = ModelCatalog.openModel(for: id) { return model }
        return ModelRegistry.shared.activeModel
    }

    // MARK: - Popovers

    /// "Transcribe again with…": every model except the live ones, grouped
    /// "On this Mac" / by provider. No checkmark on a row without a transcript,
    /// whose model is the one that failed, or on text the user edited.
    private var regeneratePopup: some View {
        DropdownPopup(
            sections: regenerateModelSections,
            selected: entry.transcriptIsPlaceholder || entry.transcriptIsEdited
                ? nil : entry.modelId.map(MergedModels.currentID),
            width: Self.modelListWidth
        ) { modelId in
            showRegenerateMenu = false
            regenerate(with: modelId)
        }
    }

    /// The models on this Mac come first, downloaded ones ahead of the rest;
    /// what picking one will take first (a download, an API key) is said on
    /// its row, and at the row's end what this recording would cost.
    /// Downloaded is asked of the disk (`ModelStorage.isDownloaded`), not of
    /// readiness, which reads `.preparing` while a model on disk loads.
    private var regenerateModelSections: [DropdownSection<String>] {
        let registry = ModelRegistry.shared
        let today = ModelRetirement.today
        let models = ModelCatalog.all.filter { $0.isOfferedForTranscribingAgain(at: today) }
        return ModelGroup.sections(of: models).map { section in
            if let provider = section.group.provider {
                let detail = provider.hasAPIKey ? nil : "Needs an API key"
                return DropdownSection(
                    header: section.group.title,
                    items: section.models.map {
                        regenerateItem($0, detail: detail ?? $0.retirement.map { ClosingModelCopy.ends($0) })
                    }
                )
            }
            let onDisk = Set(section.models.filter {
                ModelStorage.isDownloaded($0, readiness: registry.readiness(for: $0.id))
            }.map(\.id))
            let installed = section.models.filter { onDisk.contains($0.id) }
            let notInstalled = section.models.filter { !onDisk.contains($0.id) }
            return DropdownSection(
                header: section.group.title,
                items: installed.map { regenerateItem($0, detail: nil) }
                    + notInstalled.map { regenerateItem($0, detail: Self.downloadDetail($0)) }
            )
        }
    }

    /// Speaker labels are said only of a conversation: a dictation has one
    /// speaker, and is sent without asking for them.
    private func regenerateItem(_ model: ModelDescriptor, detail: String?) -> DropdownItem<String> {
        let labels = isConversation && model.labelsSpeakers ? "Labels speakers" : nil
        return DropdownItem(
            value: model.id,
            title: model.sectionedDisplayName,
            detail: [labels, detail].compactMap { $0 }.joined(separator: " · "),
            caption: model.price(forSeconds: entry.durationSeconds)
        )
    }

    private static let modelListWidth: CGFloat = 380

    /// "Download · ~470 MB" for a local model that isn't on disk yet.
    private static func downloadDetail(_ model: ModelDescriptor) -> String {
        guard model.approxSizeMB > 0 else { return "Not downloaded" }
        return "Download · ~\(model.approxSizeBytes.formattedDiskSize)"
    }

    /// One field per canonical speaker, under something they said. Clearing a
    /// field reverts that speaker to "Speaker N"; giving two the same name
    /// merges them. Names commit when the popover closes.
    private var speakerNamePopover: some View {
        VStack(alignment: .leading, spacing: Space.s5) {
            Text("Name Speakers")
                .typo(.headline)
                .foregroundStyle(Palette.ink)
            ScrollView {
                speakerNameFields
                    // The field's focus ring, which the scroll view would clip.
                    .padding(Space.s2)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { speakerFieldsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(max(speakerFieldsHeight, 1), 360))
            .padding(-Space.s2)
            HStack {
                Spacer()
                Button("Done") { showRenameSpeakers = false }
                    .buttonTier(.primary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.s6)
        .frame(width: 320)
        .glassSurface(in: Rectangle())
    }

    private var speakerNameFields: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            ForEach(speakerLabels, id: \.self) { label in
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(label)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                    if let quote = speakerQuotes[label] {
                        Text("“\(quote)”")
                            .typo(.caption)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    TextField(label, text: speakerNameBinding(for: label), prompt: Text("Name"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .accessibilityLabel("Name for \(label)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func speakerNameBinding(for label: String) -> Binding<String> {
        Binding(
            get: { speakerNameDrafts[label] ?? "" },
            set: { speakerNameDrafts[label] = $0 }
        )
    }
}

// MARK: - Pasted into

/// Where the meta line drew the app a take was pasted into.
private struct PastedIntoBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

// MARK: - Transcript block

/// One transcript: selectable text, clamped to `collapsedLineLimit` lines with
/// Show More (nil shows it all). With a `header` (a recording with more than
/// one version) it is a labeled well with per-version use, copy and remove.
struct TranscriptBlockView: View {
    /// What Copy puts on the clipboard.
    let text: String
    /// The same words as they are drawn, measured and searched.
    let shown: SpeakerRelabeler.Layout
    /// History's live search query; matches are washed in the accent.
    var highlight: String = ""
    /// The recording whose matches are stepped through in this transcript; nil
    /// when they aren't (`steppedMatches`).
    var steppedRecordingID: UUID? = nil
    var collapsedLineLimit: Int? = 3
    let header: Header?

    struct Header {
        let label: String
        let isActive: Bool
        let onUse: () -> Void
        let onRemove: () -> Void
    }

    @State private var overflowHeight: CGFloat = 0
    @State private var clampedHeight: CGFloat = 0
    @State private var expanded = false
    @State private var copied = false
    @State private var copyResetTask: Task<Void, Never>?

    @Environment(\.motion) private var motion

    /// Shared by the visible body and the measuring probes, so truncation is
    /// measured against exactly what's drawn.
    private static let transcriptStyle: Typo.Style = .body

    /// Truncated when one extra line would make the transcript taller.
    private var isTruncated: Bool { collapsedLineLimit != nil && overflowHeight > clampedHeight + 1 }

    var body: some View {
        content
            .onDisappear { copyResetTask?.cancel() }
    }

    @ViewBuilder
    private var content: some View {
        if let header {
            ConcentricRectangle(inset: Space.s3) { shape in
                VStack(alignment: .leading, spacing: Space.s2) {
                    headerRow(header)
                    transcriptBody
                }
                .padding(.leading, Space.s5)
                .padding(.trailing, Space.s2)
                .padding(.vertical, Space.s3)
                .background(shape.fill(Palette.wellFill))
            }
        } else {
            VStack(alignment: .leading, spacing: Space.s2) {
                transcriptBody
            }
        }
    }

    private func headerRow(_ header: Header) -> some View {
        HStack(spacing: Space.s4) {
            Text(header.label)
                .typo(.captionMedium)
                .foregroundStyle(header.isActive ? Palette.ink : Palette.inkMuted)
            if header.isActive {
                BadgeLabel("Current")
            }
            Spacer(minLength: Space.s4)
            if !header.isActive {
                Button("Use This Version", action: header.onUse)
                    .buttonTier(.secondary)
                    .controlSize(.small)
                    .fixedSize()
                    .help("Make this the current version, which Copy, Export and new summaries use")
            }
            IconButton(
                copied ? "checkmark" : "doc.on.doc",
                label: copied ? "Copied" : "Copy this version",
                tint: copied ? Palette.signalReady : nil
            ) {
                copyText()
            }
            IconButton("trash", label: "Remove this version", action: header.onRemove)
        }
    }

    private var attributedText: AttributedString {
        var attributed = HistorySearch.highlighted(shown.text, query: highlight)
        for name in shown.names {
            guard let range = Range(name, in: attributed) else { continue }
            attributed[range].font = Typo.headline
        }
        return attributed
    }

    @ViewBuilder
    private var transcriptBody: some View {
        let attributedText = attributedText
        Text(attributedText)
            .typo(Self.transcriptStyle)
            .foregroundStyle(Palette.ink)
            .textSelection(.enabled)
            .lineLimit(expanded ? nil : collapsedLineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A selectable Text paints its full height when clicked, even while
            // layout reserves only the clamp — clip it to its laid-out bounds.
            .clipped()
            .background {
                if let collapsedLineLimit { truncationProbe(attributedText, limit: collapsedLineLimit) }
            }
            .steppedMatches(
                recordingID: steppedRecordingID,
                text: shown.text,
                query: highlight,
                isClamped: collapsedLineLimit != nil && !expanded,
                onHiddenMatch: { expanded = true }
            )

        if isTruncated || expanded {
            ShowMoreButton(expanded: expanded) {
                withAnimation(motion.layout) { expanded.toggle() }
            }
        }
    }

    /// Two hidden copies clamped to N+1 and N lines: the extra line only adds
    /// height when the transcript overflows, so truncation is detected without
    /// laying out a whole hour-long transcript.
    private func truncationProbe(_ text: AttributedString, limit: Int) -> some View {
        ZStack {
            measuringText(text, lineLimit: limit + 1) { overflowHeight = $0 }
            measuringText(text, lineLimit: limit) { clampedHeight = $0 }
        }
        // `steppedMatches` finds matches in the layout of the text above, and
        // must not be handed these copies' instead.
        .transformPreference(Text.LayoutKey.self) { $0 = [] }
        .hidden()
        .accessibilityHidden(true)
    }

    private func measuringText(_ text: AttributedString, lineLimit: Int?, onHeight: @escaping (CGFloat) -> Void) -> some View {
        Text(text)
            .typo(Self.transcriptStyle)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { onHeight(proxy.size.height) }
                        .onChange(of: proxy.size.height) { _, height in onHeight(height) }
                }
            )
    }

    private func copyText() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        copied = true
        AccessibilityNotification.Announcement("Copied").post()
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

/// "Show More ⌄" / "Show Less ⌃" — an in-place action, so a small bordered
/// button rather than a link (links are for going somewhere).
struct ShowMoreButton: View {
    let expanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s1) {
                Text(expanded ? "Show Less" : "Show More")
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(Typo.micro)
                    .accessibilityHidden(true)
            }
        }
        .buttonTier(.secondary)
        .controlSize(.small)
    }
}
