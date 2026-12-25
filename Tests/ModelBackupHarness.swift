import Foundation

struct ModelBackupHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ModelBackupHarnessFailure(description: message)
    }
}

@main
struct ModelBackupHarness {
    static func main() throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-backup-harness-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }
        let recording = support.appendingPathComponent("History/a.wav")
        try write(recording)
        try write(support.appendingPathComponent("VoiceToText/History/a.wav"))
        try write(support.appendingPathComponent("Tailscale/state"))

        ModelBackup.exclude(in: support)
        try expect(excluded(support, "FluidAudio"), "marked before the first download")

        let model = support.appendingPathComponent("FluidAudio/Models/parakeet/model.bin")
        try write(model)
        ModelBackup.exclude(in: support)
        try expect(FileManager.default.fileExists(atPath: model.path), "a model already there is left alone")
        try FileManager.default.removeItem(at: support.appendingPathComponent("FluidAudio/Models"))
        try write(model)
        try expect(excluded(support, "FluidAudio"), "still marked after the model was deleted and downloaded again")

        for kept in ["", "History", "History/a.wav", "VoiceToText", "VoiceToText/History", "Tailscale"] {
            try expect(!excluded(support, kept), "\(kept.isEmpty ? "Application Support" : kept) stays in the backup")
        }

        ModelBackup.exclude(in: recording)
        try expect(FileManager.default.fileExists(atPath: recording.path), "a folder that can't be made is ignored")
        print("Model backup harness passed")
    }

    private static func write(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("data".utf8).write(to: url)
    }

    private static func excluded(_ support: URL, _ path: String) -> Bool {
        let url = path.isEmpty ? support : support.appendingPathComponent(path)
        return (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true
    }
}
