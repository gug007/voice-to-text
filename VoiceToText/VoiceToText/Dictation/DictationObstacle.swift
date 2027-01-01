import Foundation

/// Why a dictation can't start right now: what General's first row, the
/// sidebar's status and the menu bar say about it, and the fix General puts
/// where Start is. One type for all three, so they never disagree.
///
/// Out of credit is not one: the take still records, and only its request is
/// refused. Nor is an installed model being loaded into memory, which records
/// meanwhile.
nonisolated enum DictationObstacle: Equatable, Sendable {
    case accessibilityOff
    case noModel
    case needsKey(model: String, provider: CloudProvider)
    case notDownloaded(model: String)
    /// `megabytes` is the size of the whole download.
    case downloading(model: String, fraction: Double, megabytes: Int)
    /// It has just arrived, and is being loaded for the first time.
    case loading(model: String)
    /// The download failed, or loading what it brought. `reason` is a sentence.
    case failed(model: String, isDownloaded: Bool, reason: String?)

    /// What clears it. Nil for a download and its load, which end by themselves.
    enum Fix: Equatable, Sendable {
        case openAccessibilitySettings
        case chooseModel
        case addKey(CloudProvider)
        case download
        case retry

        var title: String {
            switch self {
            case .openAccessibilitySettings: return PermissionCopy.openSettingsShortButton
            case .chooseModel: return "Choose a Model…"
            case .addKey: return "Add API Key…"
            case .download: return "Download"
            case .retry: return "Retry"
            }
        }
    }

    var fix: Fix? {
        switch self {
        case .accessibilityOff: return .openAccessibilitySettings
        case .noModel: return .chooseModel
        case .needsKey(_, let provider): return .addKey(provider)
        case .notDownloaded: return .download
        case .downloading, .loading: return nil
        case .failed: return .retry
        }
    }

    /// The problem in a few words, for the sidebar and the menu bar, which
    /// name the model themselves.
    var title: String {
        switch self {
        case .accessibilityOff: return "Accessibility is off"
        case .noModel: return "No model chosen"
        case .needsKey: return "No API key"
        case .notDownloaded: return "Not downloaded"
        case .downloading(_, let fraction, _):
            return FailureCardCopy.percent(fraction).map { "Downloading… \($0)" } ?? "Downloading…"
        case .loading: return "Loading…"
        case .failed(_, let isDownloaded, _): return isDownloaded ? "Model failed to load" : "Download failed"
        }
    }

    /// The problem in full, for General's first row.
    var explanation: String {
        switch self {
        case .accessibilityOff: return "Accessibility is off. Dictation can't start without it."
        case .noModel: return "No dictation model chosen."
        case .needsKey(let model, let provider): return "\(model) needs \(provider.apiKeyPhrase)."
        case .notDownloaded(let model): return "\(model) isn't downloaded."
        case .downloading(let model, let fraction, let megabytes):
            return "Downloading \(model) · \(Self.amount(fraction: fraction, megabytes: megabytes)). You can dictate once it's done."
        case .loading(let model):
            return "Loading \(model). You can dictate once it's done."
        case .failed(let model, let isDownloaded, let reason):
            let what = "\(model) couldn't be \(isDownloaded ? "loaded" : "downloaded")."
            return [what, reason].compactMap { $0 }.joined(separator: " ")
        }
    }

    /// "42% of 470 MB", or "470 MB" before any of it has arrived.
    static func amount(fraction: Double, megabytes: Int) -> String {
        let size = FailureCardCopy.sizeText(megabytes: megabytes)
        return FailureCardCopy.percent(fraction).map { "\($0) of \(size)" } ?? size
    }
}
