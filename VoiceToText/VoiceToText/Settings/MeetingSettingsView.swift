import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings pane for conversation recording: capture a long conversation (mic +
/// system audio) in the background, then transcribe it on stop and save it to
/// History. The recorder card on top, its options folded under it, then the
/// recorded conversations under date headers.
struct MeetingsPane: View {
    @Bindable private var controller = MeetingController.shared
    @Bindable private var store = RecordingHistoryStore.shared
    @Bindable private var player = HistoryAudioPlayer.shared
    @Bindable private var registry = ModelRegistry.shared
    @Bindable private var hotkeyStore = HotkeyStore.shared
    private let videoSources = ScreenVideoSources.shared
    @State private var screenGranted = ScreenCapturePermission.isGranted
    /// Which insight tab each conversation row is showing. Owned here: rows
    /// are lazy, so a row's own `@State` would not survive scrolling.
    @State private var insightTabs: [UUID: InsightTab] = [:]
    /// The one open conversation row.
    @State private var expandedID: UUID?
    /// True while a drag from Finder is hovering over the pane. Only turns into a
    /// visible drop affordance when the controller is idle (see `isDropActive`).
    @State private var isDropTargeted = false
    /// Whether Recording Options is open. Remembered, folded by default: its
    /// settings are set once and left.
    @AppStorage("conversation.optionsExpanded") private var optionsExpanded = false
    /// The same key `ConversationHUDPanel` watches, so a change lands at once —
    /// on a recording already running too.
    @AppStorage(ConversationHUDSetting.defaultsKey)
    private var hudSetting: ConversationHUDSetting = ConversationHUDSetting.defaultValue
    /// Screen + Audio rather than Audio Only. The same key the menu bar's
    /// "Record Screen Video" sets, read as a recording starts.
    @AppStorage(ConversationVideoSetting.defaultsKey) private var recordsScreen = ConversationVideoSetting.defaultValue
    @AppStorage(ConversationSilenceTrimmer.defaultsKey) private var removeSilence = false
    @AppStorage(ConversationSilenceTrimmer.keepOriginalDefaultsKey) private var keepOriginal = false
    /// The same key `CallPromptController` reads; each switch is handed to it,
    /// so the watching starts or stops at once.
    @AppStorage(CallPromptSetting.defaultsKey) private var suggestsOnCalls = CallPromptSetting.defaultValue
    /// Under it, and handed over the same way.
    @AppStorage(CallEndPromptSetting.defaultsKey) private var offersStopWhenCallEnds = CallEndPromptSetting.defaultValue
    /// Discard's confirmation, for a recording past
    /// `ConversationDiscardPolicy.confirmationThreshold`, and the length it
    /// names, read when Discard was pressed.
    @State private var confirmingDiscard = false
    @State private var discardLength: TimeInterval = 0
    /// The microphone a conversation will record from, for the recorder's
    /// inputs line. Re-read when the preference announces a change.
    @State private var micPreference = MicrophonePreference.stored(in: .standard)
    private let inputMonitor = InputDeviceMonitor.shared
    private let transcripts = TranscriptRegenerator.shared
    @Environment(\.motion) private var motion

    /// Types the drop is registered for. A Finder drag arrives as a plain
    /// `public.file-url` provider that does *not* conform to the media content
    /// types, so `.fileURL` must be present or the pane never becomes a drop
    /// target. The media types are kept so promised-content drags from other
    /// apps still register. The file's actual kind is validated on drop.
    private let acceptedDropTypes: [UTType] = [.fileURL] + MediaFileImport.acceptedContentTypes

    /// Show the "drop to transcribe" overlay only when a drag is hovering *and*
    /// we're free to take it.
    private var isDropActive: Bool { isDropTargeted && !controller.isRecorderBusy }

    /// Hovering, but the pane is mid-job — the drop will bounce, so say why.
    private var isDropBlocked: Bool { isDropTargeted && controller.isRecorderBusy }

    /// Saved conversation recordings, newest first.
    private var conversations: [RecordingHistoryEntry] {
        store.entries.filter { $0.source == .meeting }
    }

    /// How many conversations the Recent group shows before handing off to
    /// History.
    private static let recentLimit = 10

    var body: some View {
        PaneScaffold {
            ClosedModelsBanner(registry: registry, role: .conversations)

            VStack(alignment: .leading, spacing: FormMetrics.groupLabelGap) {
                stateCard
                SettingsGroupFooter(captureFooter)
            }

            transcriptProgress

            recordingOptionsGroup

            if controller.state == .idle, let notice = controller.savedNotice {
                savedBanner(notice)
            }

            conversationsList
        }
        .animation(motion.layout, value: controller.state)
        .animation(motion.layout, value: controller.discarded)
        .animation(motion.layout, value: controller.savedNotice)
        .animation(motion.layout, value: transcripts.queue)
        .animation(motion.layout, value: transcripts.failedConversation)
        .animation(motion.layout, value: conversations)
        .animation(motion.layout, value: controller.capture)
        .animation(motion.layout, value: recordsScreen)
        // The whole pane is a drop target for a single audio/video file.
        .onDrop(of: acceptedDropTypes, isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .overlay {
            // Keyed on the hover itself, not on `isDropActive` — the blocked
            // variant has to fade in and out on the same signal.
            dropOverlay
                .animation(motion.layout, value: isDropTargeted)
        }
        .onAppear {
            screenGranted = ScreenCapturePermission.isGranted
            store.refreshDiskUsage()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenGranted = ScreenCapturePermission.isGranted
            store.refreshDiskUsage()
        }
        // Device listeners only while idle: during a recording they would
        // contend with the capture's audio graph, and the line shows the
        // last known name anyway.
        .task(id: controller.isRecorderBusy) {
            guard !controller.isRecorderBusy else { return }
            await inputMonitor.observe()
        }
        .onReceive(NotificationCenter.default.publisher(for: MicrophonePreference.didChangeNotification)) { _ in
            micPreference = MicrophonePreference.stored(in: .standard)
        }
        // Don't strand a stale error or confirmation, or keep a clip playing,
        // when the user navigates away (dismissError is a no-op while busy).
        .onDisappear {
            controller.dismissError()
            controller.dismissSavedNotice()
            transcripts.dismissFailedConversation()
            player.stop()
        }
        .overlay {
            UndoDeletionBar(
                store: store,
                insightTabs: $insightTabs,
                expandedID: $expandedID,
                takesCommandZ: !discardTakesCommandZ
            )
        }
    }

    /// Whether the discard notice's Undo holds ⌘Z: it's up, and no Undo
    /// toast newer than it is. With both up, the newer one takes the key.
    private var discardTakesCommandZ: Bool {
        guard let discarded = controller.discarded else { return false }
        // `undoCountdown` isn't observed; what `hasOpenUndo` reads, which
        // changes with it, is.
        guard store.hasOpenUndo,
              let toast = store.undoCountdown else { return true }
        return discarded.countdown.startedAt > toast.startedAt
    }

    /// What the choice on the card means, or what is being recorded now.
    private var captureFooter: String {
        if controller.state == .importing {
            return "You can close this window. VoiceToText keeps working, and the transcript will be in History."
        }
        guard isRecording ? controller.capture.recordsScreen : recordsScreen else {
            return "Records your microphone and everything playing on this Mac. Stop & Save keeps the audio so you can transcribe it later."
        }
        return "Records \(filmed), your microphone and everything playing on this Mac. The video takes about 1 GB an hour and stays on this Mac."
    }

    /// What the video shows, within a sentence. Start asks for a window that
    /// hasn't been chosen.
    private var filmed: String { videoSources.source.phrase ?? "the window you choose" }

    // MARK: - Recorded conversations

    /// The latest conversations in one group of compact rows that open on
    /// click; "Show All" on its header opens History filtered to
    /// conversations, where search and filters live.
    @ViewBuilder
    private var conversationsList: some View {
        // One scan of History per pass: the pane re-renders at meter rate
        // while recording.
        let conversations = conversations
        if conversations.isEmpty {
            // While the first one records or is saved, the session card's
            // progress is the state; "nothing yet" would contradict it.
            if !controller.isRecorderBusy {
                LibraryEmptyState(
                    systemImage: "person.2.wave.2",
                    title: "No conversations yet",
                    message: "Record a call, or drop an audio or video file here. Transcripts appear in this list and in History."
                )
                .transition(.opacity)
            }
        } else {
            RecordingSectionsList(
                sections: [HistorySection(id: "recent", title: "Recent", entries: Array(conversations.prefix(Self.recentLimit)))],
                showsTypeBadge: false,
                paneStopsTranscription: true,
                insightTabs: $insightTabs,
                expandedID: $expandedID,
                headerLink: .init(
                    title: conversations.count > Self.recentLimit
                        ? "Show All (\(conversations.count))"
                        : "Open in History",
                    help: "Open History showing every conversation, with search and filters",
                    action: {
                        HistoryPane.pendingFilter = .conversations
                        SettingsRouter.shared.pendingSection = .history
                    }
                )
            )
        }
    }

    // MARK: - State-driven card

    @ViewBuilder
    private var stateCard: some View {
        switch controller.state {
        case .idle, .error, .recording, .saving:
            sessionCard
        case .importing:
            importingCard
        }
    }

    // MARK: - Recording options

    /// The transcription model, Remove silence, the call prompt and the
    /// Recording HUD, folded to one row that says what the next recording
    /// will use. The summary shows only while folded; open, the rows say it
    /// themselves.
    private var recordingOptionsGroup: some View {
        SettingsGroup {
            recordingOptionsDisclosure

            if optionsExpanded {
                if showsTranscriptionModel {
                    transcriptionModelRow
                }
                SettingsRow(
                    "Remove silence",
                    caption: recordsScreen
                        ? "Cuts stretches with no speech out of the saved audio before transcribing. Screen video keeps its full length."
                        : "Cuts stretches with no speech out of the saved audio before transcribing.",
                    isOn: $removeSilence
                )
                if removeSilence {
                    SettingsRow(
                        "Keep original",
                        caption: "Also saves the full recording next to the trimmed one.",
                        isOn: $keepOriginal
                    )
                }
                SettingsRow(
                    "Suggest recording when a call starts",
                    caption: "Zoom, Teams, FaceTime, Webex, Slack, Discord and browser calls. Nothing records until you click Record.",
                    isOn: $suggestsOnCalls
                )
                if suggestsOnCalls {
                    CallPromptAppsRows()
                    SettingsRow(
                        "Offer to stop when the call ends",
                        caption: "Asks once the call app lets go of the microphone and the recording goes quiet. Without an answer, the recording stops and is transcribed after a minute.",
                        isOn: $offersStopWhenCallEnds
                    )
                }
                hudRow
            }
        }
        .animation(motion.layout, value: optionsExpanded)
        .animation(motion.layout, value: showsTranscriptionModel)
        .animation(motion.layout, value: removeSilence)
        .animation(motion.layout, value: suggestsOnCalls)
        .onChange(of: suggestsOnCalls) { _, _ in CallPromptController.shared.applySetting() }
        .onChange(of: offersStopWhenCallEnds) { _, _ in CallPromptController.shared.applySetting() }
        .settingsDisclosure(SettingsIndex.Disclosure.recordingOptions, isExpanded: $optionsExpanded)
        // The call apps' list folds inside this one: a result there opens both.
        .settingsDisclosure(SettingsIndex.Disclosure.callPromptApps, isExpanded: $optionsExpanded)
    }

    /// The whole row is the disclosure button, chevron on the leading side.
    private var recordingOptionsDisclosure: some View {
        Button {
            optionsExpanded.toggle()
        } label: {
            HStack(spacing: Space.s4) {
                Image(systemName: "chevron.right")
                    .font(Typo.captionMedium)
                    .foregroundStyle(Palette.inkMuted)
                    .rotationEffect(.degrees(optionsExpanded ? 90 : 0))
                    .frame(width: Space.s5)
                    .accessibilityHidden(true)
                Text("Recording Options")
                    .typo(.body)
                    .foregroundStyle(Palette.ink)
                    .fixedSize()
                Spacer(minLength: Space.s5)
                if !optionsExpanded {
                    recordingOptionsSummaryText
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .settingsRowPadding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(optionsExpanded ? "Hide recording options" : "Show recording options")
        .accessibilityLabel("Recording options")
        .accessibilityValue(optionsExpanded ? "Expanded" : "Collapsed, \(recordingOptionsSummary)")
    }

    /// "☁ GPT Transcribe · OpenAI · Small HUD" — the one place the folded pane
    /// names the model, with where it runs.
    private var recordingOptionsSummaryText: Text {
        guard let model = registry.conversationModel else { return Text(recordingOptionsSummary) }
        return Text(Image(systemName: model.sourceSymbol)) + Text(" \(model.nameWithSource) · \(optionsSummaryTail)")
    }

    /// "GPT Transcribe · OpenAI · Small HUD" — what the next recording will use.
    private var recordingOptionsSummary: String {
        let model = registry.conversationModel?.nameWithSource ?? "No model"
        return "\(model) · \(optionsSummaryTail)"
    }

    /// "Small HUD", or "Small HUD · Silence removed".
    private var optionsSummaryTail: String {
        let hud = hudSetting == .off ? "HUD off" : "\(hudSetting.title) HUD"
        return removeSilence ? "\(hud) · Silence removed" : hud
    }

    /// Not during an import, which took its model as it started. A recording
    /// takes it only as it stops.
    private var showsTranscriptionModel: Bool { controller.state != .importing }

    /// A transcription model for conversations, independent of dictation's.
    /// Streaming models are excluded: they're built for live mic input.
    private var transcriptionModelRow: some View {
        SettingsRow("Transcription model", caption: conversationModelLocation) {
            MinimalDropdown(
                selection: conversationModelBinding,
                sections: conversationModelSections,
                title: "Transcription model",
                tooltip: "The model that transcribes conversations and imported files"
            )
            .disabled(controller.holdsConversationModel)
        }
    }

    /// Off / Small / Medium / Large — the card that floats over every app while
    /// a conversation records. One row, no preview: the HUD family is previewed
    /// on General, and this plate should not push the recordings off screen.
    private var hudRow: some View {
        SettingsRow("Conversation HUD", caption: hudCaption) {
            Picker("Conversation HUD", selection: $hudSetting) {
                ForEach(ConversationHUDSetting.allCases) { setting in
                    Text(setting.title).tag(setting)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
        }
    }

    private var hudCaption: String {
        switch hudSetting {
        case .off: return "No floating card; the menu bar shows the recording."
        case .small: return "Floats over every app: meter, clock and the two Stop buttons."
        case .medium: return "Floats over every app: one row with Stop & Save and Stop & Transcribe."
        case .large: return "Floats over every app: wide meter, clock, Stop & Save and Stop & Transcribe."
        }
    }

    /// Where the audio goes, for the model a conversation will actually use —
    /// a cloud model uploads an hour of someone's meeting. While one records,
    /// also when the choice counts.
    private var conversationModelLocation: String {
        guard let model = registry.conversationModel else {
            return "Used for recordings and uploaded files."
        }
        if let provider = model.backend.cloudProvider {
            return isRecording
                ? "Used when you stop. Audio is uploaded to \(provider.displayName)."
                : "Audio is uploaded to \(provider.displayName) to transcribe it."
        }
        return isRecording
            ? "Used when you stop. Audio never leaves this Mac."
            : "Transcribed on this Mac; audio never leaves it."
    }

    /// The catalog minus streaming/realtime engines, which don't apply to
    /// buffered file transcription, and the ones closing soon.
    private var selectableConversationModels: [ModelDescriptor] {
        ModelCatalog.choices(keeping: registry.conversationModelId).filter { !$0.isRealtime }
    }

    /// A lead "Same as dictation" option (the model it actually transcribes
    /// with as its detail), then the models grouped "On this Mac" / by provider.
    private var conversationModelSections: [DropdownSection<String?>] {
        var sections: [DropdownSection<String?>] = [
            DropdownSection(items: [
                DropdownItem<String?>(
                    value: nil,
                    title: "Same as dictation",
                    detail: sameAsDictationDetail
                )
            ])
        ]
        sections += DropdownSection.models(selectableConversationModels, value: { Optional($0.id) })
        return sections
    }

    /// Names the model "Same as dictation" really uses. A live dictation model
    /// never transcribes recordings — `ModelRegistry.conversationModel` swaps in
    /// a batch one — so the line says which, and why.
    private var sameAsDictationDetail: String? {
        guard let used = registry.dictationModelForConversations else { return nil }
        let name = used.model.sectionedDisplayName
        guard used.model.id != registry.activeModel?.id else { return name }
        return used.needsDownload ? "\(name) (download needed)" : "\(name) (dictation model is live)"
    }

    private var conversationModelBinding: Binding<String?> {
        Binding(
            // A stored id no longer in the catalog resolves as "same as
            // dictation" — surface that instead of a selection no tag matches.
            get: {
                guard let id = registry.conversationModelId,
                      ModelCatalog.model(for: id) != nil else { return nil }
                return id
            },
            set: { registry.setConversationModel($0) }
        )
    }

    // MARK: - Session card
    //
    // One plate for the whole record → save cycle. At rest it is two
    // lines: what will be captured, and the two ways to start, with the choice
    // of audio or screen + audio between them. Recording adds the clock and the
    // live meter in place, and names what it captures; stopping freezes the meter
    // until the recording is in History, and then the card is ready for the next
    // one while the transcript's progress has a line of its own.

    private var isRecording: Bool { controller.state == .recording }
    private var isSaving: Bool { controller.state == .saving }

    private var sessionCard: some View {
        Plate {
            VStack(alignment: .leading, spacing: Space.s5) {
                sessionHeader

                if isRecording || isSaving {
                    LevelBars(
                        samples: controller.levelHistory,
                        tint: Palette.ink,
                        isFrozen: !isRecording
                    )
                    .frame(height: 44)
                    .transition(.opacity)
                    .accessibilityHidden(true)
                }

                if let warning = isRecording ? controller.capture.warning : nil {
                    captureWarning(warning)
                }

                if let loss = isRecording ? controller.microphoneLoss : nil {
                    captureWarning(loss.message)
                }

                if canChooseCapture {
                    capturePicker
                    if recordsScreen {
                        ScreenVideoTiles(showsPreviews: screenGranted)
                            .transition(.opacity)
                    }
                }

                if canChooseCapture, let model = modelMissingKey, let provider = model.backend.cloudProvider {
                    missingKeyNote(model, provider: provider)
                        .transition(.opacity)
                }

                sessionActions

                if case .error(let message) = controller.state {
                    // Only when the recording reached History: after a failed
                    // start or a too-short stop there is nothing there to show.
                    sessionError(message, isInHistory: controller.erroredRecording != nil) {
                        controller.dismissError()
                    }
                }
            }
        }
        // On the card rather than on Discard, which goes when the recording
        // stops: from the HUD, the shortcut or the iPhone while this is up.
        .confirmationDialog(
            ConversationDiscardPolicy.confirmationTitle(recordedSeconds: discardLength),
            isPresented: $confirmingDiscard,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                Task { await controller.discard() }
            }
            Button("Keep Recording", role: .cancel) {}
        } message: {
            Text(ConversationDiscardPolicy.confirmationMessage)
        }
        .onChange(of: isRecording) { _, recording in
            if !recording { confirmingDiscard = false }
        }
    }

    /// "● Ready" on one baseline, the inputs under it — all on the card's one
    /// leading edge, with the buttons and the shortcut below. Without Screen
    /// Recording access, that it's needed and why.
    private var sessionHeader: some View {
        HStack(alignment: .top, spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(alignment: .center, spacing: Space.s3) {
                    if isSaving {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        SessionDot(isLive: isRecording, restingTone: restingTone)
                    }
                    Text(sessionTitle)
                        .typo(.headline)
                        .foregroundStyle(Palette.ink)
                }
                if showsMicrophoneMenu {
                    microphoneLine
                } else {
                    Text(sessionDetail)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // The microphone's menu has to be an element of its own.
            .accessibilityElement(children: showsMicrophoneMenu ? .contain : .combine)

            Spacer(minLength: Space.s4)

            // Counts while recording and holds the length while it is saved.
            if isRecording || isSaving {
                Text(controller.elapsed.formattedClock)
                    .font(Typo.clockLarge)
                    .foregroundStyle(isRecording ? Palette.ink : Palette.inkMuted)
                    .contentTransition(.numericText())
                    .accessibilityLabel("Elapsed \(controller.elapsed.formattedClock)")
            }
        }
    }

    /// The app-wide ready green when a recording can start; attention when
    /// something is in the way (no Screen Recording access, a failed start, a
    /// model that couldn't transcribe the recording).
    private var restingTone: AppStatus.Tone {
        if case .error = controller.state { return .attention }
        return screenGranted && modelMissingKey == nil ? .ready : .attention
    }

    /// The conversation model, when it can't run for want of an API key.
    private var modelMissingKey: ModelDescriptor? {
        guard let model = registry.conversationModel,
              let provider = model.backend.cloudProvider, !provider.hasAPIKey else { return nil }
        return model
    }

    private var sessionTitle: String {
        switch controller.state {
        case .recording: return "Recording \(controller.capture.phrase)"
        case .saving: return controller.isRemovingSilence ? "Removing silence…" : "Saving…"
        case .idle, .error, .importing: return screenGranted ? "Ready" : PermissionCopy.screenRecordingTitle
        }
    }

    /// What is being captured: "MacBook Pro Microphone + system audio", and
    /// "+ screen" when that is too. The model is named once, in Recording
    /// Options. While saving, what is happening instead; without Screen
    /// Recording access, why it is needed.
    private var sessionDetail: String {
        if isSaving {
            return controller.isRemovingSilence ? Self.removingSilenceDetail : "Filing the recording in History."
        }
        guard isRecording else { return PermissionCopy.screenRecordingPurpose }
        let mic = controller.recordedMicrophoneName ?? "Microphone"
        return "\(mic) \(Self.otherInputs(filmsScreen: controller.capture.recordsScreen))"
    }

    /// The same line before a recording, when the microphone can still be
    /// changed: its name is a menu.
    private var microphoneLine: some View {
        // Centred: the menu has no baseline to share, and one font keeps the
        // two level.
        HStack(alignment: .center, spacing: Space.s1) {
            InlineMicrophoneMenu(name: microphoneName ?? "Microphone", menu: microphoneMenu) {
                MicrophonePreference.select(uid: $0, from: inputMonitor.snapshot, in: .standard)
            }
            // Its hover fill reaches past the text, which stays on the card's
            // leading edge and in the line.
            .padding(.leading, -Space.s2)
            .padding(.vertical, -Space.s1)
            Text(Self.otherInputs(filmsScreen: recordsScreen))
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
                .lineLimit(1)
                .layoutPriority(1)
        }
    }

    private var showsMicrophoneMenu: Bool { canChooseCapture && screenGranted }

    /// What is recorded besides the microphone, after its name.
    private static func otherInputs(filmsScreen: Bool) -> String {
        filmsScreen ? "+ system audio + screen" : "+ system audio"
    }

    private var microphoneMenu: MicrophoneMenu {
        MicrophoneMenu(
            storedUID: micPreference.uid,
            lastKnownName: micPreference.lastKnownName,
            snapshot: inputMonitor.snapshot
        )
    }

    /// The pinned microphone while it is connected, otherwise the system
    /// default the recorder will fall back to.
    private var microphoneName: String? {
        let menu = microphoneMenu
        if let uid = menu.selection,
           let row = menu.devices.first(where: { $0.value == uid }),
           row.detail == nil {
            return row.title
        }
        return inputMonitor.snapshot?.defaultInputName ?? micPreference.lastKnownName
    }

    /// Between recordings: one in progress captures what it started with.
    private var canChooseCapture: Bool {
        switch controller.state {
        case .idle, .error: return true
        case .recording, .saving, .importing: return false
        }
    }

    /// Audio Only / Screen + Audio, right above the button it changes — both
    /// spelled out, so it is never a guess what Start will record.
    private var capturePicker: some View {
        Picker("What to record", selection: $recordsScreen) {
            Text(ConversationCapture.audioOnly.title).tag(false)
            Text(ConversationCapture.screenAndAudio.title).tag(true)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .fixedSize()
        .help("Choose whether a conversation also records a video of a display or one window")
        .accessibilityHint("Screen + Audio also records a video of a display or one window")
        .settingsAnchor(SettingsIndex.Anchor.capture, style: .control)
    }

    /// The screen video or the microphone failed and the rest didn't: say so
    /// where the clock is still counting.
    private func captureWarning(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(Typo.caption)
                .foregroundStyle(Palette.signalWarn)
                .accessibilityHidden(true)
            Text(message)
                .typo(.caption)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// The chosen model can't transcribe: what a recording made now would
    /// come to, and the two ways to change that. Start still works.
    private func missingKeyNote(_ model: ModelDescriptor, provider: CloudProvider) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            WarningNote(message: MeetingTranscriptionIssue.missingKeyWarning(
                for: model.sectionedDisplayName, provider: provider
            )) {}
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s4) { missingKeyButtons(model, provider: provider) }
                VStack(alignment: .leading, spacing: Space.s3) { missingKeyButtons(model, provider: provider) }
            }
        }
    }

    @ViewBuilder
    private func missingKeyButtons(_ model: ModelDescriptor, provider: CloudProvider) -> some View {
        Button("Add API Key…") {
            SettingsRouter.shared.showAPIKey(of: provider)
        }
        .buttonTier(.secondary)
        .controlSize(.small)
        .help("Add \(provider.apiKeyPhrase) in Models")

        if let fallback = registry.localFallback(replacing: model.id, canDownload: false),
           let local = ModelCatalog.model(for: fallback.modelID) {
            Button("Use \(local.sectionedDisplayName)") {
                registry.setConversationModel(local.id)
            }
            .buttonTier(.secondary)
            .controlSize(.small)
            .help("Transcribe conversations on this Mac with \(local.sectionedDisplayName)")
        }
    }

    @ViewBuilder
    private var sessionActions: some View {
        switch controller.state {
        case .idle, .error:
            VStack(alignment: .leading, spacing: Space.s3) {
                // The Undo notice sits beside the buttons where the card is
                // wide enough and under them where it isn't: squeezed into
                // one row, it wrapped the buttons' titles.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s4) {
                        idleButtons
                        if let discarded = controller.discarded {
                            Spacer(minLength: Space.s4)
                            discardedNotice(discarded)
                        }
                    }
                    VStack(alignment: .leading, spacing: Space.s3) {
                        HStack(spacing: Space.s4) { idleButtons }
                        if let discarded = controller.discarded {
                            discardedNotice(discarded)
                        }
                    }
                }
                // Pressed now, the shortcut would only fail.
                if screenGranted {
                    conversationShortcutHint(verb: "in any app")
                } else {
                    RelaunchOffer()
                }
            }
        case .recording:
            actionRow(verb: "to stop and transcribe") {
                Button {
                    Task { await controller.stop() }
                } label: {
                    Label("Stop & Transcribe", systemImage: "stop.fill")
                }
                .buttonTier(.primary)

                Button {
                    Task { await controller.stopAndSave() }
                } label: {
                    Label("Stop & Save", systemImage: "square.and.arrow.down")
                }
                .buttonTier(.secondary)
                .help("Stop and keep the recording without transcribing it. Transcribe it later from this list or from History.")

                // Apart from the two that keep the recording: this one
                // throws it away.
                Spacer(minLength: Space.s4)

                Button("Discard", role: .destructive) {
                    let length = controller.elapsed
                    if ConversationDiscardPolicy.needsConfirmation(recordedSeconds: length) {
                        discardLength = length
                        confirmingDiscard = true
                    } else {
                        Task { await controller.discard() }
                    }
                }
                .buttonTier(.destructive)
                .help("Stop and throw this recording away. You can undo for \(Int(ConversationDiscardPolicy.undoSeconds)) seconds.")
            }
        case .saving, .importing:
            EmptyView()
        }
    }

    @ViewBuilder
    private var idleButtons: some View {
        if screenGranted {
            Button {
                Task { await controller.startFromPane() }
            } label: {
                Label("Start Conversation", systemImage: "record.circle")
            }
            .buttonTier(.primary)
            .help(startRecordingHelp)
        } else {
            Button(PermissionCopy.openSettingsShortButton) {
                ScreenCapturePermission.request()
                ScreenCapturePermission.openSystemSettings()
            }
            .buttonTier(.primary)
            .help("Allow Screen Recording for VoiceToText in System Settings")
        }

        Button {
            MediaFileImport.chooseAndImport()
        } label: {
            Label("Transcribe File…", systemImage: "waveform.badge.plus")
        }
        .buttonTier(.secondary)
        .help("Transcribe an audio or video file already on this Mac. You can also drop one on this pane.")
    }

    /// Where Discard was, once it has been pressed: Undo, its ring draining
    /// the window the audio is kept for. Undo files the recording in History
    /// untranscribed, as Stop & Save would. The pointer on it holds the
    /// window, as it holds the toast's.
    private func discardedNotice(_ discarded: MeetingController.DiscardedRecording) -> some View {
        HStack(spacing: Space.s4) {
            Text("Discarded")
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
            UndoButton(countdown: discarded.countdown, takesCommandZ: discardTakesCommandZ) {
                Task { await controller.undoDiscard() }
            }
            .help("Bring the \(discarded.duration.formattedClock) recording back and save it to History without a transcript (⌘Z)")
            .accessibilityLabel("Undo discard")
            .accessibilityHint("Saves the \(discarded.duration.formattedClock) recording to History without a transcript")
        }
        .fixedSize()
        .undoNotice(countdown: discarded.countdown, announcing: "Conversation discarded")
        .transition(.opacity)
    }

    /// The buttons, and under them the shortcut as one caption line.
    private func actionRow<Buttons: View>(
        verb: String,
        @ViewBuilder buttons: () -> Buttons
    ) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s4) { buttons() }
            conversationShortcutHint(verb: verb)
        }
    }

    private func sessionError(_ message: String, isInHistory: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(Typo.caption)
                .foregroundStyle(Palette.signalWarn)
                .accessibilityHidden(true)
            Text(message)
                .typo(.caption)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if isInHistory {
                Button("Show in History") { WindowOpener.shared.showMain(section: .history) }
                    .buttonStyle(TextLinkButtonStyle(font: Typo.captionMedium))
                    .fixedSize()
            }
            Button("Dismiss", action: onDismiss)
                .buttonTier(.secondary)
                .controlSize(.small)
                .fixedSize()
        }
    }

    /// The shortcut, printed as keycaps. Background recording is meant to be
    /// started and left alone, so the key that does it from another app sits
    /// next to the button that does it here — and when there isn't one, the
    /// way to set it.
    @ViewBuilder
    private func conversationShortcutHint(verb: String) -> some View {
        if let binding = hotkeyStore.meetingBinding {
            HStack(spacing: Space.s2) {
                Text("Or press")
                Keycap(keys: binding.displayKeys, size: .small)
                Text("\(verb).")
            }
            .typo(.caption)
            .foregroundStyle(Palette.inkMuted)
            .fixedSize()
        } else if !isRecording {
            Button("Set a Shortcut…") {
                SettingsRouter.shared.pendingSection = .hotkey
            }
            .buttonStyle(TextLinkButtonStyle(font: Typo.caption))
            .help("Set a shortcut to start a conversation from any app")
            .fixedSize()
        }
    }

    private var startRecordingHelp: String {
        let base = recordsScreen
            ? "Record a conversation — \(filmed), your mic and everything you hear"
            : "Record a conversation — your mic plus everything you hear"
        guard let binding = hotkeyStore.meetingBinding else { return base }
        return "\(base) (\(Keycap.spokenName(for: binding.displayKeys)) from any app)"
    }

    // MARK: - Drag-and-drop import

    /// Minimal drop affordance shown while a file hovers the pane: a
    /// material-dimmed, dashed border with an icon and two lines of copy.
    /// Non-interactive so it can never swallow the drag itself.
    ///
    /// Two variants. Accent + "Drop to transcribe" when we can take the file;
    /// muted + a reason when we can't, because a drag that hovers a busy pane
    /// used to get no overlay at all and then bounce back with no explanation.
    @ViewBuilder
    private var dropOverlay: some View {
        if isDropActive {
            dropPlate(
                icon: "waveform.badge.plus",
                title: "Drop to transcribe",
                detail: "Audio or video file",
                tint: Palette.accent
            )
        } else if isDropBlocked {
            dropPlate(
                icon: "hourglass",
                title: "Busy right now",
                detail: busyDropDetail,
                tint: Palette.inkMuted
            )
        }
    }

    private func dropPlate(
        icon: String,
        title: String,
        detail: String,
        tint: Color
    ) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.plate, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: Radius.plate, style: .continuous)
                .strokeBorder(tint, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            VStack(spacing: Space.s5) {
                Image(systemName: icon)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(tint)
                VStack(spacing: Space.s2) {
                    Text(title)
                        .typo(.title)
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(Space.s7)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    /// Why a hovering file can't be taken right now — the pane's current job.
    private var busyDropDetail: String {
        switch controller.state {
        case .recording: return "Stop the current recording first"
        case .saving: return "Wait for the recording to be saved"
        case .importing: return "A file is already being transcribed"
        case .idle, .error: return "Try again in a moment"
        }
    }

    /// Hands the dropped file to the controller. Two provider shapes arrive
    /// here, and the drop has to survive both:
    ///
    ///   • A `public.file-url` provider — what a Finder drag yields when the
    ///     drop registers `.fileURL` alone. `loadObject(ofClass: URL.self)`
    ///     returns the original path.
    ///   • A content-type-only provider (`public.aiff-audio`, `public.mpeg-4`…).
    ///     Because the drop also registers the media types, macOS 26+ keeps
    ///     only the most specific matching representation and drops the file
    ///     URL, so `canLoadObject(ofClass: URL.self)` is false. That was the
    ///     whole bug: a URL-only filter found no provider and returned false —
    ///     overlay, accepted drag, then nothing. `loadItem` for that type still
    ///     yields the original file URL for a Finder drag, and raw data for an
    ///     app that drags content rather than a file, which is staged in a
    ///     temp file for the import.
    ///
    /// Every rejection that isn't self-evident says why. Busy is the one silent
    /// case — the drag visibly bounces, and `rejectImport` deliberately won't
    /// disturb a recording in flight.
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !controller.isRecorderBusy else { return false }
        guard let provider = providers.first else { return false }
        guard providers.count == 1 else {
            controller.rejectImport("Drop one audio or video file at a time.")
            return false
        }
        // Captured up front: the completion closures below are @Sendable and
        // must not hold the provider itself.
        let suggestedName = provider.suggestedName
        let name = suggestedName ?? "That file"

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                Task { @MainActor in
                    guard let url else {
                        MeetingController.shared.rejectImport("Couldn't read “\(name)”.")
                        return
                    }
                    await Self.importDropped(url: url, stagedCopy: false)
                }
            }
            return true
        }

        guard let typeID = provider.registeredTypeIdentifiers.first(where: MediaFileImport.isMediaType) else {
            controller.rejectImport("“\(name)” isn't an audio or video file.")
            return false
        }
        provider.loadItem(forTypeIdentifier: typeID) { item, _ in
            let url = (item as? NSURL).map { $0 as URL }
            let data = (item as? NSData).map { Data(referencing: $0) }
            Task { @MainActor in
                if let url {
                    await Self.importDropped(url: url, stagedCopy: false)
                } else if let data, let staged = Self.stage(data, typeID: typeID, name: suggestedName) {
                    await Self.importDropped(url: staged, stagedCopy: true)
                } else {
                    MeetingController.shared.rejectImport("Couldn't read “\(name)”.")
                }
            }
        }
        return true
    }

    /// Revalidates on the main actor — state may have changed since the drop
    /// landed — then runs the import. A staged temp copy is removed afterwards,
    /// with the folder it was staged in.
    private static func importDropped(url: URL, stagedCopy: Bool) async {
        defer { if stagedCopy { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) } }
        let controller = MeetingController.shared
        guard !controller.isRecorderBusy else { return }
        guard MediaFileImport.isSupportedMedia(url) else {
            controller.rejectImport("“\(url.lastPathComponent)” isn't an audio or video file.")
            return
        }
        await controller.importMedia(url: url)
    }

    /// Writes dragged content that arrived as bytes to a temp file the extractor
    /// can open, in a folder of its own: the file keeps the name the drag gave
    /// it, as History goes on to show it, with the type's extension if it
    /// lacks one AVFoundation can sniff.
    private static func stage(_ data: Data, typeID: String, name: String?) -> URL? {
        var fileName = name.flatMap(ImportedFileName.sanitized) ?? "Dropped file"
        let hasMediaExtension = UTType(filenameExtension: (fileName as NSString).pathExtension).map(MediaFileImport.isMedia) ?? false
        if !hasMediaExtension {
            fileName += ".\(UTType(typeID)?.preferredFilenameExtension ?? "bin")"
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("VoiceToText-drop-\(UUID().uuidString)", isDirectory: true)
        let url = folder.appendingPathComponent(fileName)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
    }

    private static let removingSilenceDetail = "Cutting the stretches with no speech out of the recording."

    // MARK: - Transcript in the background

    /// The conversation turning into text in History, on a line of its own so
    /// the recorder above it stays free, or the one that couldn't.
    @ViewBuilder
    private var transcriptProgress: some View {
        if let job = transcripts.queue.active, let phase = transcripts.queue.phase(of: job.id),
           let entry = store.entry(job.id), entry.source == .meeting {
            Plate {
                HStack(spacing: Space.s4) {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text("Transcribing \(entry.sourceFileName.map { "“\($0)”" } ?? RecordingRow.durationLabel(entry.durationSeconds))")
                            .typo(.body)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(transcriptDetail(phase))
                            .typo(.caption)
                            .foregroundStyle(Palette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: Space.s4)
                    Button("Stop Transcribing") { transcripts.stop(job.id) }
                        .buttonTier(.secondary)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(phase == .stopping)
                        .help("Stop and keep the recording. You can transcribe it later from this list or from History.")
                }
            }
            .transition(.opacity)
        }
        if let failed = transcripts.failedConversation {
            Plate {
                sessionError(failed.message, isInHistory: true) { transcripts.dismissFailedConversation() }
            }
            .transition(.opacity)
        }
    }

    private func transcriptDetail(_ phase: TranscriptQueue.Phase) -> String {
        guard phase != .stopping else { return TranscriptQueue.title(for: phase) }
        let now = transcripts.downloadingModelID != nil
            ? "Downloading the model first."
            : transcripts.progress.detail ?? "You can close this window. The transcript will be in History."
        return [now, transcripts.queue.waitingNote].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Importing an uploaded file

    @ViewBuilder
    private var importingCard: some View {
        Plate {
            HStack(spacing: Space.s6) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(importTitle)
                        .typo(.headline)
                        .foregroundStyle(Palette.ink)
                    // Name the subject. A long extraction used to say only
                    // "Reading the audio from your file" — true of any file, so
                    // it never confirmed the right one was picked up.
                    if let name = controller.importingFileName {
                        Text(name)
                            .typo(.mono)
                            .foregroundStyle(Palette.inkMuted)
                            .lineLimit(1)
                            // Middle truncation keeps the extension visible, so
                            // a clipped name still says what kind of file it is.
                            .truncationMode(.middle)
                            .help(name)
                    }
                    Text(importDetail)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkFaint)
                    if case .extracting(let fraction) = controller.importStage {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .frame(maxWidth: 280)
                            .padding(.top, Space.s1)
                    }
                }
                Spacer()
                importTrailingLabel
                Button("Cancel") { controller.cancelImport() }
                    .buttonTier(.secondary)
                    .fixedSize()
                    .disabled(controller.importStage == .stopping)
                    .help("Stop and drop this file. Nothing is saved to History.")
                    .accessibilityLabel("Cancel this file")
            }
        }
    }

    private var importTitle: String {
        switch controller.importStage {
        case .stopping: return TranscriptQueue.title(for: .stopping)
        case .waiting: return TranscriptQueue.title(for: .waiting)
        case .extracting: return "Extracting audio…"
        // "Transcribing 1 h 12 min".
        case .transcribing: return controller.isRemovingSilence
            ? "Removing silence…"
            : "Transcribing \(RecordingRow.durationLabel(controller.importingSeconds))"
        }
    }

    private var importDetail: String {
        switch controller.importStage {
        case .stopping: return "Nothing from this file will be saved."
        case .waiting: return "Starts when the transcript before it is done."
        case .extracting: return "Reading the audio from your file."
        case .transcribing: return controller.isRemovingSilence
            ? Self.removingSilenceDetail
            : controller.progress.detail ?? "Turning the recording into text."
        }
    }

    @ViewBuilder
    private var importTrailingLabel: some View {
        if case .extracting(let fraction) = controller.importStage {
            Text("\(Int((fraction * 100).rounded()))%")
                .typo(.mono)
                .foregroundStyle(Palette.inkFaint)
                .contentTransition(.numericText())
        }
    }

    /// Where the recording went, in as many lines as the window needs.
    private func savedBanner(_ notice: ConversationSavedNotice) -> some View {
        HStack(alignment: .center, spacing: Space.s4) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                Image(systemName: StatusLevel.ready.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StatusLevel.ready.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(notice.title)
                        .foregroundStyle(Palette.ink)
                    if let detail = notice.detail {
                        Text(detail)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                .typo(.caption)
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            IconButton("xmark", label: "Dismiss") { controller.dismissSavedNotice() }
        }
        .padding(.horizontal, FormMetrics.rowHorizontalPadding)
        .transition(.opacity)
    }
}

