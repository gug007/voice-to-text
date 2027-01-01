import SwiftUI

// MARK: - App status, one line

/// What the app is doing right now and whether dictation can run, as one
/// line: "Ready · GPT Transcribe · OpenAI", "Recording…",
/// "No API key · GPT Transcribe · OpenAI". The sidebar chip, the General
/// Start row and the menu-bar header all read it, so they never disagree.
/// What keeps dictation from starting comes from `DictationObstacle`.
/// Draw its dot with `StatusDot(status.tone)`.
///
/// Reads only observable state (dictation / conversation controllers, the
/// model registry, the key stores, the credit flag, `AccessibilityStatus`), so
/// a view that calls `AppStatus.current()` in its body re-renders when any of
/// it changes. Accessibility is only kept current while someone observes it.
///
/// ```swift
/// let status = AppStatus.current()
/// HStack { Circle().fill(status.tone.tint).frame(width: 7, height: 7); Text(status.line) }
/// ```
struct AppStatus: Equatable {
    enum Tone: Equatable {
        /// Dictation can run. Green dot (`Palette.signalReady`, the one
        /// "ready" green).
        case ready
        /// Working (downloading, loading, transcribing, pasting). Neutral dot.
        case busy
        /// Recording. Red dot.
        case live
        /// Dictation can't run until the user acts. Orange dot.
        case attention

        var tint: Color {
            switch self {
            case .ready: return Palette.signalReady
            case .busy: return Palette.inkFaint
            case .live: return Palette.signalLive
            case .attention: return Palette.signalWarn
            }
        }
    }

    let tone: Tone
    /// "Ready", "Recording…", "No API key".
    let title: String
    /// The dictation model as "Name · Provider" / "Name · On this Mac",
    /// when it adds something.
    let detail: String?

    /// "Ready · GPT Transcribe".
    var line: String {
        guard let detail else { return title }
        return "\(title) · \(detail)"
    }

    @MainActor
    static func current() -> AppStatus {
        let registry = ModelRegistry.shared
        let model = registry.activeModel
        let name = model?.nameWithSource
        let obstacle = DictationObstacle.current.map { obstacle in
            AppStatus(
                tone: obstacle.fix == nil ? .busy : .attention,
                title: obstacle.title,
                detail: obstacle == .accessibilityOff ? nil : name
            )
        }

        switch DictationController.shared.state {
        case .recording: return AppStatus(tone: .live, title: "Recording…", detail: name)
        case .preparing(let loading): return obstacle ?? AppStatus(tone: .busy, title: "Loading…", detail: loading)
        case .transcribing: return AppStatus(tone: .busy, title: "Transcribing…", detail: name)
        case .reviewing: return AppStatus(tone: .busy, title: "Reviewing…", detail: name)
        case .delivering: return AppStatus(tone: .busy, title: "Pasting…", detail: name)
        case .idle, .error: break
        }

        switch MeetingController.shared.state {
        case .recording:
            return AppStatus(tone: .live, title: "Recording conversation…", detail: MeetingController.shared.capture.title)
        case .saving:
            return AppStatus(tone: .busy, title: "Saving conversation…", detail: nil)
        case .importing:
            return AppStatus(tone: .busy, title: "Transcribing…", detail: registry.conversationModel?.nameWithSource)
        case .idle, .error: break
        }

        if let job = TranscriptRegenerator.shared.queue.active, job.kind == .conversation {
            let model = job.modelID.flatMap(ModelCatalog.model(for:))
            return AppStatus(tone: .busy, title: "Transcribing…", detail: model?.nameWithSource)
        }

        if let obstacle { return obstacle }
        switch model.map({ ModelAvailability.of($0, registry: registry) }) {
        case .outOfCredit?: return AppStatus(tone: .attention, title: "Out of credit", detail: name)
        case .loading?: return AppStatus(tone: .busy, title: "Loading…", detail: name)
        default: return AppStatus(tone: .ready, title: "Ready", detail: name)
        }
    }
}

extension DictationObstacle {
    /// What keeps the next dictation from starting. Nil while one is under
    /// way, except for one that waits for its model's download or first load.
    @MainActor
    static var current: DictationObstacle? {
        let registry = ModelRegistry.shared
        let model = registry.activeModel
        switch DictationController.shared.state {
        case .idle, .error: break
        case .preparing(let loading):
            guard let model, loading == model.displayName else { return nil }
            switch inTheWay(of: model, registry: registry) {
            case .downloading?, .loading?: break
            default: return nil
            }
        case .recording, .transcribing, .reviewing, .delivering: return nil
        }
        guard AccessibilityStatus.shared.isGranted else { return .accessibilityOff }
        guard let model else { return .noModel }
        return inTheWay(of: model, registry: registry)
    }

    @MainActor
    private static func inTheWay(of model: ModelDescriptor, registry: ModelRegistry) -> DictationObstacle? {
        let name = model.sectionedDisplayName
        switch ModelAvailability.of(model, registry: registry) {
        case .ready, .loading, .outOfCredit: return nil
        case .needsKey(let provider): return .needsKey(model: name, provider: provider)
        case .notDownloaded: return .notDownloaded(model: name)
        case .downloading(let fraction):
            return .downloading(model: name, fraction: fraction, megabytes: model.approxSizeMB)
        case .firstLoad: return .loading(model: name)
        case .failed:
            return .failed(
                model: name,
                isDownloaded: registry.downloadedLocalModelIDs.contains(model.id),
                reason: registry.failureSentence(for: model.id)
            )
        }
    }
}

/// The one status dot: 8pt, coloured by tone (ready green, recording red,
/// attention orange, busy grey). Hidden from VoiceOver — the words carry it.
///
/// ```swift
/// HStack { StatusDot(status.tone); Text(status.line) }
/// StatusDot(.ready, size: 6)
/// ```
struct StatusDot: View {
    let tone: AppStatus.Tone
    var size: CGFloat = 8

    init(_ tone: AppStatus.Tone, size: CGFloat = 8) {
        self.tone = tone
        self.size = size
    }

    var body: some View {
        Circle()
            .fill(tone.tint)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
