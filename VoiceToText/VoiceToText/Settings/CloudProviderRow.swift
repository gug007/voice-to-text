import SwiftUI

// MARK: - Provider tiles

extension CloudProvider {
    /// One neutral tile for every provider, told apart by glyph; colour is
    /// left to status. Shared by Models and Actions.
    var tileSymbol: String {
        switch self {
        case .openAI: return "sparkle"
        case .elevenLabs: return "waveform"
        case .groq: return "bolt.fill"
        }
    }

    var tileTint: Color { Palette.inkMuted }

    /// What the key unlocks, in one line, the models counted from the catalog.
    fileprivate var powers: String {
        let count = ModelCatalog.all.filter { $0.backend.cloudProvider == self && $0.isOffered }.count
        let models = count == 1 ? "1 transcription model" : "\(count) transcription models"
        switch self {
        case .openAI: return "\(models) · AI actions, summaries and Ask History"
        case .elevenLabs: return "\(models) · live streaming and speaker labels"
        case .groq: return "\(models) · fast and low cost"
        }
    }

    /// The removal confirmation's message.
    fileprivate var removalConsequence: String {
        switch self {
        case .openAI: return "Its transcription models, AI actions, summaries and Ask History stop working until you add a key again."
        case .elevenLabs: return "Its Scribe models stop working until you add a key again."
        case .groq: return "Its Whisper models stop working until you add a key again."
        }
    }
}

// MARK: - Provider row

/// The first row of a provider's group in Models: tile, name and the state of
/// its key. Connected, it adds Test and a ⋯ menu (Replace Key…, Remove Key…,
/// Get an API Key), with Replace Key… beside Test once the provider has
/// rejected the key, or Add Credit while the account is out of credit. Without
/// a key, the name says what one unlocks and Add API Key… opens the field in
/// place.
struct CloudProviderRow: View {
    let provider: CloudProvider
    /// Hands Remove's Undo to the pane, which shows the toast.
    let onRemoved: (PendingUndo) -> Void

    private static let tileSize: CGFloat = 34

    @Bindable private var checks = CloudKeyChecks.shared
    /// The key field is open, for a first key or a replacement.
    @State private var isEnteringKey = false
    @State private var focusRequest = 0
    @State private var isTesting = false
    @State private var isConfirmingRemoval = false
    /// "Key removed." / "Key restored", until the next change.
    @State private var note: String?
    @Environment(\.openURL) private var openURL
    @Environment(\.motion) private var motion

    private var config: APIKeyProviderConfig { .forProvider(provider) }
    private var hasKey: Bool { provider.hasAPIKey }
    private var keySuffix: String? { provider.apiKeySuffix }
    private var lastCheck: CloudKeyChecks.Check? {
        hasKey ? checks.check(for: provider, keySuffix: keySuffix) : nil
    }
    private var isRejected: Bool { lastCheck?.verdict == .rejected }
    private var isOutOfCredit: Bool { CloudCreditStatus.shared.isOutOfCredit(provider) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            HStack(alignment: .center, spacing: Space.s5) {
                ProviderIconTile(symbol: provider.tileSymbol, tint: provider.tileTint)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(config.providerName)
                        .typo(.headline)
                        .foregroundStyle(Palette.ink)
                    status
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                // It stands where the other groups have their header.
                .accessibilityAddTraits(.isHeader)

                controls
            }

            Group {
                if let lastCheck, !isEnteringKey {
                    checkLine(lastCheck)
                        .transition(.opacity)
                } else if let note {
                    Text(note)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .transition(.opacity)
                }

                if isEnteringKey {
                    keyField
                        .transition(.opacity)
                }
            }
            .padding(.leading, Self.tileSize + Space.s5)
        }
        .settingsRowPadding()
        .settingsAnchor(config.providerName)
        .animation(motion.layout, value: hasKey)
        .onChange(of: hasKey) { _, _ in isEnteringKey = false }
        .onChange(of: SettingsReveal.shared.target) { _, target in
            guard let target, target.opensKeyField, target.anchor == config.providerName, !hasKey else { return }
            enterKey()
        }
        .confirmationDialog(
            "Remove your \(config.providerName) key?",
            isPresented: $isConfirmingRemoval
        ) {
            Button("Remove Key", role: .destructive) { removeKey() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(provider.removalConsequence)
        }
    }

