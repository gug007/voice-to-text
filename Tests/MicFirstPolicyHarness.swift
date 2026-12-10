import Foundation

// Compiled with Dictation/MicFirstPolicy.swift.

struct MicFirstPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw MicFirstPolicyHarnessFailure(description: message)
    }
}

private func opensMicFirst(
    cloud: Bool = false,
    streaming: Bool = false,
    onDisk: Bool = true,
    loaded: Bool = false
) -> Bool {
    MicFirstPolicy.opensMicBeforeModel(isCloud: cloud, isStreaming: streaming, isOnDisk: onDisk, isLoaded: loaded)
}

@main
struct MicFirstPolicyHarness {
    static func main() throws {
        try expect(opensMicFirst(), "a local model on disk but not loaded records while it loads")
        try expect(!opensMicFirst(loaded: true), "a loaded model is ready either way: the old order")
        try expect(!opensMicFirst(onDisk: false), "a model still to download keeps the preparing card, not minutes of open mic")
        try expect(!opensMicFirst(cloud: true), "a cloud model has nothing to load")
        try expect(!opensMicFirst(cloud: true, streaming: true), "a live stream needs its session before the first sample")
        try expect(!opensMicFirst(streaming: true), "any streaming engine keeps the old order")
        print("MicFirstPolicyHarness: all checks passed")
    }
}
