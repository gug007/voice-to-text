import AVFoundation
import SwiftUI

/// Which microphone dictation and conversations record from. Backed by the
/// `audio.inputDevice.uid` / `audio.inputDevice.name` UserDefaults, which
/// `AudioRecorder` resolves at the start of every take and `MeetingRecorder`
/// at the start of every conversation — so a change here applies from the next
/// recording, never to one already running.
///
/// A pinned device that is unplugged stays selected and says so, rather than
/// the setting quietly resetting itself: plugging it back in is then all it
/// takes, and nobody comes back to find their choice gone.
///
/// Test answers "is it me or the app?" before a take does: ten seconds of the
/// HUD's meter on the chosen device and a plain verdict (`MicrophoneCheck`).
/// The microphone opens only on the click — the system's recording indicator
/// never lights up because this pane is open.
struct MicrophoneRow: View {
    /// Read from `MicrophonePreference`, which every write goes through, and
    /// re-read when it announces one. Not `@AppStorage`: its keys contain
    /// dots, and a dotted key is not observed when written from outside the
    /// property wrapper.
    @State private var stored = MicrophonePreference.stored(in: .standard)
    @State private var showsPermissionAlert = false
    private let monitor = InputDeviceMonitor.shared
    private var check: MicrophoneCheck { .shared }
    @Environment(\.motion) private var motion

    var body: some View {
        let menu = MicrophoneMenu(storedUID: stored.uid, lastKnownName: stored.lastKnownName, snapshot: monitor.snapshot)
        let soundWarning = HeadsetSoundWarning(storedUID: stored.uid, snapshot: monitor.snapshot)
        SettingsRow("Microphone", caption: menu.subtitle) {
            HStack(spacing: Space.s4) {
                MinimalDropdown(
                    selection: Binding(get: { menu.selection }, set: {
                        MicrophonePreference.select(uid: $0, from: monitor.snapshot, in: .standard)
                    }),
                    sections: menu.sections,
                    title: "Microphone",
                    tooltip: "The microphone dictation and conversations record from"
                )
                testButton
            }
        } below: {
            if let soundWarning {
                HeadsetSoundNotice(warning: soundWarning)
                    .transition(.opacity)
            }
            if check.phase != .idle {
                MicrophoneCheckReadout(check: check)
                    .transition(.opacity)
            }
        }
        .animation(motion.layout, value: check.phase == .idle)
        .animation(motion.layout, value: soundWarning)
        // Listening only while the row is on screen; the monitor is shared
        // and counts its observers, so a reopened pane adds no listeners.
        .task { await monitor.observe() }
        .onReceive(NotificationCenter.default.publisher(for: MicrophonePreference.didChangeNotification)) { _ in
            stored = MicrophonePreference.stored(in: .standard)
        }
        .onChange(of: menu.renamedPinnedDevice, initial: true) { _, renamed in
            guard let renamed else { return }
            MicrophonePreference.recordName(renamed, in: .standard)
            stored = MicrophonePreference.stored(in: .standard)
        }
        // A result is about the device it was taken on; another choice makes
        // it stale, and a check still running is recording the old one.
        .onChange(of: stored.uid) { _, _ in check.reset() }
        // A take needs the microphone more than a check does.
        .onChange(of: microphoneInUse) { _, inUse in
            if inUse { check.stop() }
        }
        .onDisappear { check.reset() }
        .alert(
            GeneralPane.PermissionAlert.microphone.title,
            isPresented: $showsPermissionAlert
        ) {
            Button(PermissionCopy.openSystemSettingsButton) {
                GeneralPane.PermissionAlert.microphone.openSystemSettings()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(GeneralPane.PermissionAlert.microphone.message)
        }
    }

    private var testButton: some View {
        Button(check.isRunning ? "Stop" : "Test") {
            if check.isRunning {
                check.stop()
            } else {
                startCheck()
            }
        }
        .buttonTier(.secondary)
        .disabled(!check.isRunning && microphoneInUse)
        .help(testHelp)
        .accessibilityLabel(check.isRunning ? "Stop microphone test" : "Test microphone")
    }

    private var testHelp: String {
        if check.isRunning { return "Stop the test" }
        if microphoneInUse { return "The microphone is recording. Test it once the recording ends." }
        return "Listen to this microphone for ten seconds. Nothing is recorded or saved."
    }

    /// A dictation or conversation is recording — or, preparing, about to.
    private var microphoneInUse: Bool {
        switch DictationController.shared.state {
        case .preparing, .recording: return true
        case .idle, .transcribing, .reviewing, .delivering, .error: break
        }
        return MeetingController.shared.state == .recording
    }

    /// The General pane's microphone handling, as its Start button does it:
    /// denied gets the same alert; never asked gets asked, then tests or alerts.
    private func startCheck() {
        let deviceName = MicrophoneCheckMeter.deviceName(
            storedUID: stored.uid,
            lastKnownName: stored.lastKnownName,
            snapshot: monitor.snapshot
        )
        switch MicPermission.status {
        case .authorized:
            check.start(deviceName: deviceName)
        case .notDetermined:
            Task {
                if await MicPermission.request() {
                    check.start(deviceName: deviceName)
                } else {
                    showsPermissionAlert = true
                }
            }
        default:
            showsPermissionAlert = true
        }
    }
}

extension MicrophoneMenu {
    /// System default, then the microphones, as every picker here lists them.
    var sections: [DropdownSection<String?>] {
        var sections = [DropdownSection(items: [Self.item(systemDefault)])]
        if !devices.isEmpty {
            sections.append(DropdownSection(header: "Microphones", items: devices.map(Self.item)))
        }
        return sections
    }

