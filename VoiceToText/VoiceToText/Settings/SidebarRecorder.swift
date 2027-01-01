import SwiftUI

/// The sidebar's footer while a conversation records, on every pane:
///
///   ● Recording          24:18
///   ▂▃▅▂▇▅▃▂▁▂▃▅▂▇▅▃▂
///   [   ■ Stop & Transcribe  ]
///
/// The clock and the meter are views of their own: they change several times a
/// second, and nothing around them should.
struct SidebarRecorder: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        VStack(alignment: .leading, spacing: Space.s3) {
            SidebarRecorderReadout()
            SidebarRecorderMeter()
            Button {
                // As from any place outside the Conversations pane: the same
                // stop, and that pane comes up if it ends in an error, which
                // is the only place that shows one.
                Task { await MeetingController.shared.stopFromAnotherApp() }
            } label: {
                Label("Stop & Transcribe", systemImage: "stop.fill")
                    .labelStyle(SidebarStopLabelStyle())
                    .frame(maxWidth: .infinity)
            }
            .buttonTier(.primary)
            .help("Stop the conversation and transcribe it")
            .accessibilityLabel("Stop and Transcribe")
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Palette.wellFill))
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation recording")
    }
}

/// Tighter than the system's, so the title fits the narrowest sidebar.
private struct SidebarStopLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s3) {
            configuration.icon
                .imageScale(.small)
            configuration.title
                .lineLimit(1)
        }
    }
}

/// What is recording and for how long. The dot gives way to a warning triangle
/// while the microphone delivers nothing, or once the screen video has failed,
/// and a line under it says which of the two. It opens Conversations, which
/// has the whole message.
private struct SidebarRecorderReadout: View {
    private var controller: MeetingController { .shared }
    @Environment(\.motion) private var motion

    /// `SessionDot`'s, which the triangle takes over, so "Recording" stays put
    /// and the line under it starts where it does.
    private static let symbolWidth: CGFloat = 10

    var body: some View {
        let problem = problem
        VStack(alignment: .leading, spacing: 0) {
            readout(warning: problem?.message)
            if let problem {
                Button(problem.title) {
                    SettingsRouter.shared.pendingSection = .meetings
                }
                .buttonStyle(TextLinkButtonStyle(font: Typo.captionMedium, color: Palette.signalWarn))
                .lineLimit(1)
                .help("\(problem.message) Click to open Conversations.")
                .accessibilityHint("Opens Conversations")
                .padding(.leading, Self.symbolWidth + Space.s3)
                .transition(.opacity)
            }
        }
        .animation(motion.layout, value: problem?.title)
    }

    /// The lost microphone first, as on the floating card: half of the
    /// conversation is missing, and it can come back.
    private var problem: (title: String, message: String)? {
        if let loss = controller.microphoneLoss { return (MicrophoneLoss.title, loss.message) }
        if let title = controller.capture.failureTitle, let warning = controller.capture.warning {
            return (title, warning)
        }
        return nil
    }

    private func readout(warning: String?) -> some View {
        let clock = controller.elapsed.formattedClock

        return HStack(spacing: Space.s3) {
            if warning == nil {
                SessionDot(isLive: true)
            } else {
                Image(systemName: StatusLevel.warning.symbol)
                    .font(Typo.caption)
                    .foregroundStyle(StatusLevel.warning.tint)
                    .frame(width: Self.symbolWidth)
            }
            Text("Recording")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: Space.s2)
            Text(clock)
                .typo(.clock)
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
        .help(warning ?? "Recording \(controller.capture.phrase)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Recording \(controller.capture.phrase)", warning].compactMap { $0 }.joined(separator: ". "))
        .accessibilityValue(clock)
        // Read when asked for, not announced at every tick.
        .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct SidebarRecorderMeter: View {
    var body: some View {
        LevelBars(
            samples: MeetingController.shared.levelHistory,
            barCount: HUDMetrics.bar.meterBars,
            barSpacing: HUDMetrics.bar.meterSpacing,
            window: HUDMetrics.bar.meterWindow
        )
        .frame(height: HUDMetrics.pill.meterHeight)
        .accessibilityHidden(true)
    }
}
