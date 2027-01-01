import Foundation

struct RemoteClientHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw RemoteClientHarnessFailure(description: message)
    }
}

@main
struct RemoteClientHarness {
    static func main() throws {
        let suite = "remote-client-harness-\(ProcessInfo.processInfo.processIdentifier)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            throw RemoteClientHarnessFailure(description: "no defaults to test with")
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        try expect(RemoteClient.stored(in: defaults) == nil, "no phone has connected yet")

        let phone = RemoteClient(name: "Anna's iPhone", at: Date(timeIntervalSince1970: 1_798_700_000))
        RemoteClient.store(phone, in: defaults)
        try expect(RemoteClient.stored(in: defaults) == phone, "the name and the time read back")
        let kept = defaults.persistentDomain(forName: suite) ?? [:]
        try expect(Set(kept.keys) == [RemoteClient.nameKey, RemoteClient.dateKey], "and nothing else is kept: \(kept.keys)")

        let later = RemoteClient(name: "Ben's iPhone", at: phone.at.addingTimeInterval(60))
        RemoteClient.store(later, in: defaults)
        try expect(RemoteClient.stored(in: defaults) == later, "the last phone replaces the one before")

        RemoteClient.store(nil, in: defaults)
        try expect(RemoteClient.stored(in: defaults) == nil, "signing out forgets it")
        try expect((defaults.persistentDomain(forName: suite) ?? [:]).isEmpty, "and leaves nothing behind")

        defaults.set("Anna's iPhone", forKey: RemoteClient.nameKey)
        try expect(RemoteClient.stored(in: defaults) == nil, "a name without its time is not worth showing")
        print("Remote client harness passed")
    }
}
