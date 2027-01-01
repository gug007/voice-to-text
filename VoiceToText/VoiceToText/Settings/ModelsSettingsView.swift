import SwiftUI

// MARK: - The Models pane
//
// "In Use" assigns models: one picker each for dictation, conversations and the
// second shortcut. Below it the catalog, one table-like group per provider
// ("On this Mac", "OpenAI", "ElevenLabs", "Groq") with aligned columns for
// accuracy, speed, size or price and languages. A cloud provider's group starts
// with its API key (`CloudProviderRow`). Rows show which roles they
// fill; clicking one opens its details, and its ⋯ menu assigns, downloads or
// deletes.

struct ModelsPane: View {
    @Bindable var registry: ModelRegistry
    @Environment(\.motion) private var motion
    @State private var scope: ModelScope = .all
    @State private var sort: ModelSort = .quality
    @Bindable private var credit = CloudCreditStatus.shared
    /// A key just removed, held for its Undo toast and no longer.
    @State private var pendingUndo: PendingUndo?

    enum ModelScope: String, CaseIterable, Identifiable {
        case all, local, cloud
        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "All Models"
            case .local: return "On this Mac"
            case .cloud: return "Cloud"
            }
        }

        /// The groups this scope shows, in reading order. Empty ones are dropped.
        var groups: [ModelGroup] {
            switch self {
            case .all: return [.local, .openAI, .elevenLabs, .groq]
            case .local: return [.local]
            case .cloud: return [.openAI, .elevenLabs, .groq]
            }
        }
    }

    enum ModelSort: String, CaseIterable, Identifiable {
        case featured, quality, speed, name
        var id: String { rawValue }

        var title: String {
            switch self {
            case .featured: return "Featured"
            case .quality: return "Accuracy"
            case .speed: return "Speed"
            case .name: return "Name"
            }
        }
    }

    /// Sorting runs within a group, never across groups.
    private func models(in group: ModelGroup) -> [ModelDescriptor] {
        sorted(ModelCatalog.all.filter { model in
            group.contains(model) && (model.isOffered || !ModelRole.roles(of: model, registry: registry).isEmpty)
        })
    }

    private var visibleGroups: [ModelGroup] {
        scope.groups.filter { !models(in: $0).isEmpty }
    }

    /// `sorted(by:)` is stable, so ties keep their curated catalog order.
    private func sorted(_ models: [ModelDescriptor]) -> [ModelDescriptor] {
        switch sort {
        case .featured:
            return models
        case .quality:
            return models.sorted { ($0.quality ?? -1) > ($1.quality ?? -1) }
        case .speed:
            return models.sorted { $0.speed > $1.speed }
        case .name:
            return models.sorted {
                $0.sectionedDisplayName.localizedCaseInsensitiveCompare($1.sectionedDisplayName)
                    == .orderedAscending
            }
        }
    }

    var body: some View {
        PaneScaffold {
            PaneHeader(subtitle: "Choose the model that turns your speech into text.")

            ClosedModelsBanner(registry: registry)
            SwitchedFromCloudBanner(registry: registry, credit: credit)

            InUseGroup(registry: registry)

            ForEach(visibleGroups) { group in
                ModelGroupSection(
                    group: group,
                    models: models(in: group),
                    registry: registry,
                    accuracyLegend: group == visibleGroups.first
                        ? ModelFacts.accuracyLegend(for: visibleGroups.flatMap(models(in:)))
                        : nil,
                    onKeyRemoved: { pendingUndo = $0 }
                )
                #if arch(x86_64)
                if group == .local {
                    IntelGPUCard()
                }
                #endif
            }
        }
        .animation(motion.select, value: registry.activeModelId)
        .animation(motion.layout, value: registry.closedModelNotice)
        .animation(motion.layout, value: credit.switchedFromModelId)
        .animation(motion.layout, value: scope)
        .animation(motion.layout, value: sort)
        .toolbar { toolbarContent }
        .overlay { UndoRemovalBar(pending: $pendingUndo) }
        // A visit to a provider's key shows it whatever the Show menu says.
        .settingsDisclosure(SettingsIndex.Disclosure.cloudModels, isExpanded: Binding(
            get: { scope != .local },
            set: { if $0 { scope = .all } }
        ))
        .onAppear {
            registry.moveOffClosedModels()
            registry.refreshInstalledState()
        }
    }

    // MARK: - Toolbar

    /// Two native pop-ups, like History's filter, so they stay in reach while
    /// the list scrolls.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Picker("Show", selection: $scope) {
                ForEach(ModelScope.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Show all models, only models on this Mac, or only cloud models")
        }

        ToolbarItem(placement: .primaryAction) {
            Picker("Sort", selection: $sort) {
                ForEach(ModelSort.allCases) { option in
                    Text("Sort by \(option.title)").tag(option)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Sort the models in each group")
        }
    }
}

// MARK: - Groups

/// The provider groups. One value owns the title and the privacy sentence, so
/// every place that lists models by provider agrees on both.
enum ModelGroup: String, Identifiable {
    case local, openAI, elevenLabs, groq

    var id: String { rawValue }

    var provider: CloudProvider? {
        switch self {
        case .local: return nil
        case .openAI: return .openAI
        case .elevenLabs: return .elevenLabs
        case .groq: return .groq
        }
    }

    var title: String {
        switch self {
        case .local: return "On this Mac"
        case .openAI: return "OpenAI"
        case .elevenLabs: return "ElevenLabs"
        case .groq: return "Groq"
        }
    }

    /// Where the audio goes and who bills it, and for OpenAI what else its key
    /// is used for.
    var subtitle: String {
        switch self {
        case .local:
            return "Audio never leaves this Mac. Free to run."
        case .openAI:
            return "Audio is sent to OpenAI and billed to your API key. AI actions, summaries and Ask History use the same key and send text. The key stays on this Mac."
        case .elevenLabs:
            return "Audio is sent to ElevenLabs and billed to your API key. The key stays on this Mac."
        case .groq:
            return "Audio is sent to Groq and billed to your API key. The key stays on this Mac."
        }
    }

