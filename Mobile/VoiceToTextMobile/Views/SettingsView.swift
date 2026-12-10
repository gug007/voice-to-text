import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draftKey = ""
    @State private var keyError: String?
    @State private var confirmDeleteModel = false
    @AppStorage(Insights.autoSummarizeKey) private var summarizeNewRecordings = false
    @AppStorage(Recorder.microphoneKey) private var microphone = MicrophonePreference.automatic
    @AppStorage(Recorder.resumeAfterInterruptionsKey) private var resumeAfterInterruptions = true

    var body: some View {
        let transcriber = Transcriber.shared
        let keys = OpenAIKeyStore.shared
        let library = Library.shared

        NavigationStack {
            Form {
                Section {
                    LabeledContent("Parakeet TDT v3", value: modelStatus(transcriber.modelState))
                    switch transcriber.modelState {
                    case .preparing(let fraction, let message):
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: min(max(fraction, 0), 1))
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                    case .failed(let message):
                        Text(message).font(.footnote).foregroundStyle(Palette.live)
                        Button("Try again") { transcriber.prepareModel() }
                    case .missing where !Transcriber.isModelDownloaded:
                        Button("Download (about \(Transcriber.approxDownloadMB) MB)") { transcriber.prepareModel() }
                    default:
                        Button("Delete model", role: .destructive) { confirmDeleteModel = true }
                            .disabled(transcriber.activeID != nil)
                    }
                } header: {
                    Text("Speech model")
                } footer: {
                    Text("Transcribes on this \(ThisDevice.name) in 25 European languages. Your audio never leaves the device.")
                }

                recordingSection

                Section {
                    if let suffix = keys.suffix {
                        LabeledContent("API key", value: "•••• \(suffix)")
                        keyStatus(keys)
                        LabeledContent("Model", value: OpenAIChat.modelId)
                        Toggle(isOn: $summarizeNewRecordings) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Summarize new recordings")
                                Text("Summary and Action Items, for recordings over a minute")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(Palette.ready)
                        Button("Remove key", role: .destructive) { keys.clear() }
                    } else {
                        HStack(spacing: 10) {
                            SecureField("sk-…", text: $draftKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .disabled(keys.isChecking)
                            if draftKey.isEmpty {
                                PasteButton(payloadType: String.self) { strings in
                                    let pasted = strings.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                    Task { @MainActor in
                                        draftKey = pasted
                                        keyError = nil
                                    }
                                }
                                .labelStyle(.titleAndIcon)
                                .buttonBorderShape(.capsule)
                                .controlSize(.small)
                            }
                        }
                        Button {
                            Task { await saveKey() }
                        } label: {
                            if keys.isChecking {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Checking with OpenAI…")
                                }
                            } else {
                                Text("Save key")
                            }
                        }
                        .disabled(draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || keys.isChecking)
                        if let keyError {
                            Label(keyError, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(Palette.live)
                        }
                    }
                } header: {
                    Text("OpenAI")
                } footer: {
                    Text(openAIFooter(hasKey: keys.hasKey))
                }

                MacSettingsSection()

                Section("Storage") {
                    LabeledContent("Recordings", value: "\(library.visibleEntries.count)")
                    LabeledContent(
                        "Space used",
                        value: ByteCountFormatter.string(fromByteCount: library.diskUsageBytes, countStyle: .file)
                    )
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: loginPage) { page in
                SafariView(url: page.url) { MacRemote.shared.cancelSignIn() }
                    .ignoresSafeArea()
            }
            .confirmationDialog("Delete the speech model?", isPresented: $confirmDeleteModel, titleVisibility: .visible) {
                Button("Delete model", role: .destructive) { transcriber.deleteModel() }
            } message: {
                Text("Recordings are kept. Transcribing again needs a new download.")
            }
        }
    }

    private var recordingSection: some View {
        let device = ThisDevice.name
        return Section {
            Picker("Microphone", selection: $microphone) {
                ForEach(MicrophonePreference.allCases, id: \.self) { preference in
                    Text(MicrophoneRouting.title(preference, on: device)).tag(preference)
                }
            }
            Toggle(isOn: $resumeAfterInterruptions) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Resume after interruptions")
                    Text("Carries on after a call, with a mark at the gap")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Palette.ready)
        } header: {
            Text("Recording")
        } footer: {
            Text(microphoneFooter(device: device))
        }
    }

    private func microphoneFooter(device: String) -> String {
        let choice = switch microphone {
        case .automatic: "Automatic records from AirPods or another headset when one is connected."
        case .builtIn: "Records from this \(device)'s own microphone, even with AirPods connected."
        }
        return choice + " You can switch microphones while recording."
    }

    private var loginPage: Binding<LoginPage?> {
        Binding(
            get: {
                if case .needsLogin(let url) = MacRemote.shared.tailnet.state { return LoginPage(url: url) }
                return nil
            },
            set: { page in
                if page == nil, case .needsLogin = MacRemote.shared.tailnet.state { MacRemote.shared.cancelSignIn() }
            }
        )
    }

    private func saveKey() async {
        let refusal = await OpenAIKeyStore.shared.save(draftKey)
        keyError = refusal
        if refusal == nil { draftKey = "" }
    }

    private func openAIFooter(hasKey: Bool) -> String {
        let base = "Only Summary and Action Items use this key. They send the transcript text to OpenAI and are billed to your account. The key is kept in this \(ThisDevice.name)'s Keychain."
        guard hasKey, summarizeNewRecordings else { return base }
        return base + " With Summarize new recordings on, each new transcript is sent as soon as it's made."
    }

    @ViewBuilder
    private func keyStatus(_ keys: OpenAIKeyStore) -> some View {
        if keys.isChecking {
            HStack(spacing: 8) {
                ProgressView()
                Text("Checking with OpenAI…").foregroundStyle(.secondary)
            }
        } else if let check = keys.check {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                switch check {
                case .works:
                    Label {
                        Text("Key works")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.ready)
                    }
                case .rejected(let message), .problem(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Palette.live)
                case .unchecked(let message):
                    Label(message, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if check != .works {
                    Spacer(minLength: 4)
                    Button("Check again") { Task { await keys.recheck() } }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
        } else {
            Button("Check key") { Task { await keys.recheck() } }
        }
    }

    private func modelStatus(_ state: Transcriber.ModelState) -> String {
        switch state {
        case .ready: return "Ready"
        case .preparing: return "Preparing"
        case .failed: return "Failed"
        case .missing: return Transcriber.isModelDownloaded ? "On this \(ThisDevice.name)" : "Not downloaded"
        }
    }
}
