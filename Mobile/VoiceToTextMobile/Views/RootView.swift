import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// What the home list opens: pushed onto the stack on iPhone, shown in the
/// detail column beside the list on iPad.
enum HomeRoute: Hashable {
    /// With the tab a search found it by, when that isn't the transcript.
    case recording(UUID, DetailTab? = nil)
    case macConversations(String)
    case macConversation(String, UUID, SearchFocus? = nil)
}

/// The search a Mac conversation was opened from: what to mark in it, and
/// the tab the match is on.
struct SearchFocus: Hashable {
    let query: String
    let field: RemoteSearchHit.Field
}

extension KeyboardShortcut {
    /// ⌘R: starts a recording, and stops one.
    static let record = KeyboardShortcut("r", modifiers: .command)
}

extension EnvironmentValues {
    /// Off while a search field is being typed in, so Space types a space
    /// there instead of playing.
    @Entry var playbackShortcutEnabled = true
}

/// On iPhone, and on iPad in a narrow window, a stack: the list, and a
/// recording pushed over it. On iPad at regular width, a split view: the
/// same list in the sidebar, Record at its foot, and the selected recording
/// beside it.
struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var path: [HomeRoute] = []
    @State private var selection: HomeRoute?
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var macSearch = MacSearch()
    @State private var showSettings = false
    @State private var showFilePicker = false
    @State private var showRecorder = false
    @State private var problem: RootProblem?
    @AppStorage("home.recordDestination") private var destinationID = ""

    private var library: Library { Library.shared }
    private var importer: Importer { Importer.shared }
    private var remote: MacRemote { MacRemote.shared }

    private var isSplit: Bool { sizeClass == .regular }

    /// A recording is being made here: nothing arriving takes over the screen.
    private var isRecording: Bool { showRecorder || Recorder.shared.isActive }

    var body: some View {
        Group {
            if isSplit {
                split
            } else {
                stack
            }
        }
        .environment(\.playbackShortcutEnabled, !searchFocused)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fullScreenCover(isPresented: $showRecorder) {
            RecordingView(
                onFinish: { finishRecording() },
                onSave: { finishRecording(transcribe: false) },
                onDiscard: { showRecorder = false }
            )
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.audio, .movie]) { result in
            switch result {
            case .success(let url):
                importer.add(url)
            case .failure(let error):
                problem = .importFailed(error.localizedDescription)
            }
        }
        .alert(shownProblem?.title ?? "", isPresented: problemBinding, presenting: shownProblem) { shown in
            if shown == .microphoneOff {
                Button("Not Now", role: .cancel) {}
                Button("Open Settings") { openAppSettings() }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: { shown in
            Text(shown.message)
        }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            importer.add(url)
            guard !isRecording else { return }
            showSettings = false
            showFilePicker = false
            path = []
            switchDestination(to: "")
        }
        .onChange(of: importer.lastImported) { _, id in
            guard let id, !isRecording else { return }
            switchDestination(to: "")
            open(.recording(id))
        }
        .onChange(of: destination?.id) {
            guard let destination, destination.conversationsLoaded else { return }
            Task { await destination.refreshConversations() }
        }
        .onChange(of: sizeClass) { _, size in
            if size == .regular {
                if let open = path.last { selection = open }
                path = []
            } else if let selection {
                path = [selection]
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: remote.setForeground(true)
            case .background:
                remote.setForeground(false)
                library.commitPendingDeletion()
            default: break
            }
        }
        .task {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "debugShowSettings") { showSettings = true }
            if UserDefaults.standard.bool(forKey: "debugRemoteSignIn") { remote.signIn() }
            if let open = UserDefaults.standard.string(forKey: "debugRemoteOpen"), let link = await DebugLaunch.waitForMac() {
                path.append(.macConversations(link.id))
                if let id = UUID(uuidString: open) {
                    path.append(.macConversation(link.id, id))
                    selection = .macConversation(link.id, id)
                } else if open == "first" {
                    await link.refreshConversations()
                    if let first = link.conversations.first {
                        path.append(.macConversation(link.id, first.id))
                        selection = .macConversation(link.id, first.id)
                    }
                }
            }
            if DebugLaunch.openFirst, let first = library.entries.first { open(.recording(first.id)) }
            if UserDefaults.standard.bool(forKey: "debugRecord") { startRecording() }
            if let seconds = UserDefaults.standard.object(forKey: "debugStopAfter") as? Double ?? Double(UserDefaults.standard.string(forKey: "debugStopAfter") ?? "") {
                try? await Task.sleep(for: .seconds(seconds))
                finishRecording()
            }
            #endif
        }
    }

    private var stack: some View {
        NavigationStack(path: $path) {
            home(selection: nil)
                .navigationDestination(for: HomeRoute.self) { opened($0) }
        }
    }

    private var split: some View {
        NavigationSplitView(columnVisibility: $columns) {
            home(selection: $selection)
                .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 440)
                .background {
                    let item = destination == nil ? "Recording" : "Conversation"
                    KeyShortcut(title: "Previous \(item)", shortcut: KeyboardShortcut(.upArrow, modifiers: []), enabled: !searchFocused) {
                        moveSelection(by: -1)
                    }
                    KeyShortcut(title: "Next \(item)", shortcut: KeyboardShortcut(.downArrow, modifiers: []), enabled: !searchFocused) {
                        moveSelection(by: 1)
                    }
                }
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
    }

    /// The list of recordings, or of the chosen Mac's conversations, with
    /// search, the toolbar and Record: the whole iPhone home screen, and the
    /// iPad's sidebar.
    private func home(selection: Binding<HomeRoute?>?) -> some View {
        Group {
            if let destination {
                MacHomeList(link: destination, query: query, search: macSearch, selection: selection)
            } else {
                LibraryList(query: query, selection: selection)
            }
        }
            .overlay(alignment: .bottom) { undoToast }
            .navigationTitle("Recordings")
            .searchable(text: $query, prompt: searchPrompt)
            .searchFocused($searchFocused)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
                ToolbarItem(placement: .principal) { destinationMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Import audio", systemImage: "square.and.arrow.down") { showFilePicker = true }
                        .disabled(importer.isImporting)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { recordBar }
            .background {
                KeyShortcut(title: "Search", shortcut: KeyboardShortcut("f", modifiers: .command)) {
                    columns = .all
                    searchFocused = true
                }
            }
    }

    @ViewBuilder
    private func opened(_ route: HomeRoute) -> some View {
        switch route {
        case .recording(let id, let tab):
            DetailView(id: id, matchedTab: tab, openSettings: { showSettings = true })
        case .macConversations(let macID):
            MacConversationsView(macID: macID)
        case .macConversation(let macID, let id, let focus):
            MacConversationView(macID: macID, id: id, focus: focus)
        }
    }

    /// The detail column: the selected recording, fresh for each one so its
    /// tab and player start over, or a prompt to pick one. A recording that
    /// was deleted, or is waiting out Undo, shows the prompt.
    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .recording(let id, let tab)? where library.visibleEntries.contains { $0.id == id }:
            opened(.recording(id, tab)).id(selection)
        case .macConversation?:
            if let selection { opened(selection).id(selection) }
        default:
            if let destination {
                ContentUnavailableView(
                    "No Conversation Selected",
                    systemImage: "laptopcomputer",
                    description: Text("Choose a conversation on \(destination.macName) to read it and play it.")
                )
            } else {
                ContentUnavailableView(
                    "No Recording Selected",
                    systemImage: "waveform",
                    description: Text("Choose a recording to read it and play it, or tap Record.")
                )
            }
        }
    }

    private func open(_ route: HomeRoute) {
        path = [route]
        selection = route
    }

    /// ↑ and ↓ in the sidebar: the row above or below, stopping at either
    /// end. With nothing selected, ↓ starts at the top and ↑ at the bottom.
    private func moveSelection(by delta: Int) {
        let routes = sidebarRoutes
        guard !routes.isEmpty else { return }
        guard let selection, let index = routes.firstIndex(where: { $0.rowID == selection.rowID }) else {
            self.selection = delta < 0 ? routes.last : routes.first
            return
        }
        self.selection = routes[min(max(index + delta, 0), routes.count - 1)]
    }

    private var sidebarRoutes: [HomeRoute] {
        if let destination { return MacHomeList.routes(link: destination, query: query, search: macSearch) }
        return LibraryList.shown(query: query).map { RecordingRowLink(entry: $0, query: query).route }
    }

    private var shownProblem: RootProblem? {
        problem ?? (isRecording ? nil : importer.failure.map(RootProblem.importFailed))
    }

    private var problemBinding: Binding<Bool> {
        Binding(
            get: { shownProblem != nil },
            set: { if !$0 { problem = nil; importer.failure = nil } }
        )
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    private var undoToast: some View {
        ZStack {
            if let pending = library.pendingDeletion {
                UndoDeleteToast(pending: pending) { library.undoPendingDeletion() }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.86),
            value: library.pendingDeletion
        )
    }

    private var destination: MacLink? {
        guard !destinationID.isEmpty else { return nil }
        return remote.homeLinks.first { $0.id == destinationID }
    }

    private var deviceName: String {
        destination?.shortName ?? "This \(ThisDevice.name)"
    }

    private var searchPrompt: String {
        remote.homeLinks.isEmpty ? "Search transcripts" : "Search \(deviceName)"
    }

    @ViewBuilder
    private var destinationMenu: some View {
        let links = remote.homeLinks
        if !links.isEmpty {
            Menu {
                Picker("Show and record on", selection: Binding(get: { destination?.id ?? "" }, set: { switchDestination(to: $0) })) {
                    Label("This \(ThisDevice.name)", systemImage: ThisDevice.symbol).tag("")
                    ForEach(links) { Label($0.shortName, systemImage: "laptopcomputer").tag($0.id) }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: destination == nil ? ThisDevice.symbol : "laptopcomputer")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(deviceName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 6)
            }
            .accessibilityLabel("Showing and recording on")
            .accessibilityValue(deviceName)
        }
    }

    /// Picking another device swaps the list, so what was open beside it on
    /// iPad belongs to a list that is gone.
    private func switchDestination(to id: String) {
        if id != (destination?.id ?? "") { selection = nil }
        destinationID = id
    }

    private var recordBar: some View {
        VStack(spacing: 10) {
            if let current = importer.current {
                HStack(spacing: 10) {
                    ProgressView(value: current.fraction)
                    Text("Importing \(current.fileName)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if !importer.waiting.isEmpty {
                        Text("\(importer.waiting.count) more waiting")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 20)
            }
            if let destination {
                MacRecordCapsule(link: destination)
            } else {
                RecordCapsule(
                    title: "Record",
                    shortcut: .record,
                    accessibility: remote.homeLinks.isEmpty ? "Start recording" : "Start recording on this \(ThisDevice.name)",
                    action: startRecording
                )
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.bar)
    }

    private func startRecording() {
        guard !showRecorder, !Recorder.shared.isActive else { return }
        Task {
            await remote.stopListening()
            do {
                try await Recorder.shared.start()
                showRecorder = true
            } catch RecorderError.microphoneDenied {
                problem = .microphoneOff
            } catch {
                problem = .recordingFailed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    private func finishRecording(transcribe: Bool = true) {
        showRecorder = false
        guard let finished = Recorder.shared.stop() else {
            problem = .nothingRecorded
            return
        }
        guard transcribe else {
            library.addPending(
                id: finished.id,
                durationSeconds: finished.duration,
                status: .savedForLater,
                markers: finished.markers
            )
            return
        }
        library.addPending(id: finished.id, durationSeconds: finished.duration, markers: finished.markers)
        Transcriber.shared.enqueue(finished.id)
        open(.recording(finished.id))
    }
}

/// What the home screen's one alert can be about, each with a title that
/// says what failed. A denied microphone gets a way to fix it.
enum RootProblem: Equatable {
    case microphoneOff
    case recordingFailed(String)
    case nothingRecorded
    case importFailed(String)

    var title: String {
        switch self {
        case .microphoneOff: return "Microphone is off for Voice to Text"
        case .recordingFailed: return "Couldn't start recording"
        case .nothingRecorded: return "Nothing was recorded"
        case .importFailed: return "Couldn't import the file"
        }
    }

    var message: String {
        switch self {
        case .microphoneOff:
            return "Turn it on in Settings to record. Your audio is transcribed on this \(ThisDevice.name) and stays here."
        case .recordingFailed(let reason), .importFailed(let reason):
            return reason
        case .nothingRecorded:
            return "No audio was captured, so there was nothing to save."
        }
    }
}

/// The floating notice after a swipe-to-delete: what went, and an Undo whose
/// ring drains over the window. Spoken for VoiceOver, since an overlay
/// appearing isn't announced on its own.
struct UndoDeleteToast: View {
    let pending: Library.PendingDeletion
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .truncationMode(.middle)
                }
            }
            .lineLimit(1)
            .padding(.trailing, 14)
            Button(action: undo) {
                HStack(spacing: 6) {
                    UndoRing(deadline: pending.deadline, window: pending.window)
                    Text("Undo")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(.systemBackground))
                .padding(.horizontal, 13)
                .frame(height: 34)
                .background(Color(.label), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Undo delete")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(Color(.label).opacity(0.1), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 6)
        .onAppear { announce() }
        .onChange(of: pending.ids) { announce() }
    }

    private var title: String {
        pending.ids.count == 1 ? "Recording deleted" : "\(pending.ids.count) recordings deleted"
    }

    /// Which one it was: "Today at 14:07 · 1:34:05", or an imported file's
    /// name in place of the date. Nil for more than one.
    private var detail: String? {
        guard pending.ids.count == 1, let entry = Library.shared.entry(id: pending.ids[0]) else { return nil }
        let name = entry.sourceFileName ?? RecordingDateFormat.rowLabel(entry.createdAt)
        return "\(name) · \(DurationFormat.clock(entry.durationSeconds))"
    }

    private func announce() {
        let subject = [title, detail].compactMap { $0 }.joined(separator: ". ")
        var message = AttributedString(subject + ". Undo available.")
        message.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(message).post()
    }
}

private struct UndoRing: View {
    let deadline: Date
    let window: TimeInterval

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 30)) { context in
            let remaining = max(deadline.timeIntervalSince(context.date), 0)
            let fraction = min((reduceMotion ? remaining.rounded(.up) : remaining) / max(window, 0.1), 1)
            ZStack {
                Circle()
                    .stroke(lineWidth: 1.75)
                    .opacity(0.25)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 12, height: 12)
        }
        .accessibilityHidden(true)
    }
}

/// A keyboard shortcut for something the screen already offers by touch, with
/// no control of its own. It lists under ⌘ in iPad's shortcuts overlay.
struct KeyShortcut: View {
    let title: String
    let shortcut: KeyboardShortcut
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .keyboardShortcut(shortcut)
            .disabled(!enabled)
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct RecordCapsule: View {
    let title: String
    var stops = false
    var enabled = true
    var shortcut: KeyboardShortcut?
    let accessibility: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if stops {
                    RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 13, height: 13)
                } else if enabled {
                    Circle().fill(Palette.live).frame(width: 14, height: 14)
                }
                Text(title)
                    .font(.headline)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .foregroundStyle(stops ? Color.white : Color(.systemBackground))
            .background(stops ? Palette.live : Color(.label), in: Capsule())
            .opacity(enabled ? 1 : 0.4)
        }
        .keyboardShortcut(shortcut)
        .disabled(!enabled)
        .accessibilityLabel(accessibility)
        .padding(.horizontal, 20)
    }
}