/// The state dot of the session card and the sidebar's recorder. Live: softly pulsing `signalLive`, the
/// standard "recording now" affordance. At rest: still, in `inkFaint`. One
/// view for both so the swap animates in place with the rest of the card.
/// Under Reduce Motion the live dot holds at 0.85 opacity instead of looping.
struct SessionDot: View {
    let isLive: Bool
    var restingTone: AppStatus.Tone = .ready
    @State private var on = false
    @Environment(\.motion) private var motion

    var body: some View {
        Group {
            if isLive {
                Circle()
                    .fill(Palette.signalLive)
                    .frame(width: 10, height: 10)
                    .opacity(liveOpacity)
            } else {
                StatusDot(restingTone, size: 10)
            }
        }
        .onAppear { syncPulse() }
        .onChange(of: isLive) { _, _ in syncPulse() }
    }

    private var liveOpacity: Double {
        guard isLive else { return 1 }
        guard motion.repeatsAllowed else { return 0.85 }
        return on ? 1.0 : 0.35
    }

    /// Starts the pulse when the dot goes live and parks it when it doesn't.
    /// `on` has to return to false without animation so the next live flip
    /// has a state change to animate — `repeatForever` on a no-op is no pulse.
    private func syncPulse() {
        if isLive && motion.repeatsAllowed {
            withAnimation(.smooth(duration: 0.9).repeatForever(autoreverses: true)) {
                on = true
            }
        } else {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { on = false }
        }
    }
}
