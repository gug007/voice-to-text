import AppKit
import AVFoundation
import Combine
import SwiftUI

// MARK: - State

/// Whether first-run setup still has steps to show past the microphone gate.
/// Persisted, so they are shown once: Done or Skip ends them for good, while
/// quitting halfway brings them back on the next launch. Resolved at launch
/// (`VoiceToTextApp.init`), before anything can ask for the microphone —
/// whether it is already allowed is what tells a first run from an install
/// that went through the gate before these steps existed.
@Observable
@MainActor
final class FirstRunSetupStore {
    static let shared = FirstRunSetupStore()

    /// What is left of setup, numbered; nil once it is done.
    private(set) var plan: FirstRunSetup.Plan?

    private init() {
        let defaults = UserDefaults.standard
        let stored = FirstRunSetup.record(
            stage: defaults.string(forKey: FirstRunSetup.stageKey),
            countsAccessibilityStep: defaults.object(forKey: FirstRunSetup.countsAccessibilityStepKey) as? Bool
        )
        let record = FirstRunSetup.resolve(
            stored: stored,
            microphoneAllowed: MicPermission.isGranted,
            accessibilityAllowed: AccessibilityPermission.isGranted
        )
        if record != stored { Self.save(record, in: defaults) }
        plan = FirstRunSetup.plan(for: record)
    }

    /// Done or Skip: setup is over either way, and is not shown again.
    func finish() {
        guard plan != nil else { return }
        plan = nil
        Self.save(FirstRunSetup.Record(stage: .done, countsAccessibilityStep: false), in: .standard)
    }

    private static func save(_ record: FirstRunSetup.Record, in defaults: UserDefaults) {
        defaults.set(record.stage.rawValue, forKey: FirstRunSetup.stageKey)
        defaults.set(record.countsAccessibilityStep, forKey: FirstRunSetup.countsAccessibilityStepKey)
    }
}

// MARK: - Steps

/// First-run setup after the microphone gate: Accessibility, when it was off
/// as setup began, then a first dictation into a field in this window. The
/// shortcut, the model, the microphone and the paste are tried together once,
/// where a failure can be explained, before anyone relies on them in another
/// app. Laid out like the gate it follows; `MainWindowView` shows it until
/// Done or Skip.
struct FirstRunSetupView: View {
    let plan: FirstRunSetup.Plan

    @State private var phase: FirstRunSetup.Phase
    @State private var micStatus = MicPermission.status
    @State private var accessibilityGranted = AccessibilityPermission.isGranted
    @State private var listenEventGranted = ListenEventPermission.isGranted
    /// Polled with the permissions: `HotkeyManager` publishes registration
    /// imperatively, so there is nothing to observe.
    @State private var hotkeyRegistered = HotkeyManager.shared.isRegistered
    @State private var take = ""
    @FocusState private var fieldFocused: Bool
    @Environment(\.motion) private var motion

    private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var registry: ModelRegistry { .shared }
    private var hotkeys: HotkeyStore { .shared }

    /// The test field and the checklist share one column, as wide as a
    /// sentence comfortably reads.
    private static let columnWidth: CGFloat = 420

    init(plan: FirstRunSetup.Plan) {
        self.plan = plan
        _phase = State(initialValue: FirstRunSetup.openingPhase(
            plan: plan,
            accessibilityAllowed: AccessibilityPermission.isGranted
        ))
    }

