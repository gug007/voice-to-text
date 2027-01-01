import AppKit
import SwiftUI

/// The row History's arrow keys are on. A reference of its own so the pane's
/// body never reads it: only the rows and `FollowsKeyboardCursor` do, so a key
/// press doesn't re-run the filter, the search and the date grouping.
@Observable
final class HistoryKeyboardCursor {
    var id: UUID?
}

/// What follows the arrow keys' row: scrolling it into view while the list
/// has focus, and what ⌘C copies. Read here rather than in `HistoryPane.body`
/// for the reason `HistoryKeyboardCursor` gives.
private struct FollowsKeyboardCursor: ViewModifier {
    let cursor: HistoryKeyboardCursor
    let isFocused: FocusState<Bool>.Binding
    let proxy: ScrollViewProxy
    let scrollAnimation: Animation
    let copy: () -> (() -> [NSItemProvider])?

    func body(content: Content) -> some View {
        content
                // ⌘C through the system Copy command rather than a key handler, so
                // selected transcript text still copies itself.
                .onCopyCommand(perform: copy())
                // The least scrolling that shows the whole row (a nil anchor).
                .onChange(of: cursor.id) { _, id in
                    guard let id, isFocused.wrappedValue else { return }
                    withAnimation(scrollAnimation) { proxy.scrollTo(id) }
                }
    }
}

/// Past recordings — dictations and conversations alike — under date headers,
/// each with its transcript and an always-visible Copy · Favorite · ⋯.
struct HistoryPane: View {
    /// A type another pane asks History to open on ("Show All in History"
    /// from Conversations), with every other filter cleared. Read once on
    /// appear, then cleared.
    static var pendingFilter: HistoryFilter.Kind?

    @Bindable private var store = RecordingHistoryStore.shared
    @Bindable private var player = HistoryAudioPlayer.shared
    @State private var confirmingClear = false
    /// The Show menu's choices (see `HistoryFilter`). Not persisted.
    @State private var filter = HistoryFilter()
    @State private var searchQuery = ""
    /// Which insight tab each row is showing. Owned here: rows are lazy, so a
    /// row's own `@State` would not survive being scrolled out of view.
    @State private var insightTabs: [UUID: InsightTab] = [:]
    /// The one open row; opening another closes it.
    @State private var expandedID: UUID?
    @State private var isSelecting = false
    @State private var rowSelection = HistorySelection()
    @State private var selectionCopied = false
    @State private var selectionCopyResetTask: Task<Void, Never>?
    /// The selection bar's own height, so the Undo toast can sit above it and
    /// the list can scroll its last row clear of it.
    @State private var selectionBarHeight: CGFloat = 0
    /// The row the arrow keys are on (see `HistoryKeyboardSelection`). Kept
    /// while the list is away from focus, drawn only while it has it.
    @State private var keyboardCursor = HistoryKeyboardCursor()
    /// The search's matches in the open recording, for ⌘G and its bar.
    @State private var transcriptMatches = TranscriptMatchNavigator()
    @FocusState private var isListFocused: Bool
    @FocusState private var isSearchFocused: Bool
    /// ⌘C's confirmation in the key legend — the row's own Copy button
    /// can't show it, since the keys never press it.
    @State private var keyCopied = false
    @State private var keyCopyResetTask: Task<Void, Never>?
    /// Ask History: the last question and answer, kept while the sheet is
    /// closed so a second citation is one click away.
    @State private var ask = HistoryAsk()
    @State private var showsAsk = false
    /// The Jump to a Day popover's month grid, counted as it opens. The popover
    /// is up while this is set.
    @State private var dayCalendar: HistoryDayCalendar?
    /// Whether the pane is too narrow for Ask's title: the toolbar would move
    /// Ask into its overflow menu.
    @State private var isToolbarTight = false
    /// Export… on the selection bar: its progress and outcome.
    private var selectionExport: SelectionExport { .shared }
    /// A recording a citation or a picked day asked to see, until the list has
    /// scrolled to it.
    @State private var revealID: UUID?
    @Environment(\.motion) private var motion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var hasFavorites: Bool { store.entries.contains { $0.isFavorited } }

    /// The filter picks and orders the corpus, search narrows it. Both are
    /// linear in-memory scans (see `HistorySearch`) over a few hundred entries.
    private var visibleEntries: [RecordingHistoryEntry] {
        let corpus = filter.apply(to: store.entries, modelName: { Self.modelName(of: $0) })
        return HistorySearch.filter(corpus, query: searchQuery)
    }

    /// The models the Show menu offers: those that made a transcript still
    /// here. Read once per body pass and handed to the menu.
    private var modelNames: [String] {
        HistoryFilter.modelNames(in: store.entries, modelName: { Self.modelName(of: $0) })
    }