    private var keyField: some View {
        APIKeyEntryView(
            config: config,
            fieldLabel: hasKey ? "New API key" : "API key",
            focusRequest: focusRequest,
            onVerified: { verdict in
                checks.record(verdict, for: provider, keySuffix: config.keySuffix())
            },
            onCancel: closeKeyField,
            onConnected: {
                closeKeyField()
                note = nil
            }
        )
    }

    private func enterKey() {
        note = nil
        focusRequest += 1
        withAnimation(motion.layout) { isEnteringKey = true }
    }

    private func closeKeyField() {
        withAnimation(motion.layout) { isEnteringKey = false }
    }

    // MARK: - Status

    /// The line under the name. "Out of credit" replaces "Connected" once the
    /// provider has refused a take for an empty balance: the key is fine, the
    /// account behind it isn't. A rejected key names itself and leaves the
    /// verdict to its dated line below: a key fixed at the provider shouldn't
    /// read "Rejected" all day. It comes first, as the later news of the two:
    /// a refusal over the balance clears it (`CloudKeyChecks`).
    ///
    /// A missing key warns only when something the user chose runs on it
    /// (`ProviderKeyNeed`), and says what.
    @ViewBuilder
    private var status: some View {
        if hasKey {
            if isRejected {
                Text(withSuffix("API key"))
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
            } else if isOutOfCredit {
                StatusLabel(level: .warning, text: withSuffix(FailureCardCopy.outOfCreditLabel))
            } else {
                StatusLabel(level: .ready, text: withSuffix("Connected"))
            }
        } else {
            Text(provider.powers)
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let reason = ProviderKeyNeed.current(for: provider).statusText {
                StatusLabel(level: .warning, text: reason)
            }
        }
    }

    private func withSuffix(_ text: String) -> String {
        guard let keySuffix else { return text }
        return "\(text) · …\(keySuffix)"
    }

