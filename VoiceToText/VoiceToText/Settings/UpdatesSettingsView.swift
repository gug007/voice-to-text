import AppKit
import SwiftUI

struct UpdatesPane: View {
    @Bindable private var updater = AppUpdater.shared
    @Bindable private var problemReport = ProblemReportRequest.shared
    /// The available release's notes, read once per notes text rather than
    /// on every pass of the pane.
    @State private var releaseNotes: ReleaseNotesView.Content?

    var body: some View {
        PaneScaffold {
            SettingsGroup {
                versionRow

                if case .available(let version, _, let notes) = updater.status,
                   let releaseNotes, releaseNotes.notes == notes, !releaseNotes.isEmpty {
                    notesRow(version: version, notes: releaseNotes)
                }

                SettingsRow(
                    "Check for updates automatically",
                    caption: "At launch and once a day. VoiceToText asks before installing.",
                    isOn: $updater.automaticallyChecksForUpdates
                )

                SettingsRow("Release notes", caption: "What changed in each version.") {
                    ExternalLink("View on GitHub", destination: AppUpdater.releasesPageURL)
                }

                SettingsRow(
                    "Open source",
                    caption: "MIT licensed. A star on GitHub helps other people find VoiceToText."
                ) {
                    StarOnGitHubLink()
                }

                SettingsRow(
                    "Report a problem",
                    caption: "Opens a GitHub issue with details of your setup. No transcripts, audio or keys."
                ) {
                    Button("Report a Problem…") { problemReport.isPresented = true }
                        .buttonTier(.secondary)
                }
            }
        }
        .sheet(isPresented: $problemReport.isPresented) {
            ProblemReportSheet()
        }
        .onChange(of: availableNotes, initial: true) { _, notes in
            releaseNotes = notes.map { ReleaseNotesView.Content(notes: $0) }
        }
        .onChange(of: updater.installIsScheduled) { _, _ in
            // The button's answer is the status line; say it aloud too.
            guard case .available = updater.status else { return }
            AccessibilityNotification.Announcement(statusLine(now: .now).text).post()
        }
        .onChange(of: updater.status) { old, new in
            // A check's result lands in the status line; say it aloud too.
            guard old == .checking, new != .checking else { return }
            AccessibilityNotification.Announcement(statusLine(now: .now).text).post()
        }
    }

    /// The notes of the release `status` offers, if it offers one.
    private var availableNotes: String? {
        guard case .available(_, _, let notes) = updater.status else { return nil }
        return notes
    }

    // MARK: - Version row

    private static let iconSize: CGFloat = 40

