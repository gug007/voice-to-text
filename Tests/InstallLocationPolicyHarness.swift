import Foundation

struct InstallLocationPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private typealias Policy = InstallLocationPolicy

private let ours = "voice-to-text-ai.VoiceToText"

private func copy(_ version: String?, id: String? = ours, running: Bool = false) -> Policy.Copy {
    Policy.Copy(bundleID: id, version: version, isRunning: running)
}

private func expect(
    _ expected: Policy.Decision,
    readOnly: Bool = true,
    normal: Bool = true,
    id: String? = ours,
    shared: Policy.Copy? = nil,
    personal: Policy.Copy? = nil,
    writable: Bool = true,
    _ message: String
) throws {
    var copies: [Policy.Folder: Policy.Copy] = [:]
    copies[.shared] = shared
    copies[.personal] = personal
    let decision = Policy.decide(
        isOnReadOnlyVolume: readOnly,
        isNormalLaunch: normal,
        runningBundleID: id,
        runningVersion: "0.3.25",
        copies: copies,
        sharedIsWritable: writable
    )
    guard decision == expected else {
        throw InstallLocationPolicyHarnessFailure(description: "\(message): \(decision)")
    }
}

@main
struct InstallLocationPolicyHarness {
    static func main() throws {
        try expect(.stay, readOnly: false, "an app in a lasting place is never asked about")
        try expect(.stay, readOnly: false, shared: copy("0.3.20"), "whatever else is installed")
        try expect(.stay, normal: false, "nothing asks at login or on a background launch")

        try expect(.move(to: .shared, replacing: false), "from the disk image, nothing installed")
        try expect(.move(to: .personal, replacing: false), writable: false, "no rights to /Applications: the user's own")

        try expect(.openInstalled(.shared), shared: copy("0.3.25"), "the same version is installed")
        try expect(.openInstalled(.shared), shared: copy("0.4.0"), "a newer one is never replaced")
        try expect(.openInstalled(.shared), shared: copy("0.3.25", running: true), "open already or not")
        try expect(.openInstalled(.shared), shared: copy("0.3.25"), writable: false, "opening needs no rights")
        try expect(.openInstalled(.personal), personal: copy("0.3.25"), "installed in the home folder")
        try expect(.openInstalled(.personal), shared: copy("0.3.1"), personal: copy("0.3.25"), "the current copy of two")

        try expect(.move(to: .shared, replacing: true), shared: copy("0.3.9"), "an older copy is replaced")
        try expect(.move(to: .shared, replacing: true), shared: copy(nil), "so is one whose version can't be read")
        try expect(.move(to: .personal, replacing: true), personal: copy("0.3.9"), "where it is, not beside it in the other folder")
        try expect(.move(to: .personal, replacing: true), personal: copy("0.3.9"), writable: false, "the home folder needs no rights")
        try expect(.drag(otherCopyIsOpen: true), shared: copy("0.3.9", running: true), "a running copy isn't swapped out from under itself")
        try expect(.drag(otherCopyIsOpen: false), shared: copy("0.3.9"), writable: false, "an older copy only an administrator can replace")

        try expect(.drag(otherCopyIsOpen: false), shared: copy("1.0", id: "com.example.other"), "another app by that name is left alone")
        try expect(.drag(otherCopyIsOpen: false), shared: copy("1.0", id: nil), "and so is something that isn't an app")
        try expect(.drag(otherCopyIsOpen: false), personal: copy("1.0", id: "com.example.other"), writable: false, "in the home folder too")
        try expect(.move(to: .shared, replacing: false), personal: copy("1.0", id: "com.example.other"), "one in the other folder is no obstacle")
        try expect(.drag(otherCopyIsOpen: false), id: nil, shared: copy("0.3.25", id: nil), "no identifier matches nothing")
        print("Install location policy harness passed")
    }
}
