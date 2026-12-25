import AppKit
import Observation
import OSLog

/// Asks someone who opened the app from the disk image to move it to
/// Applications, before the microphone step and before a model is downloaded:
/// while `isPending` nothing else of the app has started. The question is
/// `InstallLocationPolicy`'s; this looks at the disk, asks and copies.
@Observable
@MainActor
final class AppRelocation {
    static let shared = AppRelocation()

    /// The disk image, or the copy macOS runs a downloaded app from (App
    /// Translocation). That one is a read-only mount as well, but its path is
    /// the sign everyone goes by, so it counts whatever the volume says.
    nonisolated static let isOnReadOnlyVolume: Bool = {
        let app = Bundle.main.bundleURL
        if app.path.contains("/AppTranslocation/") { return true }
        return (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
    }()

    /// Launched from a read-only volume, and what to do about it not settled.
    private(set) var isPending: Bool
    private(set) var isMoving = false

    private init() {
        #if DEBUG
        isPending = false
        #else
        isPending = Self.isOnReadOnlyVolume
        #endif
    }

    /// Settles where the app runs from. True when it should quit: the copy in
    /// Applications opens as soon as it has.
    func handsOver(isNormalLaunch: Bool) async -> Bool {
        let decision = InstallLocationPolicy.decide(
            isOnReadOnlyVolume: Self.isOnReadOnlyVolume,
            isNormalLaunch: isNormalLaunch,
            runningBundleID: Bundle.main.bundleIdentifier,
            runningVersion: AppUpdater.shared.currentVersion,
            copies: installedCopies,
            sharedIsWritable: FileManager.default.isWritableFile(atPath: Self.directory(.shared).path)
        )
        AppLog.app.notice("Running from a read-only volume: \(String(describing: decision), privacy: .public)")

        switch decision {
        case .stay:
            break
        case .openInstalled(let folder):
            if askToOpenInstalled(), BundleInstaller.openAfterExit(Self.destination(in: folder)) { return true }
        case .move(let folder, let replacing):
            guard askToMove(to: folder, replacing: replacing) else { break }
            if await move(to: Self.destination(in: folder)) { return true }
            explainDragging(title: "VoiceToText couldn't be moved", otherCopyIsOpen: false)
        case .drag(let otherCopyIsOpen):
            explainDragging(title: "Move VoiceToText to Applications", otherCopyIsOpen: otherCopyIsOpen)
        }
        isPending = false
        return false
    }

    private func move(to destination: URL) async -> Bool {
        isMoving = true
        defer { isMoving = false }
        do {
            try await Task.detached(priority: .userInitiated) { try Self.install(at: destination) }.value
        } catch {
            AppLog.app.error("Couldn't move the app to Applications: \(error.localizedDescription, privacy: .public)")
            return false
        }
        return BundleInstaller.openAfterExit(destination)
    }

    private nonisolated static func install(at destination: URL) throws {
        guard let identity = CodeSigning.runningIdentity() else {
            throw BundleInstaller.Failure(message: "This build has no signature to check the copy against")
        }
        let verify = { (url: URL) in
            guard let failure = CodeSigning.validationFailure(ofBundleAt: url, against: identity) else { return }
            throw BundleInstaller.Failure(message: failure)
        }
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let staged = try BundleInstaller.stage(Bundle.main.bundleURL, for: destination, verify: verify)
        try BundleInstaller.swapIn(staged, over: destination, verify: verify)
    }

    // MARK: - What is there

    private static func directory(_ folder: InstallLocationPolicy.Folder) -> URL {
        switch folder {
        case .shared: return URL(filePath: "/Applications", directoryHint: .isDirectory)
        case .personal: return URL.homeDirectory.appending(path: "Applications", directoryHint: .isDirectory)
        }
    }

    private static func destination(in folder: InstallLocationPolicy.Folder) -> URL {
        directory(folder).appendingPathComponent(Bundle.main.bundleURL.lastPathComponent)
    }

    private var installedCopies: [InstallLocationPolicy.Folder: InstallLocationPolicy.Copy] {
        var copies: [InstallLocationPolicy.Folder: InstallLocationPolicy.Copy] = [:]
        for folder in InstallLocationPolicy.Folder.allCases {
            let url = Self.destination(in: folder)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
            copies[folder] = InstallLocationPolicy.Copy(
                bundleID: info?["CFBundleIdentifier"] as? String,
                version: info?["CFBundleShortVersionString"] as? String,
                isRunning: NSWorkspace.shared.runningApplications.contains {
                    $0.bundleURL?.standardizedFileURL.path == url.path
                }
            )
        }
        return copies
    }

    // MARK: - Asking

    private func askToMove(to folder: InstallLocationPolicy.Folder, replacing: Bool) -> Bool {
        var text = "VoiceToText is running from the download. Once moved, it stays after a restart, opens at login and can update itself."
        if replacing { text += " It replaces the older version there." }
        if folder == .personal { text += " It goes into the Applications folder in your home folder." }
        return ask("Move VoiceToText to Applications?", text, action: "Move to Applications")
    }

    private func askToOpenInstalled() -> Bool {
        ask(
            "VoiceToText is already in Applications",
            "You opened the copy in the download, which is gone after a restart. The installed one stays and can update itself.",
            action: "Open the Installed Copy"
        )
    }

    private func explainDragging(title: String, otherCopyIsOpen: Bool) {
        let drag = "rag VoiceToText from the disk image to your Applications folder, then open it from there."
        let opensFolder = ask(
            title,
            otherCopyIsOpen
                ? "An older copy of VoiceToText is open. Quit it, then d\(drag)"
                : "D\(drag)",
            action: "Open Applications Folder"
        )
        if opensFolder { NSWorkspace.shared.open(Self.directory(.shared)) }
    }

    private func ask(_ title: String, _ text: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
