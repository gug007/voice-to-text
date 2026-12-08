import SwiftUI

/// The call prompt, as the conversation card shows it while no conversation
/// records: the app that took the microphone and the offer, over Not now and
/// Record — Record in the primary slot, where Stop & Transcribe stands once
/// the card is recording. Two fixed-height sections, so the card is exactly
/// `HUDMetrics.callPromptCardSize`.
struct CallPromptContent: View {
    let prompt: CallPrompt
    var onRecord: () -> Void = {}
    var onNotNow: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: HUDMetrics.gap) {
            header
                .frame(height: HUDMetrics.callPromptTextHeight, alignment: .topLeading)
            controls
                .frame(height: HUDMetrics.controlRowHeight)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s4) {
            if let icon = prompt.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    // One control tall.
                    .frame(width: HUDMetrics.controlRowHeight, height: HUDMetrics.controlRowHeight)
                    // A rim so a dark icon keeps its silhouette on dark glass.
                    .shadow(color: Palette.iconEdge, radius: 1, x: 0, y: 0.5)
                    // A browser call's title doesn't name the browser, so
                    // there the icon speaks; a call app's title already
                    // says its name.
                    .accessibilityLabel(prompt.app.name)
                    .accessibilityHidden(prompt.app.kind == .callApp)
            }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(prompt.title)
                    .typo(.headline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(CallPrompt.caption)
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(2, reservesSpace: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        HStack(spacing: Space.s4) {
            Spacer(minLength: Space.s4)
            HUDButton(title: "Not now", role: .secondary, action: onNotNow)
                .fixedSize()
                .disabled(prompt.isStarting)
                .help("Don't ask again until \(prompt.app.name) stops using the microphone")
                .accessibilityHint("Closes this until \(prompt.app.name) stops using the microphone")
            if prompt.isStarting {
                // Record's exact footprint, spinning while the conversation
                // starts: nothing slides under the pointer that just clicked.
                HUDBusySlot(status: "Starting the recording", accessibilityLabel: "Starting the recording") {
                    recordButton
                }
            } else {
                recordButton
            }
        }
    }

    private var recordsScreen: Bool { ConversationVideoSetting.isOn }

    private var recordButton: some View {
        HUDButton(title: "Record", systemImage: "record.circle", role: .primary, action: onRecord)
            .fixedSize()
            .help("Record this call as a conversation: \(recordsScreen ? "your screen, your mic" : "your mic") and everything you hear")
            .accessibilityHint("Starts recording a conversation: \(recordsScreen ? "your screen, your microphone" : "your microphone") and the call's audio")
    }
}