    var body: some View {
        // The gate's frame — centred, then lifted toward the optical centre —
        // inside a scroll view: the last step is taller than the gate, and the
        // window can be shorter than both.
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: Space.s7)
                    Group {
                        switch phase {
                        case .accessibility: accessibilityStep
                        case .firstDictation: firstDictationStep
                        }
                    }
                    .transition(.opacity)
                    Spacer(minLength: Space.s7)
                    Color.clear.frame(height: Space.s8 + Space.s6)
                }
                .padding(.horizontal, Space.s7)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Palette.canvas)
        .animation(motion.layout, value: phase)
        .onReceive(refreshTimer) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    // MARK: Accessibility

    /// The step the gate's "Next: allow Accessibility" promises. It moves on
    /// by itself once the permission lands, as the gate does for the
    /// microphone.
    private var accessibilityStep: some View {
        let stepLabel = plan.accessibilityStep.map { FirstRunSetup.stepLabel($0, of: plan.stepCount) }
        return VStack(spacing: Space.s7) {
            SetupHeroIcon()

            VStack(spacing: Space.s3) {
                SetupStepTitle(title: "VoiceToText needs Accessibility", stepLabel: stepLabel)
                Text("\(PermissionCopy.accessibilityPurpose) \(PermissionCopy.accessibilityEnable)")
                    .typo(.body)
                    .foregroundStyle(Palette.inkMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Self.columnWidth)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: Space.s4) {
                Button {
                    GeneralPane.PermissionAlert.accessibility.openSystemSettings()
                } label: {
                    Text("\(PermissionCopy.openSystemSettingsButton)…")
                        .frame(minWidth: 200)
                }
                .buttonTier(.primary)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)

                Text("Next: try your first dictation.")
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }

            skipButton
        }
    }

    // MARK: First dictation

    private var firstDictationStep: some View {
        let stepLabel = FirstRunSetup.stepLabel(plan.firstDictationStep, of: plan.stepCount)
        let stage = takeStage
        let canFinish = stage == .finished
        return VStack(spacing: Space.s6) {
            SetupHeroIcon()

            VStack(spacing: Space.s3) {
                SetupStepTitle(title: FirstRunSetup.takeTitle(stage), stepLabel: stepLabel)
                switch stage {
                case .gettingModel:
                    Text(FirstRunSetup.gettingModelInstruction)
                        .typo(.body)
                        .foregroundStyle(Palette.inkMuted)
                case .trying:
                    instruction
                case .finished:
                    EmptyView()
                }
            }

            takeField
                .disabled(stage == .gettingModel)
                .opacity(stage == .gettingModel ? 0.45 : 1)

            checklist(stage)

            VStack(spacing: Space.s3) {
                Button(action: finish) {
                    Text("Done")
                        .frame(minWidth: 200)
                }
                .buttonTier(.primary)
                .controlSize(.large)
                .disabled(!canFinish)
                .help(canFinish ? "" : "Dictate a sentence into the box first — or skip for now.")

                if !canFinish { skipButton }
            }
        }
        .animation(motion.layout, value: stage)
        // A turn after appearing, once the field is in the window and can
        // take first responder, or after the model it waited for.
        .task(id: stage == .gettingModel) {
            if stage != .gettingModel { fieldFocused = true }
        }
        .onAppear { LoginItemController.shared.refresh() }
    }

    private var takeStage: FirstRunSetup.TakeStage {
        let isOnItsWay = switch modelAvailability {
        case .downloading?, .firstLoad?: true
        default: false
        }
        return FirstRunSetup.takeStage(fieldText: take, modelIsOnItsWay: isOnItsWay)
    }

    /// The one instruction, in the user's own settings: their shortcut, hold
    /// or toggle, and the review card when it will come up first.
    private var instruction: some View {
        let lines = FirstRunSetup.instruction(mode: hotkeys.mode, review: ReviewPolicy.mode(in: .standard))
        let keys = hotkeys.binding.displayKeys
        return VStack(spacing: Space.s2) {
            ForEach(lines.indices, id: \.self) { line in
                HStack(spacing: Space.s2) {
                    ForEach(lines[line].indices, id: \.self) { index in
                        switch lines[line][index] {
                        case .text(let words): Text(words)
                        case .shortcut: Keycap(keys: keys, size: .small)
                        }
                    }
                }
            }
        }
        .typo(.body)
        .foregroundStyle(Palette.inkMuted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(FirstRunSetup.spokenInstruction(lines, shortcutName: Keycap.spokenName(for: keys)))
    }

    /// Where the test take lands. It arrives the way every take arrives —
    /// ⌘V into whatever holds keyboard focus — and `PasteFocusPolicy` already
    /// posts it into our own window when one of our text views has focus
    /// (`.postToSelf`), as for any field in Settings. So the field takes focus
    /// as the step opens: a take started from here is aimed straight at it,
    /// and the paste is the real one, not a stand-in for it.
    private var takeField: some View {
        TextField("Test dictation", text: $take, prompt: Text("Your words appear here."), axis: .vertical)
            .textFieldStyle(.plain)
            .typo(.body)
            .lineLimit(3, reservesSpace: true)
            .focused($fieldFocused)
            .padding(Space.s4)
            .framedTextField(isFocused: fieldFocused, radius: Radius.control)
            .frame(maxWidth: Self.columnWidth)
    }

    // MARK: Checklist

    /// Everything the take depends on, so a take that does not land is
    /// explained here instead of failing silently in another app. Once it has
    /// landed, what happens from now on.
    private func checklist(_ stage: FirstRunSetup.TakeStage) -> some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            ForEach(FirstRunSetup.checks(stage, unresolved: unresolvedChecks), id: \.self) { check in
                switch check {
                case .microphone: microphoneCheck
                case .accessibility: accessibilityCheck
                case .shortcut: shortcutCheck
                case .model: modelCheck
                }
            }
            if stage == .finished {
                ForEach(closingLines, id: \.self) { line in
                    switch line {
                    case .shortcut:
                        SetupCheckRow(.done) { ShortcutTitle(keys: hotkeys.binding.displayKeys, text: line.text) }
                    case .menuBar, .login:
                        SetupCheckRow(.done, title: line.text)
                    }
                }
            }
        }
        .frame(maxWidth: Self.columnWidth, alignment: .leading)
    }

    private var unresolvedChecks: Set<FirstRunSetup.Check> {
        var checks: Set<FirstRunSetup.Check> = []
        if micStatus != .authorized { checks.insert(.microphone) }
        if !accessibilityGranted { checks.insert(.accessibility) }
        if !hotkeyRegistered { checks.insert(.shortcut) }
        switch modelAvailability {
        case .ready?, .loading?: break
        default: checks.insert(.model)
        }
        return checks
    }

    private var closingLines: [FirstRunSetup.ClosingLine] {
        FirstRunSetup.closingLines(
            shortcutWorks: hotkeyRegistered,
            showsMenuBarIcon: AppPresenceController.shared.showsMenuBarIcon,
            opensAtLogin: LoginItemController.shared.isEnabled
        )
    }

    @ViewBuilder
    private var microphoneCheck: some View {
        if micStatus == .authorized {
            SetupCheckRow(.done, title: "Microphone allowed")
        } else {
            SetupCheckRow(
                .needsAction,
                title: "Microphone is off",
                detail: PermissionCopy.microphoneEnable,
                fix: SetupFix(title: PermissionCopy.openSettingsShortButton) { MicPermission.openSystemSettings() }
            )
        }
    }

    @ViewBuilder
    private var accessibilityCheck: some View {
        if accessibilityGranted {
            SetupCheckRow(.done, title: "Accessibility allowed, so text can be pasted")
        } else {
            SetupCheckRow(
                .needsAction,
                title: "Accessibility is off, so text can't be pasted",
                detail: PermissionCopy.accessibilityEnable,
                fix: SetupFix(title: PermissionCopy.openSettingsShortButton) {
                    GeneralPane.PermissionAlert.accessibility.openSystemSettings()
                }
            )
        }
    }

    /// Registration, as General's Permissions group reads it — Right Control
    /// alone additionally needs Input Monitoring.
    @ViewBuilder
    private var shortcutCheck: some View {
        let keys = hotkeys.binding.displayKeys
        if hotkeyRegistered {
            SetupCheckRow(.done) { ShortcutTitle(keys: keys, text: "works in every app") }
        } else if hotkeys.binding == .rightControlBinding && !listenEventGranted {
            SetupCheckRow(
                .needsAction,
                detail: PermissionCopy.inputMonitoringNeeded,
                fix: SetupFix(title: PermissionCopy.openSettingsShortButton) {
                    HotkeyRegistrationFix.requestInputMonitoring()
                    refresh()
                }
            ) {
                ShortcutTitle(keys: keys, text: "isn't working yet")
            }
        } else {
            SetupCheckRow(
                .needsAction,
                detail: "Another app may be using it. Retry, or choose another shortcut in Settings once setup is done.",
                fix: SetupFix(title: "Retry") {
                    HotkeyRegistrationFix.retry()
                    refresh()
                }
            ) {
                ShortcutTitle(keys: keys, text: "couldn't be registered")
            }
        }
    }

    /// The dictation model, read as the Models pane reads it, so the two can
    /// never disagree about whether it is ready. Nil when none is chosen.
    private var modelAvailability: ModelAvailability? {
        registry.activeModel.map { ModelAvailability.of($0, registry: registry) }
    }

    /// A local model's download shows its progress here.
    @ViewBuilder
    private var modelCheck: some View {
        if let model = registry.activeModel {
            let name = model.sectionedDisplayName
            switch ModelAvailability.of(model, registry: registry) {
            case .ready:
                SetupCheckRow(.done, title: "\(name) is ready")
            case .loading, .firstLoad:
                SetupCheckRow(.waiting, title: "Loading \(name)…", progress: .unknown)
            case .downloading(let fraction):
                // 0 is what the registry publishes before any byte arrives:
                // an unmeasured bar, not an empty one that looks stuck.
                SetupCheckRow(
                    .waiting,
                    title: "\(name) · \(DictationObstacle.amount(fraction: fraction, megabytes: model.approxSizeMB)), one time",
                    progress: fraction > 0 ? .fraction(fraction) : .unknown
                )
            case .notDownloaded:
                SetupCheckRow(
                    .needsAction,
                    title: "\(name) isn't downloaded",
                    detail: "Dictation needs it on this Mac.",
                    fix: SetupFix(title: "Download") { prepare(model) }
                )
            case .failed:
                SetupCheckRow(
                    .needsAction,
                    title: registry.failureSentence(for: model.id) ?? "\(name) couldn't be downloaded",
                    fix: SetupFix(title: "Retry") { prepare(model) }
                )
            case .needsKey(let provider):
                SetupCheckRow(
                    .needsAction,
                    title: "\(name) needs \(provider.apiKeyPhrase)",
                    fix: SetupFix(title: "Add API Key…") {
                        SettingsRouter.shared.showAPIKey(of: provider)
                        finish()
                    }
                )
            case .outOfCredit:
                SetupCheckRow(
                    .needsAction,
                    title: "\(name) is \(FailureCardCopy.outOfCreditLabel.lowercased())",
                    fix: SetupFix(title: "Choose Another Model…") { leave(to: .models) }
                )
            }
        } else {
            SetupCheckRow(
                .needsAction,
                title: "No dictation model chosen",
                fix: SetupFix(title: "Choose a Model…") { leave(to: .models) }
            )
        }
    }

    // MARK: Shared parts

    private var skipButton: some View {
        Button("Skip for now", action: finish)
            .buttonTier(.tertiary)
            .help("Finish setup without a test dictation. Settings → General shows anything that still needs attention.")
    }

    // MARK: Actions

    private func refresh() {
        let wasAccessibilityGranted = accessibilityGranted
        let wasListenEventGranted = listenEventGranted
        micStatus = MicPermission.status
        accessibilityGranted = AccessibilityPermission.isGranted
        listenEventGranted = ListenEventPermission.isGranted
        if HotkeyRegistrationFix.shouldRetry(
            accessibilityArrived: accessibilityGranted && !wasAccessibilityGranted,
            inputMonitoringArrived: listenEventGranted && !wasListenEventGranted
        ) {
            HotkeyRegistrationFix.retry()
        }
        hotkeyRegistered = HotkeyManager.shared.isRegistered
        if phase == .accessibility, accessibilityGranted {
            phase = .firstDictation
        }
    }

    private func prepare(_ model: ModelDescriptor) {
        Task { await registry.prepareModel(id: model.id) }
    }

    /// A fix that lives in a Settings pane: setup ends, and the window opens
    /// on that pane.
    private func leave(to section: SettingsView.Section) {
        SettingsRouter.shared.pendingSection = section
        finish()
    }

    private func finish() {
        FirstRunSetupStore.shared.finish()
    }
}