struct MacRecordCapsule: View {
    let link: MacLink

    var body: some View {
        let name = link.shortName
        switch link.connection {
        case .idle, .connecting:
            RecordCapsule(title: "Connecting to \(name)…", enabled: false, accessibility: "Connecting to \(name)") {}
        case .unreachable:
            RecordCapsule(title: "\(name) isn't reachable", enabled: false, accessibility: "\(name) isn't reachable") {}
        case .connected:
            switch link.status?.state {
            case .recording:
                let canSave = link.canStopAndSave
                VStack(spacing: 10) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let clock = DurationFormat.clock(link.elapsed(at: context.date))
                        RecordCapsule(
                            title: canSave ? "Stop & Transcribe · \(clock)" : "Stop · \(clock)",
                            stops: true,
                            enabled: !link.isSending,
                            shortcut: .record,
                            accessibility: canSave ? "Stop and transcribe on \(name)" : "Stop recording on \(name)"
                        ) {
                            Task { await link.stopRecording() }
                        }
                    }
                    if canSave {
                        Button {
                            Task { await link.stopRecording(transcribe: false) }
                        } label: {
                            Label("Stop & Save", systemImage: "square.and.arrow.down")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .foregroundStyle(Color.primary)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                                .opacity(link.isSending ? 0.4 : 1)
                        }
                        .buttonStyle(.plain)
                        .disabled(link.isSending)
                        .accessibilityLabel("Stop and save on \(name)")
                        .accessibilityHint("Saves the audio on \(name) without transcribing it")
                        .padding(.horizontal, 20)

                        Text("Stop & Save keeps the audio on \(name) to transcribe later.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                }
            case .transcribing where link.status?.saving == true:
                RecordCapsule(title: "Saving on \(name)…", enabled: false, accessibility: "Saving on \(name)") {}
            case .transcribing, .importing:
                RecordCapsule(title: "Transcribing on \(name)…", enabled: false, accessibility: "Transcribing on \(name)") {}
            case .idle, .error, nil:
                RecordCapsule(
                    title: link.isSending ? "Starting on \(name)…" : "Record on \(name)",
                    enabled: !link.isSending,
                    shortcut: .record,
                    accessibility: "Start recording a conversation on \(name)"
                ) {
                    Task { await link.startRecording() }
                }
            }
        }
    }
}

/// The home list: a plain `List` on iPhone, where rows push; on iPad one
/// whose selection drives the detail column, kept scrolled to the selected
/// row as ↑ and ↓ move it.
struct HomeList<Content: View>: View {
    let selection: Binding<HomeRoute?>?
    @ViewBuilder let content: Content

