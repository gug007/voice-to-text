import AppKit
import AVFoundation
import OSLog
import SwiftUI

/// Asks the Updates pane to show "Report a Problem…", from wherever the
/// request starts: the pane's own row, or the menu bar while the window may
/// not exist yet. The pane's sheet is bound to this.
@Observable
@MainActor
final class ProblemReportRequest {
    static let shared = ProblemReportRequest()

    var isPresented = false

    private init() {}
}

/// Report a Problem: the report `ProblemReport` writes, shown read-only and
/// selectable exactly as it will leave the app, with Copy and Open GitHub
/// Issue…. The sheet only gathers the inputs; the wording, redaction and the
/// issue URL are `ProblemReport`'s.
struct ProblemReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var report: ProblemReport
    /// `shownReport` as text, made again only when what it shows changes:
    /// the log ticked or unticked, or its lines read.
    @State private var text: String
    @State private var includesLog = false
    /// Read once, the first time the checkbox is ticked.
    @State private var logLines: [ProblemReport.LogLine]?
    @State private var isReadingLog = false
    @State private var logReadFailed = false
    @State private var confirmation: String?

    private static let previewHeight: CGFloat = 280

    init() {
        let report = ProblemReportInputs.gather()
        _report = State(initialValue: report)
        _text = State(initialValue: report.text(homeDirectory: NSHomeDirectory()))
    }

    private var shownReport: ProblemReport {
        var shown = report
        shown.log = includesLog ? (logLines ?? []) : nil
        return shown
    }

    private func refreshText() {
        text = shownReport.text(homeDirectory: NSHomeDirectory())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Report a Problem")
                .typo(.title)
                .foregroundStyle(Palette.ink)
                .padding(.bottom, Space.s2)
            Text("Describe what went wrong in a new GitHub issue, with this report about your setup attached. It's exactly what will be sent.")
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Space.s5)

            preview

            Text("No transcripts, audio or keys.")
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
                .padding(.top, Space.s3)

            logToggle
                .padding(.top, Space.s5)

            buttonRow
                .padding(.top, Space.s7)
        }
        .padding(Space.s7)
        .frame(width: 560, alignment: .topLeading)
        .presentationBackground(Palette.plate)
        .onChange(of: includesLog) { _, on in
            // What was copied is no longer what's shown.
            confirmation = nil
            if on, logLines == nil { readLog() }
            refreshText()
        }
    }

    private var preview: some View {
        ScrollView {
            Text(text)
                .typo(.mono)
                .foregroundStyle(Palette.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.s4)
        }
        .frame(height: Self.previewHeight)
        .background(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(Palette.wellFill)
        )
        .overlay {
            if isReadingLog {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Reading the log")
            }
        }
        .accessibilityLabel("Report preview")
    }

    private var logToggle: some View {
        Toggle(isOn: $includesLog) {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("Include the last \(ProblemReport.logLineLimit) lines of VoiceToText's log")
                    .typo(.body)
                    .foregroundStyle(Palette.ink)
                Text(logReadFailed
                    ? "The log couldn't be read."
                    : "Values the app marks private stay hidden as <private>.")
                    .typo(.caption)
                    .foregroundStyle(logReadFailed ? Palette.signalWarn : Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.checkbox)
        .disabled(isReadingLog)
    }

    private var buttonRow: some View {
        HStack(spacing: Space.s5) {
            if let confirmation {
                StatusLabel(level: .ready, text: confirmation)
                    .transition(.opacity)
            }
            Spacer(minLength: Space.s4)
            Button("Close") { dismiss() }
                .buttonTier(.secondary)
                .keyboardShortcut(.cancelAction)
            Button("Copy") {
                KeystrokeOutput.copyOnly(text)
                confirmation = "Copied"
            }
            .buttonTier(.secondary)
            .disabled(isReadingLog)
            Button("Open GitHub Issue…") { openIssue() }
                .buttonTier(.primary)
                .keyboardShortcut(.defaultAction)
                .disabled(isReadingLog)
        }
    }

    /// Opens the prefilled new-issue page. A report too long for the URL goes
    /// in shortened, and the full one onto the clipboard, as the issue's body
    /// says.
    private func openIssue() {
        let link = shownReport.issueLink(fullText: text, repository: AppUpdater.repositoryURL, homeDirectory: NSHomeDirectory())
        if link.isShortened {
            KeystrokeOutput.copyOnly(text)
            confirmation = "Full report copied"
        }
        openURL(link.url)
    }

    private func readLog() {
        isReadingLog = true
        logReadFailed = false
        Task {
            let lines = await Task.detached(priority: .userInitiated) {
                try? AppLogReader.lastLines(ProblemReport.logLineLimit)
            }.value
            logLines = lines ?? []
            logReadFailed = lines == nil
            isReadingLog = false
            refreshText()
        }
    }
}

// MARK: - Inputs

/// What the report says about this copy of the app, read from the same places
/// the rest of the app reads it: the registries and settings, never changed.
@MainActor
enum ProblemReportInputs {
    static func gather(now: Date = Date()) -> ProblemReport {
        ProblemReport(
            environment: environment(),
            models: models(),
            permissions: permissions(),
            failures: RecentFailures.shared.entries,
            log: nil,
            generatedAt: now
        )
    }