// MARK: - Checklist rows

/// The fix a checklist line links to.
private struct SetupFix {
    let title: String
    let run: () -> Void
}

/// One checklist line: a status glyph, what was checked, and — until it is
/// done — what to do, with the fix one click away.
private struct SetupCheckRow<Title: View>: View {
    enum Status {
        case done
        /// Nothing to do but wait — a download in progress.
        case waiting
        case needsAction

        var symbol: String {
            switch self {
            case .done: return StatusLevel.ready.symbol
            case .waiting: return "circle.dashed"
            case .needsAction: return StatusLevel.warning.symbol
            }
        }

        var tint: Color {
            switch self {
            case .done: return StatusLevel.ready.tint
            case .waiting: return Palette.inkFaint
            case .needsAction: return StatusLevel.warning.tint
            }
        }

        var spokenName: String {
            switch self {
            case .done: return "Done"
            case .waiting: return "In progress"
            case .needsAction: return "Needs attention"
            }
        }
    }

    enum Progress {
        case fraction(Double)
        /// Running, amount not known yet.
        case unknown
    }

    /// Wide enough to read a download's progress at a glance, short of the
    /// whole column. Computed: a generic type can't store a static.
    private static var progressWidth: CGFloat { 220 }

    let status: Status
    var detail: String?
    var progress: Progress?
    var fix: SetupFix?
    @ViewBuilder var title: Title