    /// The last verdict on the key. A dictation that was refused it didn't
    /// test anything, so only Test's own says "tested". Test never asks about
    /// the balance, so it is the key that works.
    private func checkLine(_ check: CloudKeyChecks.Check) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let when = Self.relative(check.date, now: context.date)
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                switch check.verdict {
                case .ok:
                    Image(systemName: "checkmark")
                        .foregroundStyle(Palette.signalReady)
                    Text("Key works · tested \(when)")
                case .rejected:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Palette.signalWarn)
                    Text("\(config.providerName) rejected this key · \(check.source == .test ? "tested " : "")\(when).")
                case .failed(let detail):
                    Image(systemName: "questionmark.circle")
                        .foregroundStyle(Palette.inkMuted)
                    Text("Couldn't verify · \(detail) · \(when)")
                }
            }
            .font(Typo.caption)
            .foregroundStyle(Palette.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }

    private static func relative(_ date: Date, now: Date) -> String {
        let elapsed = now.timeIntervalSince(date)
        if elapsed < 60 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }

    // MARK: - Controls

    @ViewBuilder
    private var controls: some View {
        if hasKey {
            manageControls
        } else if !isEnteringKey {
            Button("Add API Key…", action: enterKey)
                .buttonTier(.secondary)
                .fixedSize()
                .help("Paste a key from your \(config.providerName) account")
                .accessibilityLabel("Add \(config.providerName) API key")
        }
    }

    private var manageControls: some View {
        HStack(spacing: Space.s3) {
            if isRejected, !isEnteringKey {
                Button("Replace Key…", action: enterKey)
                    .buttonTier(.primary)
                    .disabled(isTesting)
                    .help("Paste a new \(config.providerName) key")
                    .accessibilityLabel("Replace \(config.providerName) key")
            } else if isOutOfCredit, !isEnteringKey {
                AddCreditButton(provider: provider)
            }
            Button {
                Task { await testStoredKey() }
            } label: {
                if isTesting {
                    HStack(spacing: Space.s3) {
                        ProgressView().controlSize(.mini)
                        Text("Testing…")
                    }
                } else {
                    Text("Test")
                }
            }
            .buttonTier(.secondary)
            .disabled(isTesting || isEnteringKey)
            .help("Check that \(config.providerName) accepts the saved key")

            IconMenu(label: "Replace or remove the \(config.providerName) key") {
                Button("Replace Key…", action: enterKey)
                Button("Remove Key…", role: .destructive) {
                    isConfirmingRemoval = true
                }
                Divider()
                Button("Get an API Key ↗") { openURL(config.getKeyURL) }
            }
            // No removal while a test or a replacement is in flight.
            .disabled(isTesting || isEnteringKey)
        }
        .fixedSize()
    }

    // MARK: - Actions

    private func testStoredKey() async {
        guard !isTesting else { return }
        isTesting = true
        defer { isTesting = false }
        let verdict = await config.verifyStored()
        checks.record(verdict, for: provider, keySuffix: keySuffix)
        note = nil
        AccessibilityNotification.Announcement(Self.announcement(for: verdict, provider: config.providerName)).post()
    }

    private static func announcement(for verdict: APIKeyVerification, provider: String) -> String {
        switch verdict {
        case .ok: return "\(provider) key works."
        case .rejected: return "\(provider) rejected this key."
        case .failed(let detail): return "Couldn't verify the \(provider) key: \(detail)"
        }
    }

    private func removeKey() {
        let removedKey = config.readKey()
        let outOfCreditSince = CloudCreditStatus.shared.flaggedSince(provider)
        let rejection = isRejected ? lastCheck : nil
        config.clear()
        checks.clear(provider)
        isEnteringKey = false
        note = "Key removed."
        guard let removedKey else { return }
        let config = config
        let noteBinding = $note
        onRemoved(PendingUndo(title: "\(config.providerName) key removed") {
            // A key pasted since is the one the user wants now.
            guard !config.hasKey() else { return }
            config.save(removedKey)
            // Saving reads as a new key, which clears an out-of-credit flag;
            // this is the same key, so the flag it had comes back with it.
            if let outOfCreditSince {
                CloudCreditStatus.shared.noteFailure(.quotaExhausted, provider: config.provider, at: outOfCreditSince)
            }
            if let rejection { CloudKeyChecks.shared.restore(rejection, for: config.provider) }
            noteBinding.wrappedValue = Self.restoredMessage(suffix: config.keySuffix())
        })
    }

    private static func restoredMessage(suffix: String?) -> String {
        guard let suffix else { return "Key restored." }
        return "Key restored — ending in …\(suffix)"
    }
}

// MARK: - Add Credit

/// "Add Credit ↗": the way out of "Out of credit", on the provider's own
/// billing page. The label can outlast the top-up: it goes with the next take
/// that works.
struct AddCreditButton: View {
    let provider: CloudProvider
    /// What stopped working, for VoiceOver, where several rows have the button.
    var role: String?

    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            openURL(provider.billingURL)
        } label: {
            HStack(spacing: Space.s1) {
                Text("Add Credit")
                Image(systemName: "arrow.up.right")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .buttonTier(.secondary)
        .fixedSize()
        .help(provider.billingURL.absoluteString)
        .accessibilityLabel(["Add \(provider.displayName) credit", role.map { "for \($0)" }].compactMap { $0 }.joined(separator: " "))
        .accessibilityHint("Opens in your browser")
    }
}
