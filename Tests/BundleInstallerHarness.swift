import Foundation

struct BundleInstallerHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw BundleInstallerHarnessFailure(description: message) }
}

private struct Rejected: Error {}

/// Throwaway bundles in a folder of their own, ad-hoc signed: nothing here
/// goes near /Applications.
@main
struct BundleInstallerHarness {
    private static let fm = FileManager.default
    private static let root = fm.temporaryDirectory.appendingPathComponent("bundle-installer-\(UUID().uuidString)")

    static func main() throws {
        defer { try? fm.removeItem(at: root) }
        try installsWhereThereWasNothing()
        try replacesAnOlderCopy()
        try aReadOnlyFileIsNoObstacle()
        try rejectedCopiesChangeNothing()
        try aFailedFinalCheckPutsTheOldOneBack()
        try aFailedCopyLeavesNothing()
        print("Bundle installer harness passed")
    }

    // MARK: - Fixtures

    private static func makeApp(_ version: String, in folder: String) throws -> URL {
        let app = root.appendingPathComponent(folder).appendingPathComponent("Dummy.app")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.copyItem(at: URL(filePath: "/usr/bin/true"), to: macOS.appendingPathComponent("Dummy"))
        let info: NSDictionary = [
            "CFBundleIdentifier": "test.dummy", "CFBundleExecutable": "Dummy", "CFBundleShortVersionString": version,
        ]
        try info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        try BundleInstaller.run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        return app
    }

    private static func destination(_ folder: String) throws -> URL {
        let url = root.appendingPathComponent(folder)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url.appendingPathComponent("Dummy.app")
    }

    private static func version(_ app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    private static func isSigned(_ app: URL) throws {
        try BundleInstaller.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
    }

    private static func isQuarantined(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    private static func contents(of app: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: app.deletingLastPathComponent().path)) ?? []).sorted()
    }

    private static func install(_ source: URL, at app: URL, verify: @escaping (URL) throws -> Void = isSigned) throws {
        try BundleInstaller.swapIn(BundleInstaller.stage(source, for: app, verify: verify), over: app, verify: verify)
    }

    // MARK: - Cases

    private static func installsWhereThereWasNothing() throws {
        let source = try makeApp("2.0", in: "download")
        try BundleInstaller.run("/usr/bin/xattr", ["-wr", "com.apple.quarantine", "0081;00000000;Safari;", source.path])
        try expect(isQuarantined(source), "the fixture is marked as downloaded")
        let app = try destination("fresh")
        try install(source, at: app)
        try expect(version(app) == "2.0", "the app is installed")
        try expect(contents(of: app) == ["Dummy.app"], "with nothing left beside it: \(contents(of: app))")
        for path in ["", "Contents/Info.plist", "Contents/MacOS/Dummy"] {
            try expect(!isQuarantined(app.appendingPathComponent(path)), "the copy isn't quarantined: \(path)")
        }
        try expect(isQuarantined(source), "the download is untouched")
    }

    private static func replacesAnOlderCopy() throws {
        let app = try makeApp("1.0", in: "older")
        try install(makeApp("2.0", in: "newer"), at: app)
        try expect(version(app) == "2.0", "the older copy is replaced")
        try expect(contents(of: app) == ["Dummy.app"], "and its backup is gone: \(contents(of: app))")
    }

    /// `xattr` fails over one, and an update must not.
    private static func aReadOnlyFileIsNoObstacle() throws {
        let source = try makeApp("2.0", in: "readonly")
        let file = source.appendingPathComponent("Contents/Info.plist")
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        let app = try makeApp("1.0", in: "updated")
        try install(source, at: app)
        try expect(version(app) == "2.0", "an app with a read-only file still installs")
    }

    private static func rejectedCopiesChangeNothing() throws {
        let tampered = try makeApp("2.0", in: "tampered")
        try Data("changed".utf8).write(to: tampered.appendingPathComponent("Contents/MacOS/Dummy"))
        let app = try makeApp("1.0", in: "kept")
        do {
            try install(tampered, at: app)
            throw BundleInstallerHarnessFailure(description: "a broken signature is refused")
        } catch is BundleInstaller.Failure {}
        try expect(version(app) == "1.0", "the installed copy stays")
        try expect(contents(of: app) == ["Dummy.app"], "with no rejected copy beside it: \(contents(of: app))")
    }

    private static func aFailedFinalCheckPutsTheOldOneBack() throws {
        let source = try makeApp("2.0", in: "swapped")
        func passesOnlyBeside(_ url: URL) throws {
            if url.pathExtension == "app" { throw Rejected() }
        }
        let app = try makeApp("1.0", in: "restored")
        do {
            try install(source, at: app, verify: passesOnlyBeside)
            throw BundleInstallerHarnessFailure(description: "the installed copy is checked too")
        } catch is Rejected {}
        try expect(version(app) == "1.0", "the old copy is put back")
        try isSigned(app)
        try expect(contents(of: app) == ["Dummy.app"], "and nothing stays beside it: \(contents(of: app))")

        let empty = try destination("emptied")
        do {
            try install(source, at: empty, verify: passesOnlyBeside)
            throw BundleInstallerHarnessFailure(description: "checked where there was nothing as well")
        } catch is Rejected {}
        try expect(contents(of: empty).isEmpty, "a copy that failed its check doesn't stay installed")
    }

    private static func aFailedCopyLeavesNothing() throws {
        let app = try makeApp("1.0", in: "uncopied")
        do {
            try install(root.appendingPathComponent("missing/Dummy.app"), at: app)
            throw BundleInstallerHarnessFailure(description: "a source that isn't there is an error")
        } catch is BundleInstaller.Failure {}
        try expect(version(app) == "1.0" && contents(of: app) == ["Dummy.app"], "the installed copy stays as it was")
    }
}
