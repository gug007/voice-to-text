import AppKit
import SwiftUI

/// "Already allowed?" with the button that reopens the app: macOS gives a
/// running app some permissions only after a relaunch.
struct RelaunchOffer: View {
    var body: some View {
        // An action, so a small bordered button rather than a link.
        HStack(spacing: Space.s3) {
            Text("Already allowed?")
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
            Button("Relaunch VoiceToText", action: relaunch)
                .buttonTier(.secondary)
                .controlSize(.small)
                .help("Quits and reopens VoiceToText so it sees the new permission.")
                .accessibilityHint("Quits and reopens the app")
        }
    }

    private func relaunch() {
        let bundlePath = Bundle.main.bundlePath
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let script = #"while kill -0 "$1" 2>/dev/null; do sleep 0.1; done; /usr/bin/open "$2""#
        let helper = Process.launchedProcess(
            launchPath: "/bin/sh", arguments: ["-c", script, "relaunch", pid, bundlePath]
        )
        NSApp.terminate(nil)
        // Only reached when the quit was cancelled, over a transcript still
        // running: the next quit is then a quit, not a relaunch.
        helper.terminate()
    }
}
