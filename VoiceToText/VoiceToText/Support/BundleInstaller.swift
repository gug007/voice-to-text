import Foundation

/// Puts a verified copy of an app bundle in place of another, or where there
/// was none, without a moment in which a failure leaves no app: the copy is
/// made beside its destination, checked, renamed over it, and checked again.
/// The updater and the move to Applications share it.
///
/// Foundation-only and `nonisolated`: it blocks on `ditto` and runs off the
/// main actor, and the harness runs it on throwaway bundles.
nonisolated enum BundleInstaller {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Beside the app, on the same volume so the swap is a rename.
    static func stagingURL(for app: URL) -> URL {
        app.appendingPathExtension("new")
    }

    /// Where the swap keeps the old bundle until the new one passes its check.
    static func backupURL(for app: URL) -> URL {
        app.appendingPathExtension("old")
    }

    /// Copies `source` beside `app` and checks the copy, the exact bytes the
    /// swap installs. The quarantine mark comes off: with it, macOS would run
    /// the installed app from a hidden read-only copy again. In a step of its
    /// own, because `ditto --noqtn` still copies it with the other attributes,
    /// and one that may fail: `xattr` does over a single read-only file, marked
    /// or not, and an update must not be refused for that.
    static func stage(_ source: URL, for app: URL, verify: (URL) throws -> Void) throws -> URL {
        let fm = FileManager.default
        let staging = stagingURL(for: app)
        try? fm.removeItem(at: staging)
        do {
            try run("/usr/bin/ditto", [source.path, staging.path])
            _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staging.path])
            try verify(staging)
        } catch {
            // A partial copy or a rejected bundle never stays beside the app.
            try? fm.removeItem(at: staging)
            throw error
        }
        return staging
    }

    /// Swaps the staged copy in over `app`, keeping the old one as a backup
    /// until the installed bundle passes the check again: the copy sat in a
    /// user-writable folder after its check, and `replaceItemAt` moves whatever
    /// is at that path by then. A failure puts the old bundle back.
    static func swapIn(_ staged: URL, over app: URL, verify: (URL) throws -> Void) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: app.path) else {
            do {
                try fm.moveItem(at: staged, to: app)
            } catch {
                try? fm.removeItem(at: staged)
                throw error
            }
            do {
                try verify(app)
            } catch {
                try? fm.removeItem(at: app)
                throw error
            }
            return
        }

        let backup = backupURL(for: app)
        do {
            _ = try fm.replaceItemAt(
                app,
                withItemAt: staged,
                backupItemName: backup.lastPathComponent,
                options: .withoutDeletingBackupItem
            )
        } catch {
            try? fm.removeItem(at: staged)
            // Should the swap have failed halfway, never leave the app missing.
            if !fm.fileExists(atPath: app.path), fm.fileExists(atPath: backup.path) {
                try? fm.moveItem(at: backup, to: app)
            }
            throw error
        }

        do {
            try verify(app)
        } catch {
            do {
                _ = try fm.replaceItemAt(app, withItemAt: backup)
            } catch {
                throw Failure(
                    message: "The update failed its final check, and the previous version couldn't be put back. Reinstall VoiceToText by hand."
                )
            }
            throw error
        }
        try? fm.removeItem(at: backup)
    }

    /// Starts a detached helper that waits for this process to exit, then
    /// opens `app`. The child survives our exit because it's re-parented to
    /// launchd. The pid and path arrive as positional arguments ($1, $2), so a
    /// path with quotes or `$` in it can't change what the script runs. False
    /// when the helper couldn't start.
    static func openAfterExit(_ app: URL) -> Bool {
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let script = #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; sleep 0.5; /usr/bin/open "$2""#
        let relaunch = Process()
        relaunch.launchPath = "/bin/bash"
        relaunch.arguments = ["-c", script, "vtt-relaunch", pid, app.path]
        relaunch.standardInput = FileHandle.nullDevice
        relaunch.standardOutput = FileHandle.nullDevice
        relaunch.standardError = FileHandle.nullDevice
        do {
            try relaunch.run()
        } catch {
            return false
        }
        // Give the relaunch helper a moment to start before we die.
        Thread.sleep(forTimeInterval: 0.3)
        return true
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) throws -> String {
        let process = Process()
        process.launchPath = tool
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            throw Failure(message: "\(tool) failed: \(output.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return output
    }
}