    private static func environment() -> ProblemReport.Environment {
        #if DEBUG
        let isDebug = true
        #else
        let isDebug = false
        #endif
        return ProblemReport.Environment(
            appVersion: AppUpdater.shared.currentVersion,
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
            flavor: .of(
                bundleIdentifier: Bundle.main.bundleIdentifier,
                isDebug: isDebug,
                hasSigningTeam: CodeSigning.runningTeamIdentifier != nil
            ),
            // "Version 15.2 (Build 24C101)" → "15.2 (24C101)"
            macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString
                .replacingOccurrences(of: "Version ", with: "")
                .replacingOccurrences(of: "Build ", with: ""),
            architecture: architecture,
            macModel: sysctlString("hw.model")
        )
    }

    private static var architecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let underRosetta = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1
        return underRosetta ? "x86_64 (Rosetta)" : "x86_64"
        #endif
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let value = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return value.isEmpty ? nil : value
    }

    private static func models() -> [ProblemReport.Model] {
        let registry = ModelRegistry.shared
        var models = [
            model(role: "Dictation", registry.activeModel, in: registry),
        ]
        var conversations = model(role: "Conversations", registry.conversationModel, in: registry)
        if registry.conversationModelId == nil, let name = conversations.name {
            conversations.name = "\(name) (same as dictation)"
        }
        models.append(conversations)

        let hotkeys = HotkeyStore.shared
        if hotkeys.secondBinding != nil {
            models.append(model(
                role: "Second shortcut",
                hotkeys.secondModelId.flatMap(ModelCatalog.model(for:)),
                in: registry
            ))
        }

        models.append(ProblemReport.Model(
            role: "Actions",
            name: "OpenAI \(ActionRunner.modelId)",
            state: OpenAIAPIKeyStore.shared.hasKey ? .keySet : .noKey
        ))
        return models
    }

    private static func model(role: String, _ descriptor: ModelDescriptor?, in registry: ModelRegistry) -> ProblemReport.Model {
        guard let descriptor else {
            return ProblemReport.Model(role: role, name: nil, state: .notChosen)
        }
        let state: ProblemReport.ModelState
        switch registry.readiness(for: descriptor.id) {
        case .installed:
            state = descriptor.isCloud ? .keySet : .ready
        case .notInstalled:
            state = descriptor.isCloud ? .noKey : .notDownloaded
        case .preparing(let fraction, _):
            state = .downloading(fraction: fraction)
        case .failed(let reason):
            state = .failed(reason)
        }
        return ProblemReport.Model(role: role, name: descriptor.displayName, state: state)
    }

    private static func permissions() -> [ProblemReport.Permission] {
        let microphone: ProblemReport.PermissionState = if MicPermission.isGranted {
            .granted
        } else if MicPermission.isDenied {
            .denied
        } else if MicPermission.status == .notDetermined {
            .notAsked
        } else {
            .notGranted
        }
        return [
            ProblemReport.Permission(name: PermissionCopy.microphoneTitle, state: microphone),
            ProblemReport.Permission(name: PermissionCopy.accessibilityTitle, state: AccessibilityPermission.isGranted ? .granted : .notGranted),
            ProblemReport.Permission(name: "Screen Recording", state: ScreenCapturePermission.isGranted ? .granted : .notGranted),
            ProblemReport.Permission(name: "Input Monitoring", state: ListenEventPermission.isGranted ? .granted : .notGranted),
        ]
    }
}

// MARK: - Log

/// The app's own recent log lines, from this process only. Slow enough on a
/// long-running process to keep off the main actor.
nonisolated enum AppLogReader {
    /// Read first; the whole process only when it holds fewer lines.
    private static let recentWindow: TimeInterval = 15 * 60

    static func lastLines(_ limit: Int) throws -> [ProblemReport.LogLine] {
        guard limit > 0 else { return [] }
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        var entries = try lastEntries(limit, in: store, from: store.position(date: Date().addingTimeInterval(-recentWindow)))
        if entries.count < limit {
            entries = try lastEntries(limit, in: store, from: nil)
        }
        // Formatted only for the lines kept.
        return entries.map { ProblemReport.LogLine(date: $0.date, category: $0.category, message: $0.composedMessage) }
    }

    /// The app's last `limit` entries from `position` on (nil: the start),
    /// oldest first.
    private static func lastEntries(_ limit: Int, in store: OSLogStore, from position: OSLogPosition?) throws -> [OSLogEntryLog] {
        let entries = try store.getEntries(
            at: position,
            matching: NSPredicate(format: "subsystem == %@", AppLog.subsystem)
        )
        // Read forward, keeping the last `limit`.
        var kept: [OSLogEntryLog] = []
        kept.reserveCapacity(limit)
        var next = 0
        for case let entry as OSLogEntryLog in entries {
            if kept.count < limit {
                kept.append(entry)
            } else {
                kept[next] = entry
                next = (next + 1) % limit
            }
        }
        return Array(kept[next...] + kept[..<next])
    }
}