    private static func item(_ row: Row) -> DropdownItem<String?> {
        DropdownItem(value: row.value, title: row.title, detail: row.detail, caption: row.caption)
    }
}

/// The microphone's name as a small menu, for a line of text that says what
/// will be recorded. The same choice as `MicrophoneRow`, in the same rows.
struct InlineMicrophoneMenu: View {
    /// The microphone a recording would use now, as the line names it.
    let name: String
    let menu: MicrophoneMenu
    let onSelect: (String?) -> Void

    var body: some View {
        Menu {
            ForEach(Array(menu.sections.enumerated()), id: \.offset) { _, section in
                Section {
                    ForEach(section.items, id: \.value) { item in
                        Toggle(isOn: Binding(
                            get: { menu.selection == item.value },
                            set: { if $0 { onSelect(item.value) } }
                        )) {
                            Text(item.title)
                            if let subtitle = item.subtitle { Text(subtitle) }
                        }
                    }
                } header: {
                    if let header = section.header { Text(header) }
                }
            }
            Divider()
            Text(MicrophoneMenu.defaultSubtitle)
        } label: {
            HStack(spacing: Space.s1) {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .accessibilityHidden(true)
            }
            // On the label, not around the menu: its rows would take the style
            // on, and a styled row leaves out its second line.
            .typo(.caption)
            .foregroundStyle(Palette.inkMuted)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(InlineMenuButtonStyle())
        .help("The microphone dictation and conversations record from")
        .accessibilityLabel("Microphone")
        .accessibilityValue(name)
    }
}

/// What a Test shows under the Microphone row: the HUD's level strip, the
/// verdict beside it, and below them which microphone it is — with what to do
/// when the verdict is bad. A finished check keeps its verdict over a frozen
/// strip, so a result that arrived while the user looked away is still there.
private struct MicrophoneCheckReadout: View {
    let check: MicrophoneCheck
    @Environment(\.increaseContrast) private var increaseContrast

    /// The strip's height: a slim line under the row, not the HUD's card.
    private static let meterHeight: CGFloat = 22

    var body: some View {
        if case .failed(let message) = check.phase {
            Text(message)
                .typo(.caption)
                .foregroundStyle(Palette.signalWarn)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(spacing: Space.s5) {
                    LevelBars(
                        samples: check.meter.history,
                        isFrozen: !check.isRunning,
                        isOverloaded: check.isRunning && check.meter.level > LevelBars.overloadThreshold
                    )
                    .frame(height: Self.meterHeight)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                    verdict
                }
                if let caption = MicrophoneCheckMeter.caption(
                    deviceName: check.deviceName,
                    verdict: check.meter.verdict,
                    isRunning: check.isRunning
                ) {
                    Text(caption)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkFaint(increaseContrast: increaseContrast))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// A status, so the one place in this row with a signal colour — and only
    /// on the glyph, which carries the state with its shape as well.
    private var verdict: some View {
        let verdict = check.meter.verdict
        let level: StatusLevel? = switch verdict {
        case .listening: nil
        case .good: .ready
        case .tooLoud, .noSignal: .warning
        }
        return HStack(spacing: Space.s2) {
            if let level {
                Image(systemName: level.symbol)
                    .foregroundStyle(level.tint)
                    .accessibilityHidden(true)
            }
            Text(verdict.title)
                .foregroundStyle(level == nil ? Palette.inkMuted : Palette.ink)
                .contentTransition(.opacity)
        }
        .typo(.captionMedium)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
