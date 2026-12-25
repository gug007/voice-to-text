import Foundation

/// Keeps the speech model, which can be downloaded again, out of iCloud and
/// computer backups.
nonisolated enum ModelBackup {
    static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    }

    /// Marks `FluidAudio`, the folder FluidAudio keeps its `Models` folder in,
    /// creating it so a download that is cut off is covered too. The mark is
    /// on the outer folder because deleting the model removes the inner one.
    /// Never on `applicationSupport` itself: the recordings are in it, and
    /// they belong in the backup.
    static func exclude(in applicationSupport: URL = applicationSupport) {
        var folder = applicationSupport.appendingPathComponent("FluidAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
}
