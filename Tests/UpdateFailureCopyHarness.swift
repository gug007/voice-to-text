import Foundation

struct UpdateFailureCopyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ actual: String, _ expected: String) throws {
    if actual != expected {
        throw UpdateFailureCopyHarnessFailure(description: "expected \"\(expected)\", got \"\(actual)\"")
    }
}

@main
struct UpdateFailureCopyHarness {
    static func main() throws {
        try expect(
            UpdateFailureCopy.install(version: "0.3.27", reason: "The network connection was lost."),
            "Couldn't install 0.3.27. The network connection was lost."
        )
        // The updater's own reasons don't all end in a full stop.
        try expect(
            UpdateFailureCopy.install(version: "0.3.27", reason: "The update could not be mounted\n"),
            "Couldn't install 0.3.27. The update could not be mounted."
        )
        try expect(UpdateFailureCopy.install(version: "0.3.27", reason: ""), "Couldn't install 0.3.27.")
        try expect(
            UpdateFailureCopy.check(reason: "The request timed out.", lastChecked: nil),
            "Couldn't check for updates. The request timed out."
        )
        try expect(
            UpdateFailureCopy.check(reason: "The request timed out.", lastChecked: "2 hr ago"),
            "Couldn't check for updates. The request timed out. Last checked 2 hr ago."
        )
        print("Update failure copy harness passed")
    }
}