    /// The apps the Pasted Into submenu offers. Read once per body pass, like
    /// `modelNames`.
    private var pastedIntoApps: [RecordingHistoryEntry.PasteDestination] {
        HistoryFilter.apps(in: store.entries)
    }

    /// A recording's model as the Model submenu names it: the catalog's
    /// current name, else the one stored with the recording, as for a model
    /// merged into another (`RecordingRow.modelLabel`).
    private static func modelName(of entry: RecordingHistoryEntry) -> String? {
        if let id = entry.modelId, let model = ModelCatalog.model(for: id), model.id == id { return model.displayName }
        return HistoryFilter.storedModelName(of: entry)
    }

    private var isSearching: Bool { HistorySearch.isActive(searchQuery) }

    /// Date sections, or one flat run of results while searching — "Today /
    /// Yesterday" over six scattered hits describes the library, not the result.
    /// Oldest First keeps the headers, oldest month first; Longest First is
    /// one run, since it crosses every day.
    private var sections: [HistorySection] {
        let entries = visibleEntries
        func oneSection(id: String, noun: String) -> [HistorySection] {
            let title = entries.count == 1 ? "1 \(noun)" : "\(entries.count) \(noun)s"
            return [HistorySection(id: id, title: title, entries: entries)]
        }
        if isSearching { return oneSection(id: "results", noun: "Result") }
        guard filter.sort.groupsByDate else { return oneSection(id: "sorted", noun: "Recording") }
        return HistoryDateGrouping.sections(of: entries)
    }

    var body: some View {
        // Scan once per body pass: `sections` runs the whole filter.
        let sections = sections
        let visibleIDs = Self.ids(in: sections)
        let modelNames = modelNames
        let apps = pastedIntoApps
        // In three steps: as one expression it is more than Xcode 26 can
        // type-check, and that is what releases are built with.
        let searchable = pane(sections: sections, visibleIDs: visibleIDs)
            .onGeometryChange(for: Bool.self) { $0.size.width < 500 } action: { isToolbarTight = $0 }
            .animation(motion.layout, value: store.entries)
            .animation(motion.layout, value: filter)
            .searchable(text: $searchQuery, prompt: "Search transcripts")
            .searchFocused($isSearchFocused)
            // Return in the search field hands the results to the keys.
            .onSubmit(of: .search) {
                guard let first = visibleIDs.first else { return }
                keyboardCursor.id = first
                isListFocused = true
            }
            // ⌘F has no control of its own to sit on — the search field is the
            // toolbar's — so an invisible button carries it, for as long as
            // History is the pane on screen.
            .background {
                HiddenShortcutButton("Search Transcripts", key: "f") { isSearchFocused = true }
                TranscriptMatchShortcuts { stepMatch(by: $0) }
            }
            .toolbar { toolbarContent(modelNames: modelNames, apps: apps, listIsEmpty: visibleIDs.isEmpty) }
        return withDialogsAndBars(
            keepingChoicesValid(searchable, visibleIDs: visibleIDs, modelNames: modelNames, apps: apps),
            visibleIDs: visibleIDs
        )
    }