    /// A model belongs to the group whose provider it names, and to `.local`
    /// when it names none.
    func contains(_ model: ModelDescriptor) -> Bool {
        model.backend.cloudProvider == provider
    }

    /// `models` split by group in reading order, keeping catalog order within a
    /// group and dropping empty ones.
    static func sections(of models: [ModelDescriptor]) -> [(group: ModelGroup, models: [ModelDescriptor])] {
        [ModelGroup.local, .openAI, .elevenLabs, .groq].compactMap { group in
            let members = models.filter(group.contains)
            return members.isEmpty ? nil : (group, members)
        }
    }

    static func group(for model: ModelDescriptor) -> ModelGroup {
        guard let provider = model.backend.cloudProvider else { return .local }
        switch provider {
        case .openAI: return .openAI
        case .elevenLabs: return .elevenLabs
        case .groq: return .groq
        }
    }
}

/// One provider as a small table: a column-title row, the models, and the
/// privacy sentence as the footer. "On this Mac" has a header with its disk use;
/// a cloud provider's key row, first on the plate, names the group instead.
private struct ModelGroupSection: View {
    let group: ModelGroup
    let models: [ModelDescriptor]
    @Bindable var registry: ModelRegistry
    /// The first group on screen carries the one-line accuracy legend, for
    /// every model in the list.
    let accuracyLegend: String?
    let onKeyRemoved: (PendingUndo) -> Void
    @State private var width: CGFloat = 640

    /// Below this the languages column is dropped so names keep room.
    private var isCompact: Bool { width < 560 }

    private var footer: String {
        accuracyLegend.map { "\(group.subtitle) \($0)" } ?? group.subtitle
    }

