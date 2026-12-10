import SwiftUI

struct RecordingView: View {
    let onFinish: () -> Void
    let onSave: () -> Void
    let onDiscard: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmDiscard = false
    @State private var refusedResumes = 0
    @AppStorage(Recorder.resumeAfterInterruptionsKey) private var resumesAfterInterruptions = true

    var body: some View {
        let recorder = Recorder.shared
        VStack(spacing: 0) {
            HStack {
                Button("Discard", role: .destructive) { confirmDiscard = true }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Spacer()
            meterSection(recorder)
            Spacer()
            controls(recorder)
            saveSection
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .animation(reduceMotion ? nil : .snappy, value: recorder.markers.count)
        .sensoryFeedback(trigger: recorder.markers.count, Self.markFeedback)
        .sensoryFeedback(trigger: recorder.phase, Self.pauseFeedback)
        .onChange(of: recorder.phase) { old, new in
            let announcement = InterruptionCopy.announcement(
                from: old,
                to: new,
                resumesAutomatically: resumesAfterInterruptions,
                clock: DurationFormat.clock(recorder.markers.last ?? recorder.elapsed)
            )
            if let announcement { AccessibilityNotification.Announcement(announcement).post() }
        }
        .confirmationDialog("Discard this recording?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard recording", role: .destructive) {
                recorder.cancel()
                onDiscard()
            }
            Button("Keep recording", role: .cancel) {}
        } message: {
            Text("The audio recorded so far will be deleted.")
        }
        .interactiveDismissDisabled()
        .frame(maxWidth: ReadableWidth.recorder)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

    @ViewBuilder
    private func meterSection(_ recorder: Recorder) -> some View {
        let capturing = recorder.phase == .recording
        status(recorder.phase)

        Text(DurationFormat.clock(recorder.elapsed))
            .font(.system(size: 72, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(capturing ? Color.primary : Color.secondary)
            .padding(.top, 8)
            .accessibilityLabel("Elapsed time \(DurationFormat.clock(recorder.elapsed))")

        if let input = recorder.input {
            MicrophoneChip(recorder: recorder, input: input)
                .padding(.top, 10)
        }

        LevelMeter(levels: recorder.levels)
            .frame(height: 72)
            .padding(.horizontal, 36)
            .padding(.top, recorder.input == nil ? 28 : 18)

        if !recorder.markers.isEmpty {
            MarkerChips(markers: recorder.markers)
                .padding(.top, 18)
                .transition(.opacity)
        }

        Text(hint(recorder.phase))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 36)
            .padding(.top, recorder.markers.isEmpty ? 20 : 12)

        if recorder.phase.isInterrupted {
            Button("Resume Now") { resumeNow(recorder) }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .padding(.top, 14)
                .sensoryFeedback(.error, trigger: refusedResumes)
                .accessibilityHint("Starts recording again")
        }
    }

    /// iOS refuses the microphone while a call is still on; say so, since
    /// the screen doesn't change.
    private func resumeNow(_ recorder: Recorder) {
        recorder.resume()
        guard case .interrupted(let cause, _) = recorder.phase else { return }
        refusedResumes += 1
        AccessibilityNotification.Announcement(InterruptionCopy.refusal(cause)).post()
    }

    @ViewBuilder
    private func status(_ phase: Recorder.Phase) -> some View {
        if case .interrupted(let cause, _) = phase {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .accessibilityHidden(true)
                Text(InterruptionCopy.title(cause))
                    .multilineTextAlignment(.center)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.live)
            .padding(.horizontal, 24)
        } else {
            let capturing = phase == .recording
            HStack(spacing: 8) {
                Circle()
                    .fill(capturing ? Palette.live : Color.secondary)
                    .frame(width: 10, height: 10)
                Text(capturing ? "Recording" : "Paused")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func controls(_ recorder: Recorder) -> some View {
        HStack(alignment: .top, spacing: 0) {
            pauseButton(recorder)
                .frame(maxWidth: .infinity)
            stopButton
            markButton(recorder)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private var saveSection: some View {
        Button(action: onSave) {
            Label("Stop & Save", systemImage: "square.and.arrow.down")
                .font(.headline)
                .padding(.horizontal, 24)
                .frame(height: 50)
                .foregroundStyle(Color.primary)
                .background(Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop and save")
        .accessibilityHint("Saves the audio without transcribing it")
        .padding(.top, 26)

        Text("Saves the audio. Transcribe it later.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, 10)
            .padding(.bottom, 28)
    }

    nonisolated private static func markFeedback(_ old: Int, _ new: Int) -> SensoryFeedback? {
        new > old ? .impact(weight: .light) : nil
    }

    nonisolated private static func pauseFeedback(_ old: Recorder.Phase, _ new: Recorder.Phase) -> SensoryFeedback? {
        switch (old, new) {
        case (.recording, .paused), (.paused, .recording), (.interrupted, .recording): return .impact(weight: .medium)
        case (.recording, .interrupted): return .warning
        default: return nil
        }
    }

    private func hint(_ phase: Recorder.Phase) -> String {
        switch phase {
        case .interrupted(let cause, let awaitingEnd):
            return InterruptionCopy.hint(cause, awaitingEnd: awaitingEnd, resumesAutomatically: resumesAfterInterruptions)
        case .paused: return "Nothing is recorded while paused."
        case .idle, .recording: return "Keeps recording when the screen is locked"
        }
    }

    private var stopButton: some View {
        Button(action: onFinish) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 4)
                        .frame(width: 92, height: 92)
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Palette.live)
                        .frame(width: 36, height: 36)
                }
                Text("Stop & Transcribe")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.center)
            }
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.record)
        .accessibilityLabel("Stop and transcribe")
    }

    /// An interrupted take offers Pause too, so it stays stopped when the
    /// interruption ends; Resume Now sits under the hint.
    private func pauseButton(_ recorder: Recorder) -> some View {
        let interrupted = recorder.phase.isInterrupted
        let canPause = recorder.phase == .recording || interrupted
        return SideControl(title: canPause ? "Pause" : "Resume") {
            if canPause {
                Image(systemName: "pause.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.primary)
            } else {
                Circle()
                    .fill(Palette.live)
                    .frame(width: 18, height: 18)
            }
        } action: {
            canPause ? recorder.pause() : recorder.resume()
        }
        .accessibilityLabel(canPause ? "Pause recording" : "Resume recording")
        .accessibilityHint(interrupted ? "Keeps it stopped when the interruption ends" : "")
    }

    private func markButton(_ recorder: Recorder) -> some View {
        SideControl(title: "Mark") {
            Image(systemName: "flag.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.primary)
        } action: {
            guard let seconds = recorder.mark() else { return }
            AccessibilityNotification.Announcement("Marked \(DurationFormat.clock(seconds))").post()
        }
        .accessibilityLabel("Mark this moment")
        .accessibilityHint("Saves this time so you can jump back to it in the recording")
    }
}

private struct SideControl<Icon: View>: View {
    let title: String
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                icon
                    .frame(width: 56, height: 56)
                    .background(Color(.tertiarySystemFill), in: Circle())
                    .frame(height: 92)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct MarkerChips: View {
    let markers: [Double]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row
                .padding(.horizontal, 36)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    row
                        .padding(.horizontal, 36)
                }
                .defaultScrollAnchor(.trailing)
                .onChange(of: markers.count) {
                    proxy.scrollTo(markers.count - 1, anchor: .trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(markers.count == 1 ? "1 mark" : "\(markers.count) marks")
        .accessibilityValue(markers.map { DurationFormat.clock($0) }.joined(separator: ", "))
    }

    private var row: some View {
        HStack(spacing: 6) {
            ForEach(markers.indices, id: \.self) { index in
                HStack(spacing: 4) {
                    Image(systemName: "flag.fill")
                        .font(.caption2)
                    Text(DurationFormat.clock(markers[index]))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Color(.tertiarySystemFill), in: Capsule())
                .id(index)
            }
        }
        .fixedSize()
    }
}

/// The microphone recording now. A tap lists the others iOS can record
/// from, with a check on this one.
private struct MicrophoneChip: View {
    let recorder: Recorder
    let input: MicrophoneInput

    var body: some View {
        let name = input.name(on: ThisDevice.name)
        Menu {
            Picker("Microphone", selection: choice) {
                ForEach(recorder.inputs) { option in
                    Label(option.name(on: ThisDevice.name), systemImage: option.symbol(on: ThisDevice.name))
                        .tag(option.id)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: input.symbol(on: ThisDevice.name))
                Text(name)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Color(.tertiarySystemFill), in: Capsule())
        }
        .padding(.horizontal, 36)
        .accessibilityLabel("Microphone")
        .accessibilityValue(name)
        .accessibilityHint("Chooses which microphone records")
    }

    private var choice: Binding<String> {
        Binding(get: { input.id }, set: { recorder.chooseInput($0) })
    }
}

struct LevelMeter: View {
    let levels: [Float]

    var body: some View {
        GeometryReader { proxy in
            HStack(alignment: .center, spacing: 4) {
                ForEach(levels.indices, id: \.self) { index in
                    Capsule()
                        .fill(Palette.live)
                        .frame(height: max(4, CGFloat(levels[index]) * proxy.size.height))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
            .animation(.linear(duration: 0.08), value: levels)
        }
        .accessibilityHidden(true)
    }
}
