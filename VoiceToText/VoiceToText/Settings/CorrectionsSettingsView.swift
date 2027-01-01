import SwiftUI

/// Settings pane for corrections: the names and terms an engine keeps getting
/// wrong, and what to write instead. Most are remembered from fixes on the
/// review card, when the user says yes to the card's offer
/// (`TermCorrectionLearner`); this is where they are checked, changed,
/// removed, and added by hand. Each says how often it has fixed a
/// transcript, so one that no longer does can go.
///
/// Below them, the vocabulary: what the corrections write, and words added
/// here, hinted to the model so it hears them right in the first place
/// (`TranscriptionDecoderOptions.vocabulary`). Corrections still apply after.
struct CorrectionsPane: View {
    @Bindable private var store = TermCorrectionStore.shared
    private var registry: ModelRegistry { .shared }

    @State private var editorDraft: CorrectionDraft?
    @State private var isAddingWord = false
    @State private var pendingUndo: PendingUndo?

    var body: some View {
        PaneScaffold {
            SettingsGroup {
                SettingsRow(
                    "Learn from my edits",
                    caption: "Fix a name or a term on the review card and VoiceToText offers to remember it.",
                    isOn: $store.learnsFromEdits
                )
            }

            SettingsGroup(
                "Your Corrections",
                footer: "Made in every new transcript, dictation and conversations alike. A correction matches whole words, in any case."
            ) {
                correctionRows
                addRow
            }

            SettingsGroup(
                "Vocabulary",
                footer: "Filled from your corrections. With a cloud model, the words travel with the audio."
            ) {
                SettingsRow(
                    "Hint these words to the model",
                    caption: vocabularyCaption,
                    isOn: $store.hintsVocabulary
                )
                vocabularyRow
            }
        }
        .overlay { UndoRemovalBar(pending: $pendingUndo) }
        .onDisappear { pendingUndo = nil }
        .sheet(item: $editorDraft) { draft in
            CorrectionEditorSheet(
                draft: draft,
                isTaken: { heard in
                    let key = TermCorrections.key(heard)
                    return store.corrections.contains { $0.id != draft.id && TermCorrections.key($0.heard) == key }
                },
                onSave: { heard, replacement in
                    store.save(heard: heard, replacement: replacement, id: draft.id)
                },
                onDelete: draft.isNew ? nil : {
                    if let correction = store.corrections.first(where: { $0.id == draft.id }) {
                        delete(correction)
                    }
                }
            )
        }
        .sheet(isPresented: $isAddingWord) {
            VocabularyWordSheet(
                listedKeys: store.vocabularyKeys,
                onAdd: { store.addWords($0) }
            )
        }
    }

    @ViewBuilder
    private var correctionRows: some View {
        if store.corrections.isEmpty {
            SettingsRow(
                "No corrections yet",
                caption: "Fix a name on the review card, or add one here."
            )
        } else {
            ForEach(store.corrections) { correction in
                correctionRow(correction)
            }
        }
    }

