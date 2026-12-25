import Foundation

/// What to offer someone who opened the app from the disk image, or from the
/// hidden read-only copy macOS runs a downloaded app from. Both are gone after
/// a restart, and the app can neither open at login nor update itself there.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone;
/// `AppRelocation` looks at the disk and asks.
nonisolated enum InstallLocationPolicy {
    enum Folder: CaseIterable, Sendable {
        /// /Applications, for every user of the Mac.
        case shared
        /// ~/Applications. Where the app goes when this user may not write to
        /// the shared one: no administrator's password now, nor for any update.
        case personal
    }

    /// What already has the app's name in a folder.
    struct Copy: Equatable, Sendable {
        let bundleID: String?
        let version: String?
        let isRunning: Bool
    }

    enum Decision: Equatable, Sendable {
        /// Start as usual.
        case stay
        case openInstalled(Folder)
        /// `replacing` when an older version is there already.
        case move(to: Folder, replacing: Bool)
        /// Not ours to do: explain how to drag it over.
        case drag(otherCopyIsOpen: Bool)
    }

    static func decide(
        isOnReadOnlyVolume: Bool,
        isNormalLaunch: Bool,
        runningBundleID: String?,
        runningVersion: String,
        copies: [Folder: Copy],
        sharedIsWritable: Bool
    ) -> Decision {
        guard isOnReadOnlyVolume, isNormalLaunch else { return .stay }

        let installed = Folder.allCases.compactMap { folder in
            copies[folder].flatMap { copy in
                runningBundleID != nil && copy.bundleID == runningBundleID ? (folder: folder, copy: copy) : nil
            }
        }
        if let current = installed.first(where: { !isOlder($0.copy.version, than: runningVersion) }) {
            return .openInstalled(current.folder)
        }
        if let older = installed.first {
            guard !older.copy.isRunning else { return .drag(otherCopyIsOpen: true) }
            guard older.folder == .personal || sharedIsWritable else { return .drag(otherCopyIsOpen: false) }
            return .move(to: older.folder, replacing: true)
        }
        let folder: Folder = sharedIsWritable ? .shared : .personal
        // Something else by that name is never written over.
        guard copies[folder] == nil else { return .drag(otherCopyIsOpen: false) }
        return .move(to: folder, replacing: false)
    }

    private static func isOlder(_ version: String?, than running: String) -> Bool {
        guard let version else { return true }
        return UpdateEligibility.isNewer(latest: running, current: version)
    }
}