    var body: some View {
        Group {
            if let provider = group.provider {
                SettingsGroup(footer: footer) {
                    CloudProviderRow(provider: provider, onRemoved: onKeyRemoved)
                    table
                }
            } else {
                SettingsGroup(group.title, footer: footer) {
                    table
                } accessory: {
                    diskUsage
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder
    private var table: some View {
        StatColumnTitles(
            costTitle: group.provider == nil ? "Size" : "Price",
            accuracyHelp: ModelFacts.accuracyLegend(for: models),
            isCompact: isCompact
        )
        ForEach(models) { model in
            ModelRow(
                model: model,
                registry: registry,
                isCompact: isCompact,
                onAddKey: {
                    if let provider = group.provider { SettingsReveal.shared.revealKey(of: provider) }
                }
            )
        }
    }

    @ViewBuilder
    private var diskUsage: some View {
        if registry.totalDiskUsageBytes > 0 {
            Text("\(registry.totalDiskUsageBytes.formattedDiskSize) on disk")
                .typo(.caption)
                .monospacedDigit()
                .foregroundStyle(Palette.inkMuted)
                .fixedSize()
        }
    }
}

// MARK: - Columns

/// The fixed column widths every row and title row share, so values line up
/// down a group. Numbers align on their trailing edge.
private enum StatColumn {
    static let accuracy: CGFloat = 56
    static let speed: CGFloat = 64
    static let cost: CGFloat = 64
    static let languages: CGFloat = 60
    /// "✓ Installed" or the Download button, just before ⋯.
    static let status: CGFloat = 84
    static let spacing: CGFloat = Space.s5
    /// Trailing padding that puts the ⋯ glyph, not its 28pt hit area, on the
    /// group's trailing edge.
    static let trailingPadding = FormMetrics.rowHorizontalPadding - (FormMetrics.iconButton - 14) / 2
}

/// The stat cells, laid out on the shared column widths. Compact (a narrow
/// window) keeps accuracy and size or price.
private struct StatCells: View {
    let accuracy: String
    let speed: String
    let cost: String
    let languages: String
    var languagesHelp: String?
    let isCompact: Bool
    var style: Typo.Style = .body
    var color: Color = Palette.inkMuted

    var body: some View {
        HStack(spacing: StatColumn.spacing) {
            cell(accuracy, width: StatColumn.accuracy, alignment: .trailing)
            if !isCompact {
                cell(speed, width: StatColumn.speed, alignment: .leading)
            }
            cell(cost, width: StatColumn.cost, alignment: .trailing)
            if !isCompact {
                cell(languages, width: StatColumn.languages, alignment: .trailing)
                    .help(languagesHelp ?? "")
            }
        }
    }

    private func cell(_ text: String, width: CGFloat, alignment: Alignment) -> some View {
        Text(text)
            .typo(style)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(width: width, alignment: alignment)
    }
}

/// The column titles under a group header, as the plate's first row.
private struct StatColumnTitles: View {
    let costTitle: String
    let accuracyHelp: String
    let isCompact: Bool

    var body: some View {
        HStack(spacing: Space.s5) {
            Text("Model")
                .frame(maxWidth: .infinity, alignment: .leading)
            StatCells(
                accuracy: "Accuracy",
                speed: "Speed",
                cost: costTitle,
                languages: "Languages",
                isCompact: isCompact,
                style: .caption,
                color: Palette.inkMuted
            )
            .help(accuracyHelp)
            Color.clear.frame(width: StatColumn.status, height: 1)
            Color.clear.frame(width: FormMetrics.iconButton, height: 1)
        }
        .typo(.caption)
        .foregroundStyle(Palette.inkMuted)
        .padding(.leading, FormMetrics.rowHorizontalPadding)
        .padding(.trailing, StatColumn.trailingPadding)
        .padding(.vertical, Space.s3)
        .accessibilityHidden(true)
    }
}

// MARK: - Availability

/// Whether a model can run right now, and if not, what it needs. The rows, the
/// In Use pickers, the details footer and first-run setup's checklist
/// (`FirstRunSetupView`) all read this.
enum ModelAvailability: Equatable {
    case ready
    case needsKey(CloudProvider)
    case outOfCredit
    case notDownloaded
    case downloading(Double)
    /// Just downloaded, and being loaded or compiled for the first time: the
    /// end of getting it. Not usable yet, and Cancel still stops it.
    case firstLoad
    /// Installed, and being loaded into memory or compiled: usable, not a download.
    case loading
    case failed

    static func of(_ model: ModelDescriptor, registry: ModelRegistry) -> ModelAvailability {
        if let provider = model.backend.cloudProvider {
            // A cloud model's readiness is its key (and the provider's
            // balance); the registry marks it `.preparing` before every take.
            guard provider.hasAPIKey else { return .needsKey(provider) }
            return CloudCreditStatus.shared.isOutOfCredit(provider) ? .outOfCredit : .ready
        }
        // A preparation that began as a download stays one — progress and
        // Cancel — through its first compile, even once its files are on disk.
        if case .preparing(let fraction, let message) = registry.readiness(for: model.id),
           registry.canCancelDownload(id: model.id) {
            return getting(fraction, message)
        }
        if ModelSwitchPolicy.isLoading(model, registry: registry) { return .loading }
        switch registry.readiness(for: model.id) {
        case .installed: return .ready
        case .notInstalled:
            return registry.downloadedLocalModelIDs.contains(model.id) ? .ready : .notDownloaded
        case .preparing(let fraction, let message): return getting(fraction, message)
        case .failed: return .failed
        }
    }

    /// The engines stay near 95% for as long as a model loads or compiles: as a
    /// download it would look stuck.
    private static func getting(_ fraction: Double, _ message: String) -> ModelAvailability {
        switch DictationRescue.modelWait(message: message, wasOnDisk: false) {
        case .downloading: return .downloading(fraction)
        case .loading: return .firstLoad
        }
    }

    /// The problem, in the words a caption uses; nil when there is none for
    /// the user to solve. A model on its way is `progress`.
    var problem: String? {
        switch self {
        case .ready, .loading, .downloading, .firstLoad: return nil
        case .needsKey(let provider): return "No \(provider.displayName) API key"
        case .outOfCredit: return FailureCardCopy.outOfCreditLabel
        case .notDownloaded: return "Not downloaded"
        case .failed: return "Download failed"
        }
    }

    /// "Downloading, 25%" while a download runs, then "Loading…".
    var progress: String? {
        switch self {
        case .downloading(let fraction): return DownloadProgressCopy.text(fraction: fraction)
        case .firstLoad: return DownloadProgressCopy.loading
        case .ready, .needsKey, .outOfCredit, .notDownloaded, .loading, .failed: return nil
        }
    }
}

/// The roles a model fills right now, in the order the In Use group lists them.
private enum ModelRole: String, CaseIterable, Identifiable {
    case dictation = "Dictation"
    case conversations = "Conversations"
    case secondShortcut = "Second shortcut"
    var id: String { rawValue }

    static func roles(of model: ModelDescriptor, registry: ModelRegistry) -> [ModelRole] {
        var roles: [ModelRole] = []
        if registry.activeModelId == model.id { roles.append(.dictation) }
        if registry.conversationModel?.id == model.id { roles.append(.conversations) }
        let hotkeys = HotkeyStore.shared
        if hotkeys.secondBinding != nil, hotkeys.secondModelId == model.id { roles.append(.secondShortcut) }
        return roles
    }
}

// MARK: - Switched-from banner

/// "Switched from GPT Transcribe when OpenAI ran out of credit." [Switch Back]
///
/// Shown only while a failure card's "Use for Dictation" switch still stands:
/// every pick in this pane goes through `ModelRegistry.setActive`, which
/// forgets it, and the active model must still be a local one.
private struct SwitchedFromCloudBanner: View {
    @Bindable var registry: ModelRegistry
    @Bindable var credit: CloudCreditStatus

    var body: some View {
        if let cloudModel {
            StatusPlate([
                StatusItem(
                    id: "switchedFromCloud",
                    level: .warning,
                    title: FailureCardCopy.switchedBanner(
                        cloudModelName: cloudModel.model.sectionedDisplayName,
                        provider: cloudModel.provider.displayName
                    ),
                    actionTitle: cloudModel.target.id == cloudModel.model.id
                        ? FailureCardCopy.switchBackTitle
                        : ClosingModelCopy.switchTitle(to: cloudModel.target, from: cloudModel.model),
                    action: { registry.setActive(cloudModel.target.id) }
                ),
            ])
        }
    }

    /// `target` is the model itself, or its replacement once it is closed.
    private var cloudModel: (model: ModelDescriptor, target: ModelDescriptor, provider: CloudProvider)? {
        guard let cloudId = credit.switchedFromModelId,
              let model = ModelCatalog.model(for: cloudId),
              let target = ModelCatalog.openModel(for: cloudId),
              let provider = model.backend.cloudProvider,
              let active = registry.activeModel,
              !active.isCloud
        else { return nil }
        return (model, target, provider)
    }
}

// MARK: - In Use

/// Where models get assigned: one picker per way of transcribing, the same
/// dropdown General and Conversations use. Each lists the models that can run
/// now, grouped by source; the caption says what's missing, or which model
/// "Same as dictation" comes down to.
private struct InUseGroup: View {
    @Bindable var registry: ModelRegistry
    @Bindable private var hotkeys = HotkeyStore.shared

    var body: some View {
        SettingsGroup("In Use") {
            if let model = registry.activeModel {
                InUseRow(
                    title: "Dictation",
                    model: model,
                    registry: registry,
                    role: .dictation,
                    canSwitch: ModelSwitchPolicy.canChangeDictationModel
                ) {
                    MinimalDropdown(
                        selection: Binding(
                            get: { registry.activeModelId },
                            set: { registry.setActive($0) }
                        ),
                        sections: DropdownSection<String>.models(models(including: model.id), value: { $0.id }),
                        title: "Dictation model",
                        tooltip: ModelSwitchPolicy.canChangeDictationModel
                            ? "Choose the dictation model" : "Finish the current dictation first"
                    )
                    .disabled(!ModelSwitchPolicy.canChangeDictationModel)
                }
            }

            if let model = registry.conversationModel {
                InUseRow(
                    title: "Conversations",
                    lead: followsDictation ? followCaption(for: model) : nil,
                    model: model,
                    registry: registry,
                    role: .conversations,
                    followsDictation: followsDictation,
                    canSwitch: !conversationModelIsHeld
                ) {
                    MinimalDropdown(
                        selection: Binding(
                            get: { followsDictation ? nil : registry.conversationModelId },
                            set: { registry.setConversationModel($0) }
                        ),
                        sections: conversationSections(current: model),
                        title: "Conversation model",
                        tooltip: conversationModelIsHeld
                            ? "Finish the current conversation first" : "Choose the conversation model"
                    )
                    // A recording reads this model when it stops, so it can
                    // change until then. An import reads it at the start, and
                    // holds it still until it's done, as saving one does.
                    .disabled(conversationModelIsHeld)
                }
            }

            if let binding = hotkeys.secondBinding {
                // A stored id that is unset or gone from the catalog shows
                // "Choose a model" (as the Shortcut pane does), never a
                // default the shortcut wouldn't actually use.
                let model = hotkeys.secondModelId.flatMap { ModelCatalog.model(for: $0) }
                InUseRow(
                    title: "Second shortcut",
                    keys: binding.displayKeys,
                    model: model,
                    registry: registry,
                    role: .secondShortcut
                ) {
                    MinimalDropdown(
                        selection: Binding(
                            get: { model?.id },
                            set: { hotkeys.updateSecondModel(to: $0) }
                        ),
                        sections: DropdownSection<String?>.models(models(including: model?.id), value: { Optional($0.id) }),
                        placeholder: "Choose a model",
                        title: "Second shortcut model",
                        tooltip: "Choose the second shortcut's model"
                    )
                }
            }
        }
    }

    private var followsDictation: Bool {
        registry.conversationModelId.flatMap { ModelCatalog.model(for: $0) } == nil
    }

    private var conversationModelIsHeld: Bool { MeetingController.shared.holdsConversationModel }

    /// Models that can run now and aren't closing, plus `currentId` so the
    /// selection always has an item.
    private func models(including currentId: String?, excludingLive: Bool = false) -> [ModelDescriptor] {
        ModelCatalog.choices(keeping: currentId).filter {
            ($0.id == currentId || ModelSwitchPolicy.isUsable($0, registry: registry))
                && !(excludingLive && $0.isRealtime)
        }
    }

    /// "Same as dictation" first (naming the model it resolves to), then the
    /// models that can transcribe a recording — live ones can't.
    private func conversationSections(current: ModelDescriptor) -> [DropdownSection<String?>] {
        let follow = DropdownSection<String?>(items: [
            DropdownItem(
                value: nil,
                title: "Same as dictation",
                detail: followsDictation ? current.nameWithSource : registry.dictationModelForConversations?.model.nameWithSource
            ),
        ])
        let explicit = followsDictation ? nil : registry.conversationModelId
        return [follow] + DropdownSection<String?>.models(models(including: explicit, excludingLive: true), value: { Optional($0.id) })
    }

    /// The model "Same as dictation" comes down to, and why it isn't the
    /// dictation model when that one is live.
    private func followCaption(for model: ModelDescriptor) -> String {
        ConversationModelResolver.followCaption(
            modelName: model.sectionedDisplayName,
            standsInForLive: registry.activeModel?.isRealtime == true && model.id != registry.activeModelId
        )
    }
}

/// "Dictation" over "Audio is sent to OpenAI.", with the picker (and a fix
/// button when the model can't run) on the right.
private struct InUseRow<Control: View>: View {
    let title: String
    var keys: [String]?
    var lead: String?
    /// Nil when the role has no model yet (the picker says "Choose a model").
    let model: ModelDescriptor?
    let registry: ModelRegistry
    /// The pick a closing model's switch buttons change.
    let role: ModelPicks.Role
    /// No pick of its own: dictation's row has the buttons, but for the one
    /// that keeps speaker labels.
    var followsDictation: Bool
    var canSwitch: Bool
    @ViewBuilder var picker: Control

    init(
        title: String,
        keys: [String]? = nil,
        lead: String? = nil,
        model: ModelDescriptor?,
        registry: ModelRegistry,
        role: ModelPicks.Role,
        followsDictation: Bool = false,
        canSwitch: Bool = true,
        @ViewBuilder picker: () -> Control
    ) {
        self.title = title
        self.keys = keys
        self.lead = lead
        self.model = model
        self.registry = registry
        self.role = role
        self.followsDictation = followsDictation
        self.canSwitch = canSwitch
        self.picker = picker()
    }

    private var availability: ModelAvailability {
        model.map { .of($0, registry: registry) } ?? .ready
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .center, spacing: Space.s5) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    HStack(spacing: Space.s4) {
                        Text(title)
                            .typo(.body)
                            .foregroundStyle(Palette.ink)
                        if let keys {
                            Keycap(keys: keys, size: .small)
                        }
                    }
                    caption
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                fix
                picker
            }
            closing
        }
        .settingsRowPadding()
        .accessibilityElement(children: .contain)
        .settingsAnchor(SettingsIndex.Anchor.inUse(title))
    }

    /// Only what the picker doesn't already say: the problem, how far a
    /// download is, or which model it is that follows dictation.
    @ViewBuilder
    private var caption: some View {
        if let problem = availability.problem {
            StatusLabel(level: availability == .failed ? .error : .warning, text: problem)
        } else if let progress = availability.progress {
            Text(progress)
                .typo(.caption)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(Palette.inkMuted)
        } else if let lead {
            Text(lead)
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
        }
    }

    /// Nothing without a key: the model isn't running anyway.
    @ViewBuilder
    private var closing: some View {
        if let model, let retirement = model.retirement, model.backend.cloudProvider?.hasAPIKey == true {
            if followsDictation, retirement.speakerLabelsID(for: role) == nil {
                StatusLabel(level: .warning, text: ClosingModelCopy.ends(retirement))
            } else {
                ClosingModelSwitch(
                    model: model,
                    retirement: retirement,
                    role: role,
                    followsDictation: followsDictation,
                    registry: registry,
                    canSwitch: canSwitch
                )
            }
        }
    }

    @ViewBuilder
    private var fix: some View {
        switch availability {
        case .needsKey(let provider):
            Button("Add API Key…") { SettingsReveal.shared.revealKey(of: provider) }
                .buttonTier(.secondary)
                .controlSize(.small)
                .help("Go to the \(provider.displayName) API key in this list")
                .accessibilityLabel("Add \(provider.displayName) API key for \(title.lowercased())")
        case .notDownloaded, .failed:
            if let model {
                let verb = availability == .failed ? "Retry" : "Download"
                Button(verb) {
                    Task { await registry.prepareModel(id: model.id) }
                }
                .buttonTier(.secondary)
                .controlSize(.small)
                .help("\(verb) \(model.sectionedDisplayName) (\(ModelFacts.approximateSize(model)))")
                .accessibilityLabel("\(verb == "Retry" ? "Retry the download of" : "Download") the \(title.lowercased()) model")
            }
        case .outOfCredit:
            if let provider = model?.backend.cloudProvider {
                AddCreditButton(provider: provider, role: title.lowercased())
                    .controlSize(.small)
            }
        case .ready, .downloading, .firstLoad, .loading:
            EmptyView()
        }
    }
}

// MARK: - Row

/// One catalog row: name (with a lock when its provider has no key), the stat
/// columns, and ⋯. Further lines appear only when there is something to say:
/// Recommended and the roles it fills, then its download, then its last day.
/// Clicking the row opens its details; it never downloads.
private struct ModelRow: View {
    let model: ModelDescriptor
    @Bindable var registry: ModelRegistry
    let isCompact: Bool
    let onAddKey: () -> Void
    @State private var isHovering = false
    @State private var isShowingDetails = false
    @State private var isConfirmingDelete = false
    @State private var afterDetailsClose: AfterDetailsClose?
    @Environment(\.motion) private var motion
    @Environment(\.increaseContrast) private var increaseContrast