    private func correctionRow(_ correction: TermCorrection) -> some View {
        let usage = store.usage[correction.id]?.caption(now: .now)
        return HStack(alignment: .center, spacing: Space.s5) {
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
                    Text(correction.heard)
                        .typo(.body)
                        .foregroundStyle(Palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.inkFaint)
                        .accessibilityHidden(true)
                    Text(correction.replacement)
                        .typo(.headline)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if let usage {
                    Text(usage)
                        .typo(.mono)
                        .foregroundStyle(Palette.inkFaint)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { edit(correction) }
            .focusable(interactions: .activate)
            .onKeyPress(keys: [.return, .space]) { _ in
                edit(correction)
                return .handled
            }
            .help("Edit this correction")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("“\(correction.heard)” becomes “\(correction.replacement)”")
            .accessibilityValue(usage ?? "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { edit(correction) }
            .accessibilityHint("Opens the correction editor")

            if correction.isLearned {
                Text("Learned")
                    .typo(.caption)
                    .foregroundStyle(Palette.inkFaint)
                    .help("Learned from an edit on the review card")
            }

            Button("Edit…") { edit(correction) }
                .buttonTier(.secondary)
                .controlSize(.small)
                .accessibilityLabel("Edit the correction for \(correction.heard)")

            IconButton("trash", label: "Delete the correction for “\(correction.heard)”", role: .destructive) {
                delete(correction)
            }
        }
        .settingsRowPadding()
        .contextMenu {
            Button("Edit…") { edit(correction) }
            Divider()
            Button("Delete", role: .destructive) { delete(correction) }
        }
    }

    private var addRow: some View {
        SettingsAddRow(title: "Add Correction…", help: "Add a correction (⌘N)") {
            // ⌘N must not replace a draft that is already open, nor open
            // over Add Word.
            guard editorDraft == nil, !isAddingWord else { return }
            editorDraft = CorrectionDraft()
        }
    }

    private func edit(_ correction: TermCorrection) {
        editorDraft = CorrectionDraft(correction: correction)
    }

    /// No confirmation: a correction is two short phrases, and Undo has them.
    private func delete(_ correction: TermCorrection) {
        guard let index = store.corrections.firstIndex(where: { $0.id == correction.id }) else { return }
        let removed = store.corrections[index]
        store.remove(id: removed.id)
        pendingUndo = PendingUndo(title: "Correction deleted") {
            store.restore(removed, at: index)
        }
    }

    // MARK: - Vocabulary

    /// Whether the dictation model is sent the words, and how — read from
    /// what its engine sends (`ModelDescriptor.vocabularyHintKind`), so the
    /// switch never claims more than happens.
    private var vocabularyCaption: String {
        guard let model = registry.activeModel else {
            return "Whisper and most cloud models get them as a hint."
        }
        let name = model.sectionedDisplayName
        switch model.vocabularyHintKind {
        case .prompt: return "\(name) gets them as a prompt."
        case .keywords: return "\(name) gets them as keywords."
        case .spelling: return "\(name) can’t be told them. Only their capitals, spaces and hyphens are fixed, like “Git Hub” to “GitHub”."
        case .none: return "\(name) can’t take them; Whisper and most cloud models can."
        }
    }

    /// The words as tokens, each removed with a click, and Add Word.
    private var vocabularyRow: some View {
        TokenFlow(spacing: Space.s3) {
            if store.vocabulary.isEmpty {
                Text("No words yet.")
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            ForEach(store.vocabulary, id: \.self) { word in
                Button { removeWord(word) } label: {
                    HStack(spacing: Space.s2) {
                        Text(word)
                            .typo(.caption)
                            .lineLimit(1)
                        Image(systemName: "xmark")
                            .font(Typo.micro)
                            .foregroundStyle(Palette.inkFaint)
                    }
                }
                .buttonStyle(RemovableTokenStyle())
                .help("Remove “\(word)” from the vocabulary")
                .accessibilityLabel("Remove \(word)")
            }
            Button {
                isAddingWord = true
            } label: {
                Label("Add Word…", systemImage: "plus")
            }
            .buttonTier(.secondary)
            .controlSize(.small)
            .help("Add a word or name to the vocabulary")
        }
        .settingsRowPadding()
        .settingsAnchor(SettingsIndex.Anchor.vocabulary)
    }

    /// No confirmation, as for a correction: Undo puts the word back.
    private func removeWord(_ word: String) {
        let key = TermCorrections.key(word)
        let index = store.addedWords.firstIndex { TermCorrections.key($0) == key }
        let typed = index.map { store.addedWords[$0] } ?? word
        store.removeWord(word)
        pendingUndo = PendingUndo(title: "Word removed") {
            store.restoreWord(typed, at: index)
        }
    }
}

/// Lays its subviews out in lines, left to right, wrapping when the next
/// one would pass the trailing edge — the vocabulary tokens, which come in
/// any number and length. Each line's items are centred on one another.
private struct TokenFlow: Layout {
    var spacing: CGFloat

    /// Each subview's own size, measured once rather than on every pass.
    func makeCache(subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(.unspecified) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        let available = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let lines = lines(for: subviews, ideals: cache, width: available ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + spacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: available ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        var y = bounds.minY
        for line in lines(for: subviews, ideals: cache, width: bounds.width) {
            var x = bounds.minX
            for item in line.items {
                subviews[item.index].place(
                    at: CGPoint(x: x, y: y + (line.height - item.size.height) / 2),
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private struct Line {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(for subviews: Subviews, ideals: [CGSize], width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for index in subviews.indices {
            let size = size(of: subviews[index], ideal: ideals[index], within: width)
            let needed = line.items.isEmpty ? size.width : line.width + spacing + size.width
            if !line.items.isEmpty, needed > width {
                lines.append(line)
                line = Line()
            }
            line.width = line.items.isEmpty ? size.width : line.width + spacing + size.width
            line.height = max(line.height, size.height)
            line.items.append((index, size))
        }
        if !line.items.isEmpty { lines.append(line) }
        return lines
    }

    /// Its own size, or narrower when that won't fit on a line at all, so a
    /// very long word truncates instead of running off the plate.
    private func size(of subview: LayoutSubview, ideal: CGSize, within width: CGFloat) -> CGSize {
        guard ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }
}

/// Sheet payload: an existing correction (edit) or a fresh id (add).
private struct CorrectionDraft: Identifiable {
    let id: UUID
    let heard: String
    let replacement: String
    let isNew: Bool

    init() {
        id = UUID()
        heard = ""
        replacement = ""
        isNew = true
    }

    init(correction: TermCorrection) {
        id = correction.id
        heard = correction.heard
        replacement = correction.replacement
        isNew = false
    }
}

private struct CorrectionEditorSheet: View {
    let draft: CorrectionDraft
    /// Whether another correction already covers these words.
    let isTaken: (String) -> Bool
    let onSave: (_ heard: String, _ replacement: String) -> Void
    /// Nil for a new correction.
    let onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var heard: String
    @State private var replacement: String
    /// The first field's word, once found to be an ordinary one.
    @State private var ordinaryWord: String?
    @FocusState private var focus: Field?

    private enum Field { case heard, replacement }

    /// How long the typing has to rest before the word is looked up, so the
    /// note doesn't come and go with the words inside a longer one.
    private static let lookUpDelay: Duration = .milliseconds(400)

    init(
        draft: CorrectionDraft,
        isTaken: @escaping (String) -> Bool,
        onSave: @escaping (_ heard: String, _ replacement: String) -> Void,
        onDelete: (() -> Void)?
    ) {
        self.draft = draft
        self.isTaken = isTaken
        self.onSave = onSave
        self.onDelete = onDelete
        _heard = State(initialValue: draft.heard)
        _replacement = State(initialValue: draft.replacement)
    }

    private var candidate: TermCorrection {
        TermCorrection(id: draft.id, heard: heard, replacement: replacement)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(draft.isNew ? "New Correction" : "Edit Correction")
                .typo(.title)
                .foregroundStyle(Palette.ink)
                .padding(.bottom, Space.s6)

            VStack(alignment: .leading, spacing: Space.section) {
                LabelledField("When a transcript says", caption: ordinaryWordNote == nil ? heardCaption : nil) {
                    field("What the transcript says", text: $heard, prompt: "e.g. cloud code", field: .heard)
                    if let ordinaryWordNote {
                        WarningNote(message: ordinaryWordNote) {}
                    }
                }
                LabelledField("Write", caption: "Written exactly as typed here.") {
                    field("What to write", text: $replacement, prompt: "e.g. Claude Code", field: .replacement)
                }
            }

            buttonRow
                .padding(.top, Space.s7)
        }
        .padding(Space.s7)
        .frame(width: 460, alignment: .topLeading)
        .presentationBackground(Palette.plate)
        .defaultFocus($focus, .heard)
        .task(id: heard) { await lookUp(heard) }
    }

    private var heardCaption: String {
        isTaken(heard)
            ? "There is already a correction for these words. Saving replaces it."
            : "One or more words, matched whole and in any case."
    }

    /// Nil while the words have a correction already: every one of them is
    /// being changed as it is.
    private var ordinaryWordNote: String? {
        guard let ordinaryWord, ordinaryWord == OrdinaryWordNote.word(in: heard), !isTaken(heard),
              ordinaryWord != candidate.replacement
        else { return nil }
        return OrdinaryWordNote.text(word: ordinaryWord, replacement: replacement)
    }

    private func lookUp(_ heard: String) async {
        guard let word = OrdinaryWordNote.word(in: heard) else {
            ordinaryWord = nil
            return
        }
        if heard != draft.heard {
            try? await Task.sleep(for: Self.lookUpDelay)
            guard !Task.isCancelled else { return }
        }
        ordinaryWord = KnownWords.judgement(of: word.lowercased()) == true ? word : nil
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, field: Field) -> some View {
        TextField(label, text: text, prompt: Text(prompt).foregroundStyle(Palette.inkFaint))
            .textFieldStyle(.plain)
            .font(Typo.body)
            .focused($focus, equals: field)
            .padding(.horizontal, Space.s4)
            .frame(height: 28)
            .framedTextField(isFocused: focus == field)
            .accessibilityLabel(label)
    }

    private var buttonRow: some View {
        HStack(spacing: Space.s5) {
            if let onDelete {
                Button("Delete Correction", role: .destructive) {
                    dismiss()
                    onDelete()
                }
                .buttonTier(.destructive)
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .buttonTier(.secondary)
                .keyboardShortcut(.cancelAction)
            Button(draft.isNew ? "Add Correction" : "Save") {
                onSave(heard, replacement)
                dismiss()
            }
            .buttonTier(.primary)
            .keyboardShortcut(.defaultAction)
            .disabled(!candidate.isUsable)
        }
    }
}

/// Add Word: one word or name for the vocabulary, or several separated by
/// commas (`TermCorrectionStore.addWords`).
private struct VocabularyWordSheet: View {
    /// The vocabulary's words as `TermCorrections.key`s, so a word already
    /// in it is found whatever its case.
    let listedKeys: Set<String>
    let onAdd: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        let entries = TermCorrections.vocabularyEntries(in: text)
        let hasNewEntry = entries.contains { !listedKeys.contains(TermCorrections.key($0)) }
        VStack(alignment: .leading, spacing: 0) {
            Text("Add Word")
                .typo(.title)
                .foregroundStyle(Palette.ink)
                .padding(.bottom, Space.s6)

            LabelledField(
                "Word or name",
                caption: !entries.isEmpty && !hasNewEntry
                    ? "Already in your vocabulary."
                    : "Written exactly as typed here. Separate several with commas."
            ) {
                TextField(
                    "Word or name",
                    text: $text,
                    prompt: Text("e.g. Kubernetes").foregroundStyle(Palette.inkFaint)
                )
                .textFieldStyle(.plain)
                .font(Typo.body)
                .focused($isFocused)
                .padding(.horizontal, Space.s4)
                .frame(height: 28)
                .framedTextField(isFocused: isFocused)
                .accessibilityLabel("Word or name")
            }

            HStack(spacing: Space.s5) {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonTier(.secondary)
                    .keyboardShortcut(.cancelAction)
                Button("Add Word") {
                    onAdd(text)
                    dismiss()
                }
                .buttonTier(.primary)
                .keyboardShortcut(.defaultAction)
                .disabled(!hasNewEntry)
            }
            .padding(.top, Space.s7)
        }
        .padding(Space.s7)
        .frame(width: 460, alignment: .topLeading)
        .presentationBackground(Palette.plate)
        .defaultFocus($isFocused, true)
    }
}
