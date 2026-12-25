import AppKit
import SwiftUI

// MARK: - Model

/// History's Ask: one question about every recording. The search runs here;
/// the few passages it picks (`HistoryQuestion`) go to OpenAI with the
/// question over the same key and call as a row's Ask AI
/// (`TranscriptInsightGenerator.send`). Owned by the History pane, so closing
/// the sheet to follow a citation keeps the answer for the next citation.
@Observable
@MainActor
final class HistoryAsk {
    enum Phase: Equatable {
        case idle
        /// No recording matched; nothing was sent.
        case noMatches
        /// No OpenAI key; nothing was sent.
        case missingKey
        /// Choosing passages, then waiting for OpenAI.
        case asking
        case answered(HistoryQuestion.Answer)
        /// The user stopped waiting. The request may still have been billed.
        case cancelled
        case failed(String)
    }

    var question = ""
    private(set) var phase: Phase = .idle
    /// The question the excerpts and the answer belong to.
    private(set) var askedQuestion = ""
    /// Exactly what was sent, numbered as the answer cites it.
    private(set) var excerpts: [HistoryQuestion.Excerpt] = []

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Bumped per question, so a late reply to an earlier one is dropped.
    @ObservationIgnored private var generation = 0

    var isAsking: Bool { phase == .asking }

    /// Still choosing passages; nothing has gone out yet.
    var isSearching: Bool { isAsking && excerpts.isEmpty }

    var canAsk: Bool {
        !isAsking && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Searches `entries` and, when something matches and there is a key,
    /// sends the question with the best passages. The search runs off the
    /// main actor: it reads every transcript, and a library of long
    /// conversations is megabytes of text.
    func ask(in entries: [RecordingHistoryEntry]) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAsking else { return }
        generation += 1
        askedQuestion = question
        excerpts = []
        guard TranscriptInsightGenerator.shared.hasAPIKey else {
            phase = .missingKey
            return
        }
        phase = .asking
        let current = generation
        task = Task { [weak self] in
            let excerpts = await Task.detached(priority: .userInitiated) {
                HistoryQuestion.excerpts(for: question, in: entries.compactMap(HistoryQuestion.recording(from:)))
            }.value
            guard let self, current == self.generation else { return }
            guard !excerpts.isEmpty else {
                self.finish(.noMatches, generation: current)
                return
            }
            self.excerpts = excerpts
            let outcome: Phase
            do {
                let body = try HistoryQuestion.makeBody(
                    question: question,
                    excerpts: excerpts,
                    modelId: ActionRunner.modelId
                )
                let reply = try await TranscriptInsightGenerator.send(body)
                try Task.checkCancellation()
                outcome = .answered(HistoryQuestion.parseAnswer(reply, excerptCount: excerpts.count))
            } catch is CancellationError {
                return
            } catch ActionRunnerError.noAPIKey {
                outcome = .missingKey
            } catch {
                outcome = .failed(TranscriptInsightGenerator.failureMessage(
                    for: error, subject: "Couldn't answer", missingKey: Self.missingKeyMessage
                ))
            }
            self.finish(outcome, generation: current)
        }
    }

    /// Asks `words` at once, dropping a question still waiting for its answer.
    /// Without an OpenAI key nothing is sent, and the sheet says why.
    func ask(_ words: String, in entries: [RecordingHistoryEntry]) {
        cancel()
        question = words
        ask(in: entries)
    }

    /// Stops waiting for the answer.
    func cancel() {
        guard isAsking else { return }
        task?.cancel()
        task = nil
        generation += 1
        phase = .cancelled
    }

    private func finish(_ outcome: Phase, generation: Int) {
        guard generation == self.generation, isAsking else { return }
        phase = outcome
        task = nil
    }

    /// What asking sends, for an offer to ask made outside the sheet.
    static let disclosure = "Asking sends these words and up to \(HistoryQuestion.maxExcerpts) short, dated excerpts from your recordings to OpenAI (\(ActionRunner.modelId)). If none match, nothing is sent."