    private enum AfterDetailsClose { case delete, addKey }

    private var availability: ModelAvailability { .of(model, registry: registry) }
    private var readiness: ModelReadiness { registry.readiness(for: model.id) }
    private var roles: [ModelRole] { ModelRole.roles(of: model, registry: registry) }
    private var name: String { model.sectionedDisplayName }
    private var isActive: Bool { registry.activeModelId == model.id }
    private var isConversationModel: Bool { registry.conversationModel?.id == model.id }
    private var canUseForConversations: Bool {
        !model.isRealtime && ModelSwitchPolicy.isUsable(model, registry: registry) && !isConversationModel
            && !MeetingController.shared.holdsConversationModel
    }
    private var needsKey: Bool {
        if case .needsKey = availability { return true }
        return false
    }
    /// Most rows are one line. A missing key adds none: the group's first row
    /// asks for it, once for all of its models.
    private var hasTags: Bool { isRecommended || !roles.isEmpty }
    private var showsDownload: Bool {
        switch availability {
        case .downloading, .firstLoad, .failed: return true
        default: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s5) {
                Button {
                    isShowingDetails = true
                } label: {
                    nameCell
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onKeyPress(.return) {
                    isShowingDetails = true
                    return .handled
                }
                .help("Show details")
                .accessibilityLabel(name)
                .accessibilityValue(accessibilityValue)
                .accessibilityHint("Shows details and options")
                .accessibilityAddTraits(roles.isEmpty ? [] : [.isSelected])

                StatCells(
                    accuracy: ModelFacts.accuracyValue(model),
                    speed: ModelFacts.speed(model),
                    cost: ModelFacts.costValue(model, readiness: readiness),
                    languages: ModelFacts.languagesValue(model),
                    languagesHelp: ModelBadges.languagesLabel(model.languages),
                    isCompact: isCompact
                )
                .accessibilityHidden(true)

                // The slot keeps its width on every row (cloud rows leave it
                // empty) so the stat columns stay under their titles.
                ZStack(alignment: .trailing) {
                    Color.clear.frame(width: StatColumn.status, height: 1)
                    statusCell
                }

                moreMenu
            }

            if hasTags {
                tags
                    .padding(.trailing, FormMetrics.iconButton + Space.s5)
            }
            if showsDownload {
                LocalDownloadControl(model: model, registry: registry)
                    .padding(.trailing, FormMetrics.iconButton + Space.s5)
            }
            if let ends {
                StatusLabel(level: .warning, text: ends)
            }
        }
        .padding(.leading, FormMetrics.rowHorizontalPadding)
        .padding(.trailing, StatColumn.trailingPadding)
        .padding(.vertical, Space.s3 + 1)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .background(isHovering ? Palette.plateHover(increaseContrast: increaseContrast) : .clear)
        .contentShape(Rectangle())
        .onTapGesture { isShowingDetails = true }
        .onHover { isHovering = $0 }
        .animation(motion.hover, value: isHovering)
        .contextMenu { menuItems }
        .confirmationDialog(
            "Delete \(name)?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { registry.deleteModel(id: model.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Frees \(ModelFacts.size(model, readiness: readiness) ?? "space") on disk. "
                + "You can download it again anytime.")
        }
    }