    /// The filter's tokens, the list or what stands in for it, and the room
    /// the selection bar needs.
    private func pane(sections: [HistorySection], visibleIDs: [UUID]) -> some View {
        PaneScaffold {
            if !filter.tokens.isEmpty, !store.entries.isEmpty {
                HistoryFilterTokens(filter: $filter)
            }

            if !store.isEnabled {
                SettingsGroup {
                    SettingsRow(
                        "Saving new dictations is off",
                        caption: "Only dictations that fail to transcribe are kept, so you can transcribe them again."
                    ) {
                        Button("Turn On") { store.isEnabled = true }
                            .buttonTier(.secondary)
                    }
                }
            }

            if store.entries.isEmpty {
                HistoryEmptyState(savesDictations: store.isEnabled)
            } else if visibleIDs.isEmpty {
                noResultsState
            } else {
                ScrollViewReader { proxy in
                    keyboardControlled(
                        VStack(alignment: .leading, spacing: Space.section) {
                            RecordingSectionsList(
                                sections: sections,
                                highlight: searchQuery,
                                selection: rowSelectionHooks,
                                insightTabs: $insightTabs,
                                expandedID: $expandedID
                            )
                            .transcriptMatches(transcriptMatches, expandedID: expandedID)
                            SettingsGroupFooter(libraryFooter)
                                .padding(.top, FormMetrics.groupLabelGap - Space.section)
                            if showsKeyLegend {
                                HistoryKeyLegend(copied: keyCopied)
                                    .transition(.opacity)
                            }
                        },
                        visibleIDs: visibleIDs,
                        proxy: proxy
                    )
                }
            }

            if showsSelectionBar {
                Color.clear
                    .frame(height: selectionBarHeight)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Refreshes what the pane shows as it appears, and lets go of a filter,
    /// a selection or a cursor whose recordings are gone.
    private func keepingChoicesValid(
        _ content: some View,
        visibleIDs: [UUID],
        modelNames: [String],
        apps: [RecordingHistoryEntry.PasteDestination]
    ) -> some View {
        content
            .onAppear {
                store.refreshDiskUsage()
                if let requested = Self.pendingFilter {
                    filter = HistoryFilter(kind: requested)
                    Self.pendingFilter = nil
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                store.refreshDiskUsage()
            }
            // Leave Favorites Only once nothing is favorited, and a model once
            // none of its recordings is left, rather than strand an empty list
            // behind a choice the menu no longer offers.
            .onChange(of: hasFavorites) { _, has in
                if !has { filter.favoritesOnly = false }
            }
            .onChange(of: modelNames) { _, names in
                if let model = filter.model, !names.contains(model) { filter.model = nil }
            }
            // The same for an app, which also follows a rename.
            .onChange(of: apps) { _, apps in
                if let app = filter.app { filter.app = apps.first { $0.bundleID == app.bundleID } }
            }
            .onChange(of: visibleIDs) { old, new in
                rowSelection.prune(toVisible: new)
                keyboardCursor.id = HistoryKeyboardSelection.reconciling(keyboardCursor.id, from: old, to: new)
            }
            .onChange(of: store.entries.isEmpty) { _, isEmpty in
                if isEmpty { endSelecting() }
            }
            .onChange(of: rowSelection.selected) { selectionExport.dismiss() }
            .onChange(of: rowSelection.count) { _, count in
                if isSelecting { announce(HistorySelection.countLabel(count)) }
            }
            // Leaving History (or closing Settings) shouldn't leave a clip playing
            // with no visible control.
            .onDisappear { player.stop() }
    }

    private func withDialogsAndBars(_ content: some View, visibleIDs: [UUID]) -> some View {
        content
            .confirmationDialog(
                clearAllQuestion.title,
                isPresented: $confirmingClear,
                titleVisibility: .visible
            ) {
                Button("Delete All", role: .destructive) {
                    player.stop()
                    store.clearAll()
                }
                if let title = clearAllQuestion.keepingFavoritesTitle {
                    Button(title, role: .destructive) {
                        player.stop()
                        store.clearAll(keepingFavorites: true)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(clearAllQuestion.message)
            }
            .sheet(isPresented: $showsAsk) {
                HistoryAskSheet(ask: ask, entries: { store.entries }) { id in
                    showsAsk = false
                    reveal(id)
                }
            }
            .overlay {
                // An export outlives the selection, so it can still say how it went.
                FloatingBottomBar(isPresented: showsSelectionBar, animationValue: showsSelectionBar) {
                    selectionBar(visibleIDs: visibleIDs)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            selectionBarHeight = $0
                        }
                }
            }
            .overlay {
                UndoDeletionBar(store: store, insightTabs: $insightTabs, expandedID: $expandedID)
                    .padding(.bottom, showsSelectionBar ? selectionBarHeight + Space.s4 : 0)
            }
    }

    /// Clear All leaves a recording that is still being transcribed.
    private var clearAllQuestion: ClearAllQuestion {
        guard confirmingClear else { return ClearAllQuestion() }
        let leaving = store.entries.filter { !store.inFlightIDs.contains($0.id) }
        let conversations = leaving.count { $0.source == .meeting }
        return ClearAllQuestion(
            dictations: leaving.count - conversations,
            conversations: conversations,
            favorites: leaving.count(where: \.isFavorited),
            transcribing: store.entries.count - leaving.count,
            size: store.totalDiskUsageBytes > 0 ? store.totalDiskUsageBytes.formattedDiskSize : "",
            isNarrowed: filter.narrows || isSearching
        )
    }

    /// "12 recordings · 3 MB, saved on this Mac. Audio is kept for the latest
    /// 200 dictations. Older ones keep their text."
    private var libraryFooter: String {
        let count = store.entries.count == 1 ? "1 recording" : "\(store.entries.count) recordings"
        let size = store.totalDiskUsageBytes > 0 ? " · \(store.totalDiskUsageBytes.formattedDiskSize)" : ""
        return "\(count)\(size), saved on this Mac. "
            + "Audio is kept for the latest \(RecordingHistoryStore.maxEntriesWithAudio) dictations. Older ones keep their text."
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private func toolbarContent(
        modelNames: [String],
        apps: [RecordingHistoryEntry.PasteDestination],
        listIsEmpty: Bool
    ) -> some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .primaryAction) {
                Button("Done") { endSelecting() }
                    .keyboardShortcut(.cancelAction)
                    .help("Stop selecting recordings")
            }
        } else {
            browsingToolbarContent(modelNames: modelNames, apps: apps, listIsEmpty: listIsEmpty)
        }
    }

    /// The Show menu, labelled with the type it shows, Jump to a Day, then the
    /// pane's ⋯ menu. `.searchToolbarBehavior(.minimize)` is unavailable on macOS, so
    /// the search field is always expanded.
    @ToolbarContentBuilder
    private func browsingToolbarContent(
        modelNames: [String],
        apps: [RecordingHistoryEntry.PasteDestination],
        listIsEmpty: Bool
    ) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            showMenu(modelNames: modelNames, apps: apps)
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                // Counted now, over what the filter and the search leave, so
                // every dot leads to a row.
                dayCalendar = HistoryDayCalendar(entries: visibleEntries)
            } label: {
                Label("Jump to a Day", systemImage: "calendar")
            }
            .labelStyle(.iconOnly)
            .disabled(listIsEmpty)
            .help("Jump to a day")
            .accessibilityLabel("Jump to a day")
            // By item, not a flag beside it: the first opening would read the
            // calendar as still nil and come up empty.
            .popover(item: $dayCalendar, arrowEdge: .bottom) { calendar in
                HistoryDayPicker(calendar: calendar) { id in
                    dayCalendar = nil
                    reveal(id, opensRow: false)
                } onClose: {
                    dayCalendar = nil
                }
            }
        }

        if #available(macOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }

        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Select…") { beginSelecting() }
                    .disabled(store.entries.isEmpty)
                Toggle("Save New Dictations", isOn: $store.isEnabled)
                Divider()
                Button("Show in Finder") { HistoryFolder.reveal() }
                Divider()
                Button("Clear All…", role: .destructive) { confirmingClear = true }
                    // Rows still transcribing are spared (see `clearAll`).
                    .disabled(store.entries.allSatisfy { store.inFlightIDs.contains($0.id) })
            } label: {
                Label("History Options", systemImage: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .help("History options: select, save new dictations, show in Finder, clear all")
            .accessibilityLabel("History options")
        }

        // Beside the search field: search finds words, Ask answers a question
        // from what the recordings say.
        ToolbarItem(placement: .primaryAction) {
            Group {
                let button = Button { showsAsk = true } label: {
                    Label("Ask", systemImage: "sparkles")
                }
                // On the button: a toolbar ignores a style set inside its label.
                if isToolbarTight {
                    button.labelStyle(.iconOnly)
                } else {
                    button.labelStyle(.titleAndIcon)
                }
            }
            .disabled(store.entries.isEmpty)
            .help("Ask a question about all your recordings. Sends short excerpts to OpenAI.")
            .accessibilityLabel("Ask History")
        }
    }