    static let missingKeyMessage = "Asking History needs an OpenAI API key. Add one in Models."
}

// MARK: - Sheet

/// The Ask sheet: the question, what was sent, and the answer, whose [n]
/// citations open the recording they quote.
struct HistoryAskSheet: View {
    @Bindable var ask: HistoryAsk
    /// What to search, read when Ask is pressed.
    let entries: () -> [RecordingHistoryEntry]
    /// Closes the sheet and opens this recording in History.
    let onOpenRecording: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.increaseContrast) private var increaseContrast
    @State private var showsExcerpts = false
    @State private var copied = false
    @State private var outcomeHeight: CGFloat = 0
    @FocusState private var isFieldFocused: Bool

    private static let width: CGFloat = 520
    private static let maxOutcomeHeight: CGFloat = 420
    private static let citationScheme = "vtt-history-citation"

    private var faintInk: Color { Palette.inkFaint(increaseContrast: increaseContrast) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s5) {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("Ask History")
                    .typo(.title)
                    .foregroundStyle(Palette.ink)
                Text(
                    "Finds the recordings that best match your question on this Mac, then sends the question and up to \(HistoryQuestion.maxExcerpts) short excerpts — never whole transcripts — to OpenAI (\(ActionRunner.modelId))."
                )
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            }

            field

            HStack(spacing: Space.s4) {
                if ask.isAsking {
                    ProgressView()
                        .controlSize(.small)
                    Text(ask.isSearching ? "Searching your recordings…" : "Asking OpenAI…")
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
                Spacer(minLength: Space.s4)
                if ask.isAsking {
                    Button("Stop", action: ask.cancel)
                        .buttonTier(.secondary)
                        .keyboardShortcut(.cancelAction)
                        .help("Stop waiting for the answer")
                } else {
                    Button("Close") { dismiss() }
                        .buttonTier(.secondary)
                        .keyboardShortcut(.cancelAction)
                }
                Keycap(keys: ["⌘", "↩"], size: .small)
                Button("Ask") { ask.ask(in: entries()) }
                    .buttonTier(.primary)
                    .disabled(!ask.canAsk)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("Ask about every recording (⌘↩)")
            }

            outcome
        }
        .padding(Space.s7)
        .frame(width: Self.width, alignment: .topLeading)
        .presentationBackground(Palette.plate)
        .defaultFocus($isFieldFocused, true)
        .onChange(of: ask.phase) { copied = false }
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == Self.citationScheme, let number = Int(url.lastPathComponent),
                  let excerpt = ask.excerpts.first(where: { $0.number == number })
            else { return .systemAction }
            onOpenRecording(excerpt.recordingID)
            return .handled
        })
    }

    // MARK: Field

    private var field: some View {
        TextField(
            "Question",
            text: $ask.question,
            prompt: Text("When did we decide to make the invite step skippable?").foregroundStyle(faintInk),
            axis: .vertical
        )
        .labelsHidden()
        .textFieldStyle(.plain)
        .font(Typo.body)
        .foregroundStyle(Palette.ink)
        .lineLimit(2...4)
        .focused($isFieldFocused)
        .padding(Space.s5)
        .background {
            ConcentricRectangle(inset: Space.s3) { shape in
                shape
                    .fill(Palette.wellFill)
                    .overlay(shape.strokeBorder(Palette.hairline(increaseContrast: increaseContrast)))
            }
        }
        // ⌘↩ asks, as in a row's Ask AI: Return belongs to the text.
        .accessibilityLabel("Question about your recordings")
    }

    // MARK: Outcome

    @ViewBuilder
    private var outcome: some View {
        switch ask.phase {
        case .idle:
            EmptyView()
        case .noMatches:
            note("No recording mentions what “\(ask.askedQuestion)” asks about. Nothing was sent.")
        case .missingKey:
            WarningNote(message: HistoryAsk.missingKeyMessage) {
                Button("Open Models") {
                    dismiss()
                    SettingsRouter.shared.showAPIKey(of: .openAI)
                }
                .buttonStyle(TextLinkButtonStyle(font: Typo.captionMedium))
                .help("Open Models to add an OpenAI API key")
            }
        case .asking:
            if !ask.excerpts.isEmpty {
                scrolling {
                    excerptsDisclosure(sentLabel: "being sent to OpenAI")
                }
            }
        case .answered(let answer):
            scrolling {
                answerView(answer)
                excerptsDisclosure(sentLabel: "sent to OpenAI")
            }
        case .cancelled:
            note(ask.excerpts.isEmpty ? "Stopped before anything was sent." : "Stopped waiting for the answer.")
        case .failed(let message):
            WarningNote(message: message) {
                Button("Try Again") { ask.ask(in: entries()) }
                    .buttonTier(.secondary)
                    .controlSize(.small)
                    .disabled(!ask.canAsk)
            }
        }
    }

    /// As tall as its content, up to a limit the shown excerpts scroll past.
    private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s5) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { outcomeHeight = $0 }
        }
        .frame(height: min(max(outcomeHeight, 1), Self.maxOutcomeHeight))
    }

    private func answerView(_ answer: HistoryQuestion.Answer) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Text(attributed(answer))
                .typo(.body)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHint(answer.citedNumbers.isEmpty ? "" : "Numbers in brackets open the recording they quote")
            IconButton(
                copied ? "checkmark" : "doc.on.doc",
                label: copied ? "Copied" : "Copy answer",
                tint: copied ? Palette.signalReady : nil
            ) {
                KeystrokeOutput.copyOnly(answer.plainText)
                copied = true
                AccessibilityNotification.Announcement("Copied").post()
            }
        }
    }

    /// The answer with each citation a link to its excerpt's recording.
    private func attributed(_ answer: HistoryQuestion.Answer) -> AttributedString {
        var result = AttributedString()
        for part in answer.parts {
            switch part {
            case .text(let text):
                result += AttributedString(text)
            case .citation(let number):
                var citation = AttributedString("[\(number)]")
                citation.link = URL(string: "\(Self.citationScheme)://excerpt/\(number)")
                citation.font = Typo.captionMedium
                result += citation
            }
        }
        return result
    }

    /// "4 excerpts sent to OpenAI · Show", and the excerpts themselves.
    private func excerptsDisclosure(sentLabel: String) -> some View {
        let count = ask.excerpts.count
        return VStack(alignment: .leading, spacing: Space.s4) {
            HStack(spacing: Space.s2) {
                Text("\(count == 1 ? "1 excerpt" : "\(count) excerpts") \(sentLabel)")
                    .typo(.caption)
                    .foregroundStyle(faintInk)
                Text("·")
                    .typo(.caption)
                    .foregroundStyle(faintInk)
                    .accessibilityHidden(true)
                Button(showsExcerpts ? "Hide" : "Show") { showsExcerpts.toggle() }
                    .buttonStyle(TextLinkButtonStyle(font: Typo.caption))
                    .accessibilityLabel(showsExcerpts ? "Hide the excerpts sent" : "Show the excerpts sent")
            }
            if showsExcerpts {
                VStack(alignment: .leading, spacing: Space.s4) {
                    ForEach(ask.excerpts) { excerpt in
                        excerptRow(excerpt)
                    }
                }
            }
        }
    }

    private func excerptRow(_ excerpt: HistoryQuestion.Excerpt) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Button {
                onOpenRecording(excerpt.recordingID)
            } label: {
                Text("[\(excerpt.number)] \(excerpt.kind) · \(RecordingDateFormat.rowLabel(excerpt.createdAt)) · \(excerpt.origin)")
            }
            .buttonStyle(TextLinkButtonStyle(font: Typo.captionMedium))
            .help("Open this recording in History")
            Text(excerpt.text)
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .contain)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .typo(.caption)
            .foregroundStyle(Palette.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