    /// The installed version, its update state, and the one action that
    /// state calls for.
    private var versionRow: some View {
        HStack(alignment: .center, spacing: Space.s5) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: Self.iconSize, height: Self.iconSize)
                // A rim so a dark icon keeps its silhouette on the dark plate.
                .shadow(color: Palette.iconEdge, radius: 1, x: 0, y: 0.5)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.s1) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("VoiceToText \(updater.currentVersion)")
                        .typo(.body)
                        .foregroundStyle(Palette.ink)
                        .monospacedDigit()
                    statusCaption
                }
                .accessibilityElement(children: .combine)
                // A failed install can leave someone stuck on this version, so
                // it says how to get the new one without the updater.
                if case .installFailed = updater.status {
                    ExternalLink("Download manually", destination: AppUpdater.releasesPageURL, font: Typo.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            actionButton
                .fixedSize()
        }
        .settingsRowPadding()
        .settingsAnchor(SettingsIndex.Anchor.version)
        .settingsDividerInset(FormMetrics.rowHorizontalPadding + Self.iconSize + Space.s5)
    }

    /// Re-rendered every 30 s so "checked 5 min ago" keeps up.
    private var statusCaption: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            statusCaption(now: context.date)
        }
    }

    private func statusCaption(now: Date) -> some View {
        let status = statusLine(now: now)
        return VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                if status.showsSpinner {
                    ProgressView()
                        .controlSize(.mini)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                } else if let symbol = status.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(status.tint)
                        .accessibilityHidden(true)
                }
                Text(status.text)
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let progress = status.progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .frame(maxWidth: 280)
            }
        }
    }

    private struct StatusLine {
        var symbol: String?
        var tint: Color = Palette.inkMuted
        var text: String
        var showsSpinner = false
        var progress: Double?
    }

    private func statusLine(now: Date) -> StatusLine {
        switch updater.status {
        case .idle:
            return StatusLine(text: lastChecked(now: now).map { "Checked \($0)" } ?? "Last checked: never")
        case .checking:
            return StatusLine(text: "Checking for updates…", showsSpinner: true)
        case .upToDate:
            return StatusLine(
                symbol: "checkmark.circle.fill",
                tint: Palette.signalReady,
                text: ["Up to date", lastChecked(now: now).map { "checked \($0)" }]
                    .compactMap { $0 }.joined(separator: " · ")
            )
        case .available(let version, _, _):
            return StatusLine(
                symbol: "arrow.down.circle.fill",
                tint: Palette.ink,
                text: availableText(version: version)
            )
        case .downloading(let fraction):
            return StatusLine(text: DownloadProgressCopy.text(fraction: fraction), progress: fraction)
        case .installing:
            return StatusLine(text: "Installing…", showsSpinner: true)
        case .installed(let relaunches):
            return StatusLine(
                symbol: "checkmark.circle.fill",
                tint: Palette.signalReady,
                text: relaunches
                    ? "Installed. Quit VoiceToText to finish; it reopens on the new version."
                    : "Installed. Quit and reopen VoiceToText to use the new version."
            )
        case .checkFailed(let reason):
            return StatusLine(
                symbol: "exclamationmark.triangle.fill",
                tint: Palette.signalWarn,
                text: UpdateFailureCopy.check(reason: reason, lastChecked: lastChecked(now: now))
            )
        case .installFailed(let version, _, _, let reason):
            return StatusLine(
                symbol: "exclamationmark.triangle.fill",
                tint: Palette.signalWarn,
                text: UpdateFailureCopy.install(version: version, reason: reason)
            )
        }
    }

    /// "just now", "5 min ago", "3 hr ago", "yesterday", "4 days ago" — or
    /// nil before the first answered check.
    private func lastChecked(now: Date) -> String? {
        guard let checked = updater.lastCheckedAt else { return nil }
        let minutes = Int(max(0, now.timeIntervalSince(checked)) / 60)
        switch minutes {
        case ..<1: return "just now"
        case ..<60: return "\(minutes) min ago"
        case ..<(24 * 60): return "\(minutes / 60) hr ago"
        case ..<(48 * 60): return "yesterday"
        default: return "\(minutes / (24 * 60)) days ago"
        }
    }

    /// What is on offer and what it is waiting for, if anything.
    private func availableText(version: String) -> String {
        let meetings = MeetingController.shared
        if updater.installIsScheduled {
            let moment = !conversationBusy
                ? "as soon as nothing else is running"
                : meetings.state == .importing
                    ? "once your file is transcribed and saved"
                    : "once your recording is saved and transcribed"
            return "Version \(version) installs \(moment). VoiceToText quits and reopens."
        }
        guard conversationBusy else {
            return "Version \(version) is available. Installing quits and reopens the app."
        }
        let reason: String
        switch meetings.state {
        case .recording: reason = "Your conversation is still recording."
        case .saving: reason = "Your conversation is still being saved."
        case .importing: reason = "Your file is still being transcribed."
        // Busy with nothing to show for it yet, or only in the background.
        case .idle, .error: reason = meetings.isRecorderBusy
            ? "A conversation is starting or stopping."
            : "A recording is still being transcribed."
        }
        return "Version \(version) is available. \(reason)"
    }

    /// Installing quits the app, so while a conversation records or is being
    /// transcribed the button asks for it afterwards instead.
    private var conversationBusy: Bool {
        MeetingController.shared.hasPendingWork
    }

    @ViewBuilder
    private var actionButton: some View {
        switch updater.status {
        case .checking:
            // Same button, held disabled, so the row doesn't jump while the
            // status line shows the spinner.
            Button("Check Now") {}
                .buttonTier(.secondary)
                .disabled(true)

        case .downloading, .installing:
            EmptyView()

        case .available where updater.installIsScheduled:
            Button("Cancel") { updater.cancelScheduledInstall() }
                .buttonTier(.secondary)
                .help("Don't install the update by itself")
                .accessibilityLabel("Cancel the scheduled install")

        case .available where conversationBusy:
            Button("Install When It Ends") { updater.installWhenConversationEnds() }
                .buttonTier(.primary)
                .help("Installs the update and reopens VoiceToText after everything is saved and transcribed")

        case .available:
            Button("Install Update") {
                Task { await updater.installUpdate() }
            }
            .buttonTier(.primary)

        case .installed:
            Button("Quit VoiceToText") {
                NSApp.terminate(nil)
            }
            .buttonTier(.primary)

        case .installFailed:
            Button("Try Again") {
                Task { await updater.installUpdate() }
            }
            .buttonTier(.primary)

        case .idle, .upToDate, .checkFailed:
            Button("Check Now") {
                Task { await updater.checkForUpdate() }
            }
            .buttonTier(.secondary)
        }
    }

    /// The available release's notes, rendered, and a link to its page on
    /// GitHub. Absent when the notes had nothing to show (older releases'
    /// generated notes were often only a "Full Changelog" link).
    private func notesRow(version: String, notes: ReleaseNotesView.Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("What's new in \(version)")
                .typo(.body)
                .foregroundStyle(Palette.ink)
            ReleaseNotesView(content: notes)
            ExternalLink(
                "Full release notes",
                destination: updater.availableReleasePage ?? AppUpdater.releasesPageURL,
                font: Typo.caption
            )
        }
        .settingsRowPadding()
    }
}