    /// "Ends 26 February 2027", on a model its provider is closing.
    private var ends: String? {
        needsKey ? nil : model.retirement.map { ClosingModelCopy.ends($0) }
    }

    /// Regular weight; semibold only for a model in use, so those stand out.
    private var nameCell: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            Text(name)
                .typo(roles.isEmpty ? .body : .headline)
                .foregroundStyle(needsKey ? Palette.inkMuted : Palette.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if needsKey, let provider = model.backend.cloudProvider {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .help("Add \(provider.apiKeyPhrase) to use")
                    .accessibilityHidden(true)
            }
        }
    }

    private var isRecommended: Bool { model.id == ModelBadges.recommendedId }

    /// Local models say whether they're on this Mac: "✓ Installed", or the
    /// Download button. Cloud rows leave it empty; their group starts with the key.
    @ViewBuilder
    private var statusCell: some View {
        if !model.isCloud {
            switch availability {
            case .ready, .loading:
                StatusTag("Installed")
            case .notDownloaded:
                Button("Download") {
                    Task { await registry.prepareModel(id: model.id) }
                }
                .buttonTier(.secondary)
                .controlSize(.small)
                .help("Download \(name) (\(ModelFacts.approximateSize(model)))")
                .accessibilityLabel("Download \(name), \(ModelFacts.approximateSize(model))")
            default:
                EmptyView()
            }
        }
    }

    private var tags: some View {
        HStack(spacing: Space.s5) {
            if isRecommended {
                BadgeLabel("Recommended")
            }
            if !roles.isEmpty {
                StatusTag("In use for " + ListFormatter.localizedString(byJoining: roles.map { $0.rawValue.lowercased() }))
            }
        }
    }

    // MARK: Menu and details

    private var moreMenu: some View {
        IconMenu(label: "Details and options for \(name)") {
            menuItems
        }
        .popover(isPresented: $isShowingDetails, arrowEdge: .leading) {
            detailsPopover
        }
    }

    private var detailsPopover: some View {
        ModelDetailsPopover(
            model: model,
            registry: registry,
            onUseForDictation: {
                isShowingDetails = false
                registry.setActive(model.id)
            },
            onUseForConversations: {
                isShowingDetails = false
                registry.setConversationModel(model.id)
            },
            onDownload: {
                Task { await registry.prepareModel(id: model.id) }
            },
            onDelete: readiness.isInstalled && !model.isCloud ? {
                afterDetailsClose = .delete
                isShowingDetails = false
            } : nil,
            onAddKey: {
                afterDetailsClose = .addKey
                isShowingDetails = false
            }
        )
        // The follow-up presents only once the popover is gone, so the
        // confirmation dialog and the key popover never race its close.
        .onDisappear {
            switch afterDetailsClose {
            case .delete: isConfirmingDelete = true
            case .addKey: onAddKey()
            case nil: break
            }
            afterDetailsClose = nil
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        if model.isOffered {
            Button("Use for Dictation") { registry.setActive(model.id) }
                .disabled(isActive || !ModelSwitchPolicy.isUsable(model, registry: registry) || !ModelSwitchPolicy.canChangeDictationModel)
            if !model.isRealtime {
                Button("Use for Conversations") { registry.setConversationModel(model.id) }
                    .disabled(!canUseForConversations)
            }
            Divider()
        }
        Button("Details…") { isShowingDetails = true }
        if needsKey {
            Button("Add API Key…", action: onAddKey)
        }

        if !model.isCloud {
            switch readiness {
            case .notInstalled, .failed:
                Button("Download (\(ModelFacts.approximateSize(model)))") {
                    Task { await registry.prepareModel(id: model.id) }
                }
            case .installed:
                Divider()
                Button("Delete Model…", role: .destructive) { isConfirmingDelete = true }
                    .disabled(MeetingController.shared.isUsing(modelID: model.id))
            case .preparing:
                if registry.canCancelDownload(id: model.id) {
                    Button("Cancel Download") { registry.cancelDownload(id: model.id) }
                }
            }
        }
    }

    // MARK: Accessibility

    /// The stats a sighted reader scans in the columns, the roles and the state.
    private var accessibilityValue: String {
        var parts = [ModelFacts.spokenStats(model, readiness: readiness)]
        if !roles.isEmpty {
            parts.append("Used for " + ListFormatter.localizedString(byJoining: roles.map(\.rawValue)))
        }
        if let ends { parts.append(ends) }
        if let state = availability.problem ?? availability.progress {
            parts.append(state)
        } else if !model.isCloud {
            parts.append("Installed")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Local download

/// A local model's download, on a line of its own under the row's tags: the
/// progress with Cancel, or the failure with Retry.
private struct LocalDownloadControl: View {
    let model: ModelDescriptor
    @Bindable var registry: ModelRegistry

    var body: some View {
        switch registry.readiness(for: model.id) {
        case .preparing(let fraction, _):
            let isLoading = ModelAvailability.of(model, registry: registry) == .firstLoad
            HStack(spacing: Space.s3) {
                // Two views: one that had a value keeps its measured look.
                Group {
                    if isLoading {
                        ProgressView()
                    } else {
                        ProgressView(value: fraction)
                    }
                }
                .progressViewStyle(.linear)
                .frame(width: 160)
                Text(isLoading ? DownloadProgressCopy.loading : DownloadProgressCopy.text(fraction: fraction))
                    .typo(.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(1)
                if registry.canCancelDownload(id: model.id) {
                    IconButton("xmark.circle.fill", label: "Cancel download of \(model.sectionedDisplayName)") {
                        registry.cancelDownload(id: model.id)
                    }
                }
            }
            .accessibilityElement(children: .contain)

        case .failed(let message):
            HStack(spacing: Space.s4) {
                Text(registry.failureSentence(for: model.id) ?? "Download failed")
                    .typo(.caption)
                    .foregroundStyle(Palette.signalWarn)
                    .lineLimit(1)
                    .help(message)
                Button("Retry") {
                    Task { await registry.prepareModel(id: model.id) }
                }
                .buttonTier(.secondary)
                .controlSize(.small)
                .accessibilityLabel("Retry download of \(model.sectionedDisplayName)")
            }

        case .installed, .notInstalled:
            EmptyView()
        }
    }
}

// MARK: - Details popover

/// The facts behind a row, in plain words, with the raw benchmark figures
/// behind a disclosure. The footer shows the roles the model already fills
/// and offers the others; installed local models can be deleted from the
/// Size row.
private struct ModelDetailsPopover: View {
    let model: ModelDescriptor
    @Bindable var registry: ModelRegistry
    let onUseForDictation: () -> Void
    let onUseForConversations: () -> Void
    let onDownload: () -> Void
    let onDelete: (() -> Void)?
    let onAddKey: () -> Void
    @State private var showsSources = false

    private static let labelWidth: CGFloat = 92

    private var availability: ModelAvailability { .of(model, registry: registry) }
    private var isActive: Bool { registry.activeModelId == model.id }
    private var isConversationModel: Bool { registry.conversationModel?.id == model.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s6) {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                    Text(model.sectionedDisplayName)
                        .typo(.title)
                        .foregroundStyle(Palette.ink)
                    if model.id == ModelBadges.recommendedId {
                        BadgeLabel("Recommended")
                    }
                }
                Text(model.notes)
                    .typo(.body)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                useStatus
                    .padding(.top, Space.s1)
            }

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.s6, verticalSpacing: Space.s4 + 2) {
                ForEach(ModelFacts.facts(for: model, registry: registry)) { fact in
                    GridRow {
                        Text(fact.label)
                            .typo(.body)
                            .foregroundStyle(Palette.inkMuted)
                            .frame(width: Self.labelWidth, alignment: .leading)
                        VStack(alignment: .leading, spacing: Space.s1) {
                            Text(fact.value)
                                .typo(.body)
                                .foregroundStyle(Palette.ink)
                            if let detail = fact.detail {
                                Text(detail)
                                    .typo(.caption)
                                    .foregroundStyle(Palette.inkMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            sources

            Divider()

            // One row: Delete on the leading edge, as in the Edit Action
            // sheet; the actions on the trailing edge.
            HStack(spacing: Space.s4) {
                deleteButton
                Spacer(minLength: Space.s4)
                actions
            }
            .lineLimit(1)
        }
        .padding(Space.s6)
        .frame(width: 440, alignment: .leading)
        .presentationBackground(Palette.plate)
    }

    // MARK: Sources

    /// A quiet disclosure: chevron and label as one hit target, in secondary
    /// ink, so it reads as a footnote rather than as data.
    @ViewBuilder
    private var sources: some View {
        let lines = ModelFacts.sourceLines(for: model)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Space.s3) {
                Button {
                    showsSources.toggle()
                } label: {
                    HStack(spacing: Space.s2) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(showsSources ? 90 : 0))
                        Text(model.isQualityApproximate ? "Estimated from public benchmarks" : "Benchmark sources")
                            .typo(.caption)
                    }
                    .foregroundStyle(Palette.inkMuted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showsSources ? "Expanded" : "Collapsed")

                if showsSources {
                    VStack(alignment: .leading, spacing: Space.s3) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .typo(.caption)
                                .foregroundStyle(Palette.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.leading, Space.s4)
                }
            }
        }
    }

    // MARK: Status and footer

    /// "✓ In use for dictation and conversations", or "Not in use".
    @ViewBuilder
    private var useStatus: some View {
        let roles = ModelRole.roles(of: model, registry: registry)
        if roles.isEmpty {
            Text("Not in use")
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
        } else {
            StatusTag("In use for " + ListFormatter.localizedString(byJoining: roles.map { $0.rawValue.lowercased() }))
        }
    }

    /// The destructive tier: bordered, red label.
    @ViewBuilder
    private var deleteButton: some View {
        if let onDelete {
            let inUse = MeetingController.shared.isUsing(modelID: model.id)
            Button("Delete Model…", role: .destructive, action: onDelete)
                .buttonTier(.destructive)
                .fixedSize()
                .disabled(inUse)
                .help(inUse ? "It's transcribing a recording. Wait for that to finish, or stop it." : "Delete this model from your Mac (\(ModelFacts.size(model, readiness: registry.readiness(for: model.id)) ?? ""))")
        }
    }

    /// The roles the model doesn't fill yet, as buttons; a model that can't
    /// run yet offers its fix instead.
    @ViewBuilder
    private var actions: some View {
        switch availability {
        case .needsKey:
            Button("Add API Key…", action: onAddKey)
                .buttonTier(.primary)
        case .notDownloaded:
            Button("Download (\(ModelFacts.approximateSize(model)))", action: onDownload)
                .buttonTier(.primary)
        case .failed:
            Button("Retry Download", action: onDownload)
                .buttonTier(.primary)
        case .downloading, .firstLoad:
            Text(availability.progress ?? "")
                .typo(.body)
                .monospacedDigit()
                .foregroundStyle(Palette.inkMuted)
        case .ready, .outOfCredit, .loading:
            // "Use for [Conversations] [Dictation]": only the roles it doesn't
            // fill yet; the status line under the title names the ones it does.
            let offersConversations = !model.isRealtime && !isConversationModel
            if model.isOffered, offersConversations || !isActive {
                Text("Use for")
                    .typo(.body)
                    .foregroundStyle(Palette.inkMuted)
                if offersConversations {
                    let busy = MeetingController.shared.holdsConversationModel
                    Button("Conversations", action: onUseForConversations)
                        .buttonTier(isActive ? .primary : .secondary)
                        .disabled(busy)
                        .help(busy ? "Finish the current conversation first" : "Transcribe conversations with this model")
                        .accessibilityLabel("Use for conversations")
                }
                if !isActive {
                    let canChange = ModelSwitchPolicy.canChangeDictationModel
                    Button("Dictation", action: onUseForDictation)
                        .buttonTier(.primary)
                        .disabled(!canChange)
                        .help(canChange ? "Dictate with this model" : "Finish the current dictation first")
                        .accessibilityLabel("Use for dictation")
                }
            }
        }
    }
}

// MARK: - Facts

/// Every string the pane derives from a `ModelDescriptor`, in one place, so the
/// rows, the In Use group and the details popover can't disagree.
private enum ModelFacts {

    /// The accuracy column: "8.9", "≈7.4" for an estimate, or "—" for an
    /// unmeasured model.
    static func accuracyValue(_ model: ModelDescriptor) -> String {
        ModelQualityScore.text(for: model.benchmarks) ?? "—"
    }

    /// The catalog's relative speed (1–10) in words.
    static func speed(_ model: ModelDescriptor) -> String {
        switch model.speed {
        case 9...: return "Very fast"
        case 7...8: return "Fast"
        case 5...6: return "Medium"
        default: return "Slow"
        }
    }

    /// The size column for local models (real size once installed), the price
    /// column for cloud ones; "—" when the catalog has no price.
    static func costValue(_ model: ModelDescriptor, readiness: ModelReadiness) -> String {
        if model.isCloud { return model.hourlyPrice ?? "—" }
        return size(model, readiness: readiness) ?? "—"
    }

    /// The count alone ("99", "99+", "25"); the full wording ("25 European
    /// languages") is the cell's tooltip and the details row.
    static func languagesValue(_ model: ModelDescriptor) -> String {
        model.languages.split(separator: " ").first.map(String.init) ?? model.languages
    }

    /// The real on-disk size once installed, the catalog's estimate before.
    static func size(_ model: ModelDescriptor, readiness: ModelReadiness) -> String? {
        guard !model.isCloud else { return nil }
        if case .installed(let bytes) = readiness { return bytes.formattedDiskSize }
        return approximateSize(model)
    }

    static func approximateSize(_ model: ModelDescriptor) -> String {
        model.approxSizeBytes.formattedDiskSize
    }

    /// The columns as VoiceOver reads them: "Accuracy 8.9 out of 10, Fast,
    /// 1.62 GB, 99 languages".
    static func spokenStats(_ model: ModelDescriptor, readiness: ModelReadiness) -> String {
        let accuracy = ModelQualityScore.spokenText(for: model.benchmarks).map { "Accuracy \($0) out of 10" }
            ?? "Accuracy not measured"
        return [accuracy, speed(model), costValue(model, readiness: readiness), ModelBadges.languagesLabel(model.languages)]
            .joined(separator: ", ")
    }

    // MARK: Details popover

    struct Fact: Identifiable {
        let label: String
        let value: String
        var detail: String?
        var id: String { label }
    }

    static func facts(for model: ModelDescriptor, registry: ModelRegistry) -> [Fact] {
        let readiness = registry.readiness(for: model.id)
        var facts: [Fact] = []

        if let score = ModelQualityScore.text(for: model.benchmarks) {
            facts.append(Fact(
                label: "Accuracy",
                value: "\(score)/10",
                detail: accuracyComparison(model)
            ))
        } else {
            facts.append(Fact(label: "Accuracy", value: "Not measured yet"))
        }

        if let retirement = model.retirement {
            facts.append(Fact(
                label: "Ends",
                value: retirement.day.text,
                detail: ClosingModelCopy.labelsSpeakers(retirement)
            ))
        }

        facts.append(Fact(label: "Speed", value: speed(model)))
        facts.append(Fact(label: "Text appears", value: model.isRealtime ? "While you speak (live)" : "When you stop"))

        if !model.isCloud {
            if case .installed(let bytes) = readiness {
                facts.append(Fact(label: "Size", value: "\(bytes.formattedDiskSize) on disk"))
            } else {
                facts.append(Fact(label: "Size", value: "\(approximateSize(model)) download"))
            }
        }

        facts.append(Fact(label: "Languages", value: ModelBadges.languagesLabel(model.languages)))

        if let provider = model.backend.cloudProvider?.displayName {
            let cost = model.pricePerHourUSD.flatMap { $0 > 0 ? String(format: "$%.2f per hour of audio", $0) : nil }
            facts.append(Fact(label: "Cost", value: cost ?? "Not published", detail: "Billed to your \(provider) API key"))
            facts.append(Fact(label: "Runs on", value: "\(provider)'s servers"))
        } else {
            facts.append(Fact(label: "Cost", value: "Free"))
            facts.append(Fact(label: "Runs on", value: "This Mac", detail: "Your audio never leaves it"))
        }

        return facts
    }

    /// The model's word errors beside Whisper Large v3's, in words; nil for a
    /// model nobody has measured. The reference is a row of its own only on
    /// Intel.
    static func accuracyComparison(_ model: ModelDescriptor) -> String? {
        if model.id == "whisper-large-v3" {
            return "The reference the scores are measured against"
        }
        guard let ratio = ModelQualityScore.errorRatio(for: model.benchmarks) else { return nil }
        if abs(ratio - 1) < 0.05 {
            return "About as accurate as Whisper Large v3"
        }
        if ratio < 1 {
            return "About \(roundedPercent(1 - ratio))% fewer errors than Whisper Large v3"
        }
        if ratio < 1.5 {
            return "About \(roundedPercent(ratio - 1))% more errors than Whisper Large v3"
        }
        return String(format: "About %.1f× the errors of Whisper Large v3", ratio)
    }

    /// To the nearest 5%, never below 5.
    private static func roundedPercent(_ fraction: Double) -> Int {
        max(5, Int((fraction * 20).rounded()) * 5)
    }

    /// The benchmark figures behind the score, with their caveats, the scale
    /// and where the price comes from.
    static func sourceLines(for model: ModelDescriptor) -> [String] {
        var lines: [String] = []
        for measurement in model.benchmarks {
            let percent = String(format: "%.1f", measurement.percent)
            let reference = String(format: "%.1f", measurement.benchmark.whisperLargeV3Percent)
            var line = "\(benchmarkName(measurement.benchmark)): \(percent)% of words wrong "
                + "(Whisper Large v3: \(reference)%)."
            if measurement.isEstimate { line += " Estimate." }
            if let note = measurement.note { line += " \(note)" }
            lines.append(line)
        }
        guard !lines.isEmpty else { return [] }
        lines.append("The score: Whisper Large v3 is 8, and 3 points lower means twice as many word errors.")
        if let provider = model.backend.cloudProvider?.displayName, model.pricePerHourUSD != nil {
            lines.append("Price: \(provider)'s list price per hour of audio, December 2026. Approximate.")
        }
        return lines
    }

    /// What the accuracy column's numbers mean, and the sign on the estimates
    /// when `models` have any.
    static func accuracyLegend(for models: [ModelDescriptor]) -> String {
        let scale = "Accuracy is out of 10; higher means fewer word errors."
        return models.contains(where: \.isQualityApproximate) ? "\(scale) ≈ is an estimate." : scale
    }

    private static func benchmarkName(_ benchmark: WERMeasurement.Benchmark) -> String {
        switch benchmark {
        case .openASRLeaderboard: return "Open ASR Leaderboard (English average)"
        case .artificialAnalysis: return "Artificial Analysis AA-WER"
        }
    }
}

// MARK: - Badges

/// Labels derived from the static catalog, kept in the Settings layer so
/// `ModelRegistry` stays free of UI concerns.
private enum ModelBadges {
    /// The one recommendation badge; "most accurate" is the accuracy column
    /// and the sort order now.
    static let recommendedId = ModelCatalog.defaultModelID

    /// `languages` is a free string ("99", "90+", "25 European languages");
    /// " languages" is appended only to a bare count.
    static func languagesLabel(_ languages: String) -> String {
        let numericish = languages.contains(where: \.isNumber)
            && languages.allSatisfy { $0.isNumber || $0 == "+" }
        return numericish ? "\(languages) languages" : languages
    }
}
