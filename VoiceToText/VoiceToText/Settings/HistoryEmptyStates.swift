import SwiftUI

/// History before its first recording: the dictation shortcut as the user has
/// it set, what it does, and the two other ways to fill the list.
struct HistoryEmptyState: View {
    /// "Save new dictations". Off, a dictation is pasted and not kept, and the
    /// row above this offers to turn it back on.
    let savesDictations: Bool

    @Bindable private var hotkeys = HotkeyStore.shared
    /// Whether macOS gave the app the shortcut. Polled: `HotkeyManager`
    /// publishes registration imperatively, a moment after launch or a change.
    @State private var isRegistered = HotkeyManager.shared.isRegistered

    var body: some View {
        VStack(spacing: Space.s4) {
            if isRegistered {
                Keycap(keys: hotkeys.binding.displayKeys)
                    .padding(.bottom, Space.s2)
            }
            Text(title)
                .typo(.title)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(message)
                .typo(.body)
                .foregroundStyle(Palette.inkMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s4) { buttons }
                VStack(spacing: Space.s4) { buttons }
            }
            .buttonTier(.secondary)
            .padding(.top, Space.s2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .accessibilityElement(children: .contain)
        .task {
            while !Task.isCancelled {
                isRegistered = HotkeyManager.shared.isRegistered
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var title: String {
        guard isRegistered else { return "No recordings yet" }
        switch hotkeys.mode {
        case .toggle: return "Press it in any app and start talking"
        case .hold: return "Hold it in any app while you talk"
        }
    }

    private var message: String {
        guard isRegistered else {
            let shortcut = Keycap.spokenName(for: hotkeys.binding.displayKeys)
            return "\(shortcut), your dictation shortcut, isn't working right now. Set another, or see Permissions in General."
        }
        return savesDictations
            ? "What you say is pasted there and kept here."
            : "What you say is pasted there. It isn't kept here while saving is off."
    }

    @ViewBuilder
    private var buttons: some View {
        if !isRegistered {
            Button("Set a Shortcut…") { SettingsRouter.shared.pendingSection = .hotkey }
                .help("Open the Shortcut pane")
        }
        Button {
            SettingsRouter.shared.pendingSection = .meetings
        } label: {
            Label("Record a Conversation", systemImage: "person.2.wave.2")
        }
        .help("Open Conversations, where you can record a call or a meeting")
        Button {
            MediaFileImport.chooseAndImport(revealsFailure: true)
        } label: {
            Label("Transcribe a File…", systemImage: "waveform.badge.plus")
        }
        .disabled(!MediaFileImport.isAvailable)
        .help("Transcribe an audio or video file already on this Mac")
    }
}

/// A search that found nothing. Search matches words, so the same words are
/// offered to Ask, with what asking sends said before the click.
struct HistoryNoMatchesState: View {
    let query: String
    /// The filters had hidden recordings before the search looked.
    let isFiltered: Bool
    /// False when no recording has a transcript Ask could read.
    let offersAsk: Bool
    let onAsk: () -> Void
    let onClear: () -> Void

    var body: some View {
        LibraryEmptyState(
            systemImage: "magnifyingglass",
            title: "No results for “\(query)”",
            message: message
        ) {
            VStack(spacing: Space.s5) {
                HStack(spacing: Space.s4) {
                    if offersAsk {
                        Button(action: onAsk) {
                            Label(HistoryQuestion.offerTitle(for: query), systemImage: "sparkles")
                        }
                        .buttonTier(.primary)
                    }
                    Button("Clear Search", action: onClear)
                        .buttonTier(.secondary)
                }
                if offersAsk {
                    Text(hasKey ? HistoryAsk.disclosure : HistoryAsk.missingKeyMessage)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 360)
                }
            }
        }
    }

    private var hasKey: Bool { TranscriptInsightGenerator.shared.hasAPIKey }

    private var message: String {
        switch (isFiltered, offersAsk) {
        case (true, true): return "Searched only the recordings your filters show. Ask reads all of them for an answer."
        case (true, false): return "Searched only the recordings your filters show."
        case (false, true): return "Search looks for exact words. Ask reads your recordings for an answer."
        case (false, false): return "Search looks at transcripts, speaker names, the app, the model and the date."
        }
    }
}