    var body: some View {
        if let selection {
            ScrollViewReader { proxy in
                List(selection: selection) { content }
                    .onChange(of: selection.wrappedValue) { _, route in
                        guard let id = route?.rowID else { return }
                        proxy.scrollTo(id)
                    }
            }
        } else {
            List { content }
        }
    }
}

extension HomeRoute {
    /// The id the row for this route is listed under.
    var rowID: UUID? {
        switch self {
        case .recording(let id, _), .macConversation(_, let id, _): return id
        case .macConversations: return nil
        }
    }
}

struct LibraryList: View {
    let query: String
    /// The iPad sidebar's selection; nil on iPhone, where a row pushes.
    var selection: Binding<HomeRoute?>?

    private var library: Library { Library.shared }

    /// The rows on screen, top to bottom.
    static func shown(query: String) -> [RecordingHistoryEntry] {
        let visible = Library.shared.visibleEntries
        return HistorySearch.isActive(query) ? HistorySearch.filter(visible, query: query) : visible
    }

    var body: some View {
        let searching = HistorySearch.isActive(query)
        let visible = library.visibleEntries
        let shown = Self.shown(query: query)

        HomeList(selection: selection) {
            ModelBanner()

            if visible.isEmpty {
                ContentUnavailableView(
                    "No recordings yet",
                    systemImage: "waveform",
                    description: Text("Tap Record at a meeting, a lecture or on the go. The transcript is made on this \(ThisDevice.name).")
                )
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else if searching, shown.isEmpty {
                ContentUnavailableView.search(text: query.trimmingCharacters(in: .whitespacesAndNewlines))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else if searching {
                Section("Results · \(shown.count)") {
                    ForEach(shown) { RecordingRowLink(entry: $0, query: query) }
                        .onDelete { delete($0, from: shown) }
                }
            } else {
                ForEach(HistoryDateGrouping.sections(of: shown)) { section in
                    Section(section.title) {
                        ForEach(section.entries) { RecordingRowLink(entry: $0, query: "") }
                            .onDelete { delete($0, from: section.entries) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func delete(_ offsets: IndexSet, from entries: [RecordingHistoryEntry]) {
        let window = UIAccessibility.isVoiceOverRunning ? 10 : Library.undoWindow
        library.deleteWithUndo(ids: offsets.map { entries[$0].id }, window: window)
    }
}

struct RecordingRowLink: View {
    let entry: RecordingHistoryEntry
    let query: String

    /// More than two lines on the widest iPad, its paragraphs run together so
    /// neither line is spent on the gap between them.
    private var preview: String { SearchSnippet.collapsed(entry.transcript.prefix(400)) }

    /// Where the search matched, when it isn't in the transcript.
    private var passage: HistorySearch.Passage? { HistorySearch.passage(of: entry, query: query) }

    var route: HomeRoute { .recording(entry.id, passage.flatMap { DetailTab($0.place) }) }

    var body: some View {
        let passage = passage
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    if let fileName = entry.sourceFileName {
                        SourceFileLabel(name: fileName, query: query)
                    }
                    if entry.transcriptIsPlaceholder {
                        PendingLabel(entry: entry)
                    } else {
                        if let passage {
                            Text(passage.label)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(HistorySearch.highlighted(passage?.text ?? preview, query: query))
                            .font(.body)
                            .lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        Text(RecordingDateFormat.rowLabel(entry.createdAt))
                        Text("·")
                        Text(DurationFormat.clock(entry.durationSeconds))
                        if entry.summary != nil {
                            Image(systemName: "text.alignleft").accessibilityLabel("Has summary")
                        }
                        if let items = entry.actionItems, !items.items.isEmpty {
                            Image(systemName: "checklist").accessibilityLabel("Has action items")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if entry.isSavedForLater, !Transcriber.shared.isWaiting(entry.id) {
                    Button("Transcribe") { Transcriber.shared.enqueue(entry.id) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(Color.primary)
                        .accessibilityLabel("Transcribe recording from \(RecordingDateFormat.rowLabel(entry.createdAt))")
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// The name of the file a recording was imported from, above its transcript.
struct SourceFileLabel: View {
    let name: String
    let query: String

    var body: some View {
        Text(HistorySearch.highlighted(name, query: query))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

struct PendingLabel: View {
    let entry: RecordingHistoryEntry

    var body: some View {
        let transcriber = Transcriber.shared
        HStack(spacing: 8) {
            if transcriber.activeID == entry.id {
                ProgressView()
                Text("Transcribing…")
            } else if transcriber.queue.contains(entry.id) {
                Image(systemName: "clock")
                Text(waitingText(transcriber.modelState))
            } else if entry.isSavedForLater {
                Image(systemName: "waveform")
                Text(HistorySearch.notTranscribedYetLabel)
            } else {
                Image(systemName: "exclamationmark.triangle")
                Text(HistorySearch.notTranscribedLabel)
            }
        }
        .font(.body)
        .foregroundStyle(.secondary)
    }

    private func waitingText(_ state: Transcriber.ModelState) -> String {
        switch state {
        case .ready: return "Waiting to be transcribed"
        case .preparing: return "Waiting for the speech model"
        case .missing, .failed: return Transcriber.isModelDownloaded ? "Waiting to be transcribed" : "Needs the speech model"
        }
    }
}

struct ModelBanner: View {
    var body: some View {
        let transcriber = Transcriber.shared
        switch transcriber.modelState {
        case .ready:
            EmptyView()
        case .missing:
            if !Transcriber.isModelDownloaded {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Download the speech model", systemImage: "arrow.down.circle")
                            .font(.headline)
                        Text("About \(Transcriber.approxDownloadMB) MB, once. After that, recordings are transcribed on this \(ThisDevice.name), with no internet and at no cost.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Download") { transcriber.prepareModel() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 6)
                }
            }
        case .preparing(let fraction, let message):
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Preparing the speech model")
                        .font(.headline)
                    ProgressView(value: min(max(fraction, 0), 1))
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
        case .failed(let message):
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label("The speech model couldn't be prepared", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Try again") { transcriber.prepareModel() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 6)
            }
        }
    }
}