    init(
        _ status: Status,
        detail: String? = nil,
        progress: Progress? = nil,
        fix: SetupFix? = nil,
        @ViewBuilder title: () -> Title
    ) {
        self.status = status
        self.detail = detail
        self.progress = progress
        self.fix = fix
        self.title = title()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
            Image(systemName: status.symbol)
                .font(Typo.headline)
                .foregroundStyle(status.tint)
                .accessibilityLabel(status.spokenName)
            VStack(alignment: .leading, spacing: Space.s2) {
                title
                    .typo(.body)
                    .foregroundStyle(status == .done ? Palette.inkMuted : Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch progress {
                case .fraction(let fraction)?:
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .frame(width: Self.progressWidth)
                case .unknown?:
                    ProgressView()
                        .progressViewStyle(.linear)
                        .frame(width: Self.progressWidth)
                case nil:
                    EmptyView()
                }
                if let fix {
                    Button(fix.title, action: fix.run)
                        .buttonStyle(TextLinkButtonStyle(font: Typo.caption))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

extension SetupCheckRow where Title == Text {
    init(
        _ status: Status,
        title: String,
        detail: String? = nil,
        progress: Progress? = nil,
        fix: SetupFix? = nil
    ) {
        self.init(status, detail: detail, progress: progress, fix: fix) {
            Text(title)
        }
    }
}

/// The shortcut drawn as a key cap, then what is true of it.
private struct ShortcutTitle: View {
    let keys: [String]
    let text: String

    var body: some View {
        HStack(spacing: Space.s2) {
            Keycap(keys: keys, size: .small)
            Text(text)
        }
    }
}