    /// Type and Favorites Only at the top, where the old single choice was,
    /// then one submenu per filter and the sort. Each part is independent;
    /// what isn't at its default also shows as a token over the list.
    private func showMenu(modelNames: [String], apps: [RecordingHistoryEntry.PasteDestination]) -> some View {
        Menu {
            Picker("Type", selection: $filter.kind) {
                ForEach(HistoryFilter.Kind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Toggle("Favorites Only", isOn: $filter.favoritesOnly)
                .disabled(!hasFavorites && !filter.favoritesOnly)

            Divider()

            Picker("Date", selection: $filter.date) {
                ForEach(HistoryFilter.DateRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Length", selection: $filter.length) {
                ForEach(HistoryFilter.Length.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Model", selection: $filter.model) {
                Text("Any Model").tag(String?.none)
                Divider()
                ForEach(modelNames, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .pickerStyle(.menu)
            .disabled(modelNames.isEmpty)
            Picker("Pasted Into", selection: $filter.app) {
                Text("Any App").tag(RecordingHistoryEntry.PasteDestination?.none)
                Divider()
                ForEach(apps, id: \.bundleID) { Text($0.name).tag(RecordingHistoryEntry.PasteDestination?.some($0)) }
            }
            .pickerStyle(.menu)
            .disabled(apps.isEmpty)
            Picker("Status", selection: $filter.status) {
                ForEach(HistoryFilter.Status.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)

            Divider()

            Picker("Sort", selection: $filter.sort) {
                ForEach(HistoryFilter.Sort.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)

            if !filter.isDefault {
                Divider()
                Button("Reset Filters") { filter = HistoryFilter() }
            }
        } label: {
            Text(filter.kind.label)
        }
        .fixedSize()
        .help("Filter and sort recordings")
        .accessibilityLabel("Show")
        .accessibilityValue(([filter.kind.label] + filter.tokens.map(\.label)).joined(separator: ", "))
    }

    // MARK: - Selection

    private var showsSelectionBar: Bool { isSelecting || selectionExport.takesBar }

    private static func ids(in sections: [HistorySection]) -> [UUID] {
        sections.flatMap(\.entries).map(\.id)
    }

    /// The rows on screen, in the order they are drawn — what a ⇧-click range
    /// and Select All run over.
    private var visibleIDs: [UUID] { Self.ids(in: sections) }

    private func rowSelectionHooks(_ entry: RecordingHistoryEntry) -> RecordingRowSelection {
        let isFocused = isListFocused
        return RecordingRowSelection(
            isSelecting: isSelecting,
            isSelected: rowSelection.contains(entry.id),
            onToggle: {
                beginSelecting()
                rowSelection.toggle(entry.id)
            },
            onExtend: {
                beginSelecting()
                rowSelection.extend(to: entry.id, over: visibleIDs)
            },
            isCurrent: { [keyboardCursor] in isFocused && keyboardCursor.id == entry.id },
            onClick: {
                // As in the sidebar: a click hands the column focus, so the
                // keys carry on from the row just clicked.
                keyboardCursor.id = entry.id
                isListFocused = true
            },
            onShowApp: { app in
                filter.app = pastedIntoApps.first { $0.bundleID == app.bundleID } ?? app
            }
        )
    }

    private func beginSelecting() {
        guard !isSelecting else { return }
        selectionExport.dismiss()
        player.stop()
        rowSelection.clear()
        isSelecting = true
    }

    private func endSelecting() {
        isSelecting = false
        rowSelection.clear()
    }

    private var selectedEntries: [RecordingHistoryEntry] {
        store.entries.filter { rowSelection.contains($0.id) }
    }

    /// The selection in the order the list shows it.
    private func selectedEntries(orderedBy visibleIDs: [UUID]) -> [RecordingHistoryEntry] {
        let byID = Dictionary(selectedEntries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return visibleIDs.compactMap { byID[$0] }
    }

    /// Same glass capsule, elevation and position as `UndoDeletionToast`. An
    /// export takes the buttons' place while it runs and to say how it went.
    private func selectionBar(visibleIDs: [UUID]) -> some View {
        let selected = selectedEntries
        let count = rowSelection.count
        let favoriteFlags = selected.map(\.isFavorited)
        let canCopy = selected.contains { !$0.transcriptIsPlaceholder }
        let canDelete = selected.contains { !store.inFlightIDs.contains($0.id) }
        let allVisibleSelected = !visibleIDs.isEmpty && visibleIDs.allSatisfy(rowSelection.contains)
        let unfavorite = HistorySelection.unfavorites(favoriteFlags)
        @ViewBuilder func buttons() -> some View {
            Button { rowSelection.selectAll(visibleIDs) } label: {
                Label("Select All", systemImage: "checklist.checked")
            }
            .disabled(allVisibleSelected)
            .keyboardShortcut("a", modifiers: .command)
            .help("Select every recording shown")

            SelectionExportMenu(entries: selectedEntries(orderedBy: visibleIDs), export: selectionExport)

            Button {
                copySelection(selected)
            } label: {
                Label(selectionCopied ? "Copied" : "Copy", systemImage: selectionCopied ? "checkmark" : "doc.on.doc")
            }
            .disabled(!canCopy)
            .help("Copy the selected transcripts")

            Button {
                store.setFavorite(!unfavorite, ids: rowSelection.selected)
            } label: {
                Label(HistorySelection.favoriteTitle(favoriteFlags), systemImage: unfavorite ? "star.slash" : "star")
            }
            .disabled(count == 0)
            .help(unfavorite ? "Remove the selected recordings from Favorites" : "Add the selected recordings to Favorites")

            Button(role: .destructive) { deleteSelection() } label: {
                Label("Delete", systemImage: "trash")
            }
            .buttonTier(.destructive)
            .disabled(!canDelete)
            .help("Delete the selected recordings")
        }
        let countLabel = Text(HistorySelection.countLabel(count))
            .typo(.headline)
            .foregroundStyle(count == 0 ? Palette.inkMuted : Palette.ink)
            .lineLimit(1)
            .fixedSize()
            .accessibilityAddTraits(.updatesFrequently)
        // Titles where they fit; at the narrowest window the same buttons as
        // glyphs (each keeps its title as tooltip and VoiceOver name).
        return Group {
            if selectionExport.takesBar {
                SelectionExportStatus(export: selectionExport)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s4) {
                        countLabel
                        Spacer(minLength: Space.s4)
                        buttons().labelStyle(.titleOnly)
                    }
                    HStack(spacing: Space.s3) {
                        countLabel
                        Spacer(minLength: Space.s3)
                        buttons().labelStyle(.iconOnly)
                    }
                }
            }
        }
        .buttonTier(.secondary)
        .padding(.horizontal, Space.s6)
        .padding(.vertical, Space.s4)
        .glassSurface(in: Capsule())
        .floatingShadow(reduceTransparency: reduceTransparency)
        .frame(maxWidth: 600)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selection")
    }

    private func copySelection(_ entries: [RecordingHistoryEntry]) {
        let items = entries.map { entry in
            HistorySelection.CopyItem(
                createdAt: entry.createdAt,
                dateLine: RecordingDateFormat.rowLabel(entry.createdAt),
                transcript: entry.transcriptIsPlaceholder
                    ? nil
                    : entry.displayTranscript
            )
        }
        guard let text = HistorySelection.copyText(items) else { return }
        KeystrokeOutput.copyOnly(text)
        selectionCopied = true
        selectionCopyResetTask?.cancel()
        selectionCopyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            selectionCopied = false
        }
    }

    private func deleteSelection() {
        let ids = rowSelection.selected
        if let loaded = player.currentID, ids.contains(loaded) { player.stop() }
        store.delete(ids: ids)
        endSelecting()
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    // MARK: - Keyboard

    private var showsKeyLegend: Bool { listTakesKeys }

    /// The list as one focusable column, the way the sidebar takes its arrow
    /// keys: ↑ ↓ move `keyboardCursor`, and Space, Return, ⌘C, F and ⌫ do
    /// to that row what its play, open, copy, star and Delete do. Select…
    /// keeps the keys to itself (⌘A, its bar), so they stand down while it runs.
    private func keyboardControlled<List: View>(
        _ list: List,
        visibleIDs: [UUID],
        proxy: ScrollViewProxy
    ) -> some View {
        list
            .focusable()
            .focusEffectDisabled()
            .focused($isListFocused)
            .onKeyPress(.upArrow) { moveKeyboardSelection(by: -1, over: visibleIDs) }
            .onKeyPress(.downArrow) { moveKeyboardSelection(by: 1, over: visibleIDs) }
            // One press, one action: a held key must not star and unstar, or
            // delete row after row.
            .onKeyPress(.space, phases: .down) { _ in actOnKeyboardSelection(togglePlayback) }
            .onKeyPress(.return, phases: .down) { _ in actOnKeyboardSelection(toggleExpanded) }
            .onKeyPress(characters: CharacterSet(charactersIn: "fF"), phases: .down) { press in
                guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
                return actOnKeyboardSelection { store.toggleFavorite(id: $0.id) }
            }
            .onKeyPress(keys: [.delete, .deleteForward], phases: .down) { _ in actOnKeyboardSelection(delete) }
            .modifier(FollowsKeyboardCursor(
                cursor: keyboardCursor,
                isFocused: $isListFocused,
                proxy: proxy,
                scrollAnimation: motion.select,
                copy: { keyboardCopy }
            ))
            // Arriving by Tab with nothing to act on, start at the top.
            .onChange(of: isListFocused) { _, focused in
                guard focused else { return }
                if let current = keyboardCursor.id, visibleIDs.contains(current) { return }
                keyboardCursor.id = visibleIDs.first
            }
            .animation(motion.hover, value: showsKeyLegend)
            // A citation's recording, once the list holds it: `.task` rather
            // than `onChange`, as the list may only just have appeared after
            // `reveal` cleared the filters hiding it.
            .task(id: revealID) {
                guard let id = revealID else { return }
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                // Again: a popover or sheet that was closing as `reveal` ran
                // hands focus back to its own opener.
                isListFocused = true
                withAnimation(motion.select) { proxy.scrollTo(id, anchor: .top) }
                revealID = nil
            }
    }

    /// Whether a key press is the list's to act on. The handlers above also see
    /// keys typed into a text field in a popover opened from a row (Ask AI,
    /// Rename Speakers), as that field sits under the list: there the list
    /// itself is not focused, and the key must reach the field.
    private var listTakesKeys: Bool { isListFocused && !isSelecting && dayCalendar == nil }

    private func moveKeyboardSelection(by delta: Int, over visibleIDs: [UUID]) -> KeyPress.Result {
        guard listTakesKeys else { return .ignored }
        keyboardCursor.id = HistoryKeyboardSelection.moving(keyboardCursor.id, by: delta, in: visibleIDs)
        return .handled
    }

    private var keyboardSelectedEntry: RecordingHistoryEntry? {
        guard !isSelecting, let id = keyboardCursor.id else { return nil }
        return store.entries.first { $0.id == id }
    }

    private func actOnKeyboardSelection(_ action: (RecordingHistoryEntry) -> Void) -> KeyPress.Result {
        guard listTakesKeys, let entry = keyboardSelectedEntry else { return .ignored }
        action(entry)
        return .handled
    }

    /// The row's play button: plays it, or pauses and resumes it once loaded.
    private func togglePlayback(_ entry: RecordingHistoryEntry) {
        guard store.hasPlayableAudio(entry) || player.currentID == entry.id else { return }
        player.toggle(url: store.audioURL(for: entry), id: entry.id, expectedDuration: entry.durationSeconds)
    }

    /// The row's disclosure, which a row without a transcript doesn't have.
    private func toggleExpanded(_ entry: RecordingHistoryEntry) {
        guard !entry.transcriptIsPlaceholder else { return }
        if expandedID != entry.id, let passage = HistorySearch.passage(of: entry, query: searchQuery) {
            insightTabs[entry.id] = passage.tab
        }
        withAnimation(motion.layout) { expandedID = expandedID == entry.id ? nil : entry.id }
    }

    /// The row's Delete — the same five-second undo. A take still being
    /// transcribed has no Delete, so it has no ⌫ either.
    private func delete(_ entry: RecordingHistoryEntry) {
        guard !store.inFlightIDs.contains(entry.id) else { return }
        if player.currentID == entry.id { player.stop() }
        store.delete(id: entry.id)
    }

    /// The row's Copy: the active transcript with its speaker names. Nil —
    /// Copy disabled — when the selected row has no transcript.
    private var keyboardCopy: (() -> [NSItemProvider])? {
        guard let entry = keyboardSelectedEntry, !entry.transcriptIsPlaceholder else { return nil }
        return {
            let text = entry.displayTranscript
            confirmKeyCopy()
            return [NSItemProvider(object: text as NSString)]
        }
    }

    private func confirmKeyCopy() {
        keyCopied = true
        announce("Copied")
        keyCopyResetTask?.cancel()
        keyCopyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            keyCopied = false
        }
    }

    // MARK: - Matches

    /// ⌘G and ⇧⌘G: the next or previous match in the open recording's
    /// transcript, whichever tab it is on. With none open, or none of the
    /// matches in its transcript, opens the first result whose transcript has
    /// one, which then shows its first match by itself.
    private func stepMatch(by delta: Int) {
        guard isSearching, !isSelecting else { return }
        let entries = visibleEntries
        func hasMatch(_ entry: RecordingHistoryEntry) -> Bool {
            !entry.transcriptIsPlaceholder && entry.transcriptVariants.contains {
                HistorySearch.hasMatch(
                    in: SpeakerRelabeler.apply(names: entry.speakerNames ?? [:], to: $0.text),
                    query: searchQuery
                )
            }
        }
        if let open = entries.first(where: { $0.id == expandedID }), hasMatch(open) {
            if !transcriptMatches.isStepping(open.id, query: searchQuery) {
                // Not drawn since this search began: further down the list, or
                // on another tab. Drawn, it shows its first match by itself.
                insightTabs[open.id] = .transcript
                transcriptMatches.reveal(open.id)
            } else if (insightTabs[open.id] ?? .transcript) == .transcript {
                transcriptMatches.step(by: delta)
            } else {
                insightTabs[open.id] = .transcript
                transcriptMatches.scrollToCurrent()
            }
        } else if let first = entries.first(where: hasMatch) {
            insightTabs[first.id] = .transcript
            transcriptMatches.reveal(first.id)
            withAnimation(motion.layout) { expandedID = first.id }
        }
    }

    // MARK: - Ask

    /// Goes to a recording an answer cited or a day was picked for: shown
    /// (clearing a search or filter that hid it), opened unless `opensRow` is
    /// false, under the arrow keys, and scrolled to.
    private func reveal(_ id: UUID, opensRow: Bool = true) {
        guard store.entries.contains(where: { $0.id == id }) else { return }
        if isSelecting { endSelecting() }
        if !visibleIDs.contains(id) {
            searchQuery = ""
            filter = HistoryFilter()
        }
        if opensRow { withAnimation(motion.layout) { expandedID = id } }
        keyboardCursor.id = id
        isListFocused = true
        revealID = id
    }

    // MARK: - Empty states

    /// Only the type and Favorites Only narrow the list: "No favorites yet"
    /// says more there than a generic no-match.
    private var narrowsByTypeOnly: Bool {
        var others = filter
        others.kind = .all
        others.favoritesOnly = false
        others.sort = .newestFirst
        return others.isDefault
    }

    /// There ARE recordings; the search or the filter hid them all. Offers the
    /// way back out rather than implying the library is empty.
    @ViewBuilder
    private var noResultsState: some View {
        if isSearching {
            HistoryNoMatchesState(
                query: searchQuery,
                isFiltered: filter.narrows,
                offersAsk: store.entries.contains { !$0.transcriptIsPlaceholder },
                onAsk: {
                    ask.ask(searchQuery, in: store.entries)
                    showsAsk = true
                },
                onClear: { searchQuery = "" }
            )
        } else if narrowsByTypeOnly {
            let favorites = filter.favoritesOnly
            let type = filter.kind == .all ? "recordings" : filter.kind.title.lowercased()
            LibraryEmptyState(
                systemImage: favorites ? "star" : "line.3.horizontal.decrease.circle",
                title: favorites
                    ? (filter.kind == .all ? "No favorites yet" : "No favorite \(type) yet")
                    : "No \(type) yet",
                message: favorites ? "Star a recording to keep it here." : nil
            ) {
                Button("Show All Recordings") { filter = HistoryFilter() }
                    .buttonTier(.secondary)
            }
        } else {
            LibraryEmptyState(
                systemImage: "line.3.horizontal.decrease.circle",
                title: "No recordings match these filters"
            ) {
                Button("Reset Filters") { filter = HistoryFilter() }
                    .buttonTier(.secondary)
            }
        }
    }
}

// MARK: - Filter tokens

/// Each part of the Show menu that isn't at its default, as a token whose ✕
/// puts it back — "Last 7 days ✕", "Over 10 min ✕" — under the search field,
/// with Reset Filters once there are two.
private struct HistoryFilterTokens: View {
    @Binding var filter: HistoryFilter

    var body: some View {
        let tokens = filter.tokens
        HStack(spacing: Space.s3) {
            Spacer(minLength: 0)
            ForEach(tokens) { token in
                HistoryFilterToken(
                    label: token.label,
                    appBundleID: token.part == .app ? filter.app?.bundleID : nil
                ) {
                    filter = filter.resetting(token.part)
                }
            }
            if tokens.count > 1 {
                Button("Reset Filters") { filter = HistoryFilter() }
                    .buttonTier(.tertiary)
                    .help("Show every recording, newest first")
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Active filters")
    }
}

/// One removable filter: its label and an ✕, the whole capsule the button.
private struct HistoryFilterToken: View {
    let label: String
    /// Draws this app's icon before the label.
    let appBundleID: String?
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: Space.s2) {
                if let appBundleID { AppIconView(bundleID: appBundleID) }
                Text(label)
                    .typo(.caption)
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(Typo.micro)
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(RemovableTokenStyle())
        .help("Remove this filter")
        .accessibilityLabel("Remove filter: \(label)")
    }
}

// MARK: - Key legend

/// "↑ ↓ Select   Space Play/Pause   ↩ Open   ⌘C Copy   F Favorite   ⌫ Delete" —
/// under the list while it has focus, so the keys are learned where they
/// work. One line where it fits, two at the narrowest window.
private struct HistoryKeyLegend: View {
    /// ⌘C just copied: its label says so, as the row's Copy button would.
    let copied: Bool

    private struct Hint: Identifiable {
        /// One cap per entry; ↑ and ↓ are two keys, not a chord.
        let caps: [[String]]
        let label: String
        /// The widest the label gets, so "Copied" doesn't shove the line.
        var widestLabel: String?
        var id: String { caps.flatMap { $0 }.joined() }
    }

    private var hints: [Hint] {
        [
            Hint(caps: [["↑"], ["↓"]], label: "Select"),
            Hint(caps: [["Space"]], label: "Play/Pause"),
            Hint(caps: [["↩"]], label: "Open"),
            Hint(caps: [["⌘", "C"]], label: copied ? "Copied" : "Copy", widestLabel: "Copied"),
            Hint(caps: [["F"]], label: "Favorite"),
            Hint(caps: [["⌫"]], label: "Delete"),
        ]
    }

    var body: some View {
        let hints = hints
        ViewThatFits(in: .horizontal) {
            line(hints)
            VStack(spacing: Space.s3) {
                line(Array(hints.prefix(3)))
                line(Array(hints.dropFirst(3)))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keyboard shortcuts")
    }

    private func line(_ hints: [Hint]) -> some View {
        HStack(spacing: Space.s5) {
            ForEach(hints) { hint in
                HStack(spacing: Space.s3) {
                    HStack(spacing: Space.s1) {
                        ForEach(hint.caps, id: \.self) { Keycap(keys: $0, size: .small) }
                    }
                    ZStack(alignment: .leading) {
                        if let widest = hint.widestLabel {
                            Text(widest).hidden()
                        }
                        Text(hint.label)
                    }
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
                }
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(hint.label): \(hint.caps.map(Keycap.spokenName(for:)).joined(separator: ", "))"
                )
            }
        }
    }
}
