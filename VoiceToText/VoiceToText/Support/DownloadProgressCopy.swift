import Foundation

/// How Settings writes a running download, of a model or of an update:
/// "Downloading, 25%". A model still has to be loaded once it has arrived,
/// which nothing measures: "Loading…".
nonisolated enum DownloadProgressCopy {
    static func text(fraction: Double) -> String {
        let known = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        return "Downloading, \(Int(known * 100))%"
    }

    static let loading = "Loading…"
}
