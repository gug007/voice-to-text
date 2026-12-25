import Foundation

/// What a recording's Export menu writes: the Markdown document, the plain
/// transcript and the default file names. Pure and
/// Foundation-only so the exact bytes are pinned by
/// `Tests/TranscriptExportHarness.swift`; `RecordingExport` owns the save
/// panel and the disk.
///
/// Everything is built from the recording's *active* transcript — the one the
/// row shows, copies and summarizes — with the speaker names applied, so a
/// file never says "Speaker 2" where the row says "Kara".
nonisolated enum TranscriptExport {
    enum Format: CaseIterable, Sendable {
        case markdown
        case plainText

        var fileExtension: String {
            switch self {
            case .markdown: return "md"
            case .plainText: return "txt"
            }
        }

        /// The Export submenu's item.
        var menuTitle: String {
            switch self {
            case .markdown: return "Markdown (.md)…"
            case .plainText: return "Plain Text (.txt)…"
            }
        }
    }

    /// One speaker's stretch of the transcript. `speaker` is the display name
    /// (renamed, or "Speaker N"), nil for a transcript with no labels — a
    /// dictation, or a conversation with one voice.
    struct Turn: Equatable, Sendable {
        var speaker: String?
        var text: String
    }

    /// The document's facts as the app words them elsewhere — the date in the
    /// user's locale, the row's duration and the Models pane's model name — so
    /// the caller formats them and this type only lays them out.
    struct Header: Equatable, Sendable {
        let source: RecordingHistoryEntry.Source
        /// "Thursday, 26 November 2026 at 10:02".
        let dateLine: String
        /// "32 min".
        let duration: String
        /// "GPT-4o Transcribe · OpenAI"; nil when the recording never said, or
        /// the user edited its text.
        let model: String?
    }

    // MARK: - Turns

    /// The active transcript of `entry` as turns, with its speaker names applied.
    static func turns(of entry: RecordingHistoryEntry) -> [Turn] {
        turns(in: entry.transcript, speakerNames: entry.speakerNames ?? [:])
    }

    /// Splits a stored transcript into turns: one per `Speaker N: …` line, the
    /// label swapped for its name. Adjacent lines that end up under the same
    /// name merge into one turn joined by a space, as `SpeakerRelabeler.apply`
    /// merges them on screen, so two speakers given one name read as one.
    /// A transcript with no labels is a single turn, newlines and all.
    static func turns(in transcript: String, speakerNames: [String: String]) -> [Turn] {
        let names = SpeakerRelabeler.effectiveNames(speakerNames)
        var turns: [Turn] = []
        var isDiarized = false
        for line in transcript.components(separatedBy: "\n") {
            guard let parsed = SpeakerRelabeler.parsePrefixedLine(line) else {
                // A text-only stretch inside a diarized transcript stays its
                // own unlabeled turn, as it stays its own line on screen.
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { turns.append(Turn(speaker: nil, text: trimmed)) }
                continue
            }
            isDiarized = true
            let text = parsed.text.trimmingCharacters(in: .whitespaces)
            let speaker = names[parsed.label] ?? parsed.label
            if let last = turns.last, last.speaker == speaker {
                turns[turns.count - 1].text += " " + text
            } else {
                turns.append(Turn(speaker: speaker, text: text))
            }
        }
        guard isDiarized else {
            let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? [] : [Turn(speaker: nil, text: text)]
        }
        return turns
    }

    /// Distinct speaker names in the order they first speak.
    static func speakers(in turns: [Turn]) -> [String] {
        var seen: Set<String> = []
        return turns.compactMap(\.speaker).filter { seen.insert($0).inserted }
    }

    // MARK: - Markdown

    /// "Conversation · Thursday, 26 November 2026 at 10:02", or an imported
    /// file's name in place of the kind.
    static func title(of entry: RecordingHistoryEntry, header: Header) -> String {
        "\(entry.sourceTitle ?? header.source.displayName) · \(header.dateLine)"
    }

    /// The whole recording as one document: title, facts, then whichever of
    /// Summary, Action Items and the custom results it has (in the order the
    /// row's tabs show them), then the transcript. An insight written before
    /// the transcript last changed says so, as its tab does.
    static func markdown(_ entry: RecordingHistoryEntry, header: Header, turns: [Turn]) -> String {
        var blocks = ["# \(title(of: entry, header: header))"]

        var facts = ["- Duration: \(header.duration)"]
        if let model = header.model { facts.append("- Model: \(model)") }
        let names = speakers(in: turns)
        if !names.isEmpty { facts.append("- Speakers: \(names.joined(separator: ", "))") }
        blocks.append(facts.joined(separator: "\n"))

        if let text = nonEmpty(entry.summary?.text) {
            blocks.append(section("Summary", body: text, isStale: entry.isStale(.summary)))
        }
        if let items = entry.actionItems?.items, !items.isEmpty {
            blocks.append(section(
                "Action Items",
                body: InsightClipboard.markdownChecklist(items),
                isStale: entry.isStale(.actionItems)
            ))
        }
        for insight in entry.customInsightList {
            guard let text = nonEmpty(insight.text) else { continue }
            blocks.append(section(insight.title, body: text, isStale: entry.isStale(.custom(insight.id))))
        }

        if !turns.isEmpty {
            blocks.append("## Transcript\n\n" + turns.map(markdownTurn).joined(separator: "\n\n"))
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    /// The stale banner's sentence, under the heading it applies to.
    static let staleNote = "_The transcript changed after this was generated._"

    private static func section(_ heading: String, body: String, isStale: Bool) -> String {
        isStale
            ? "## \(heading)\n\n\(staleNote)\n\n\(body)"
            : "## \(heading)\n\n\(body)"
    }

    /// "**Ana:** text", or just the text when nobody is named.
    private static func markdownTurn(_ turn: Turn) -> String {
        turn.speaker.map { "**\($0):** \(turn.text)" } ?? turn.text
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    // MARK: - Plain text

    /// Just the words, as Copy Transcript puts them on the clipboard — the
    /// summary and action items are the Markdown's job — with a blank line
    /// between turns so a long conversation reads as paragraphs in any editor.
    static func plainText(_ turns: [Turn]) -> String {
        guard !turns.isEmpty else { return "" }
        return turns.map { turn in
            turn.speaker.map { "\($0): \(turn.text)" } ?? turn.text
        }
        .joined(separator: "\n\n") + "\n"
    }

    // MARK: - File names

    /// What a document of `entry` is saved as: an imported file's own name
    /// ("interview-anna.md"), else the dated one. Audio always gets the dated
    /// one: named after its source, it could be saved over the user's original.
    static func documentName(
        for entry: RecordingHistoryEntry,
        as format: Format,
        timeZone: TimeZone = .current
    ) -> String {
        if let title = entry.sourceTitle { return "\(title).\(format.fileExtension)" }
        return fileName(for: entry, fileExtension: format.fileExtension, timeZone: timeZone)
    }

    /// The dated name for one of `entry`'s own files.
    static func fileName(
        for entry: RecordingHistoryEntry,
        fileExtension: String,
        timeZone: TimeZone = .current
    ) -> String {
        fileName(
            source: entry.source ?? .dictation,
            createdAt: entry.createdAt,
            fileExtension: fileExtension,
            timeZone: timeZone
        )
    }

    /// "Conversation 2026-11-26 at 10.02.15.md" — the macOS screenshot
    /// pattern: sorts by date in Finder, and no ":" or "/", which a file name
    /// can't hold. Fixed digits rather than the user's locale, so the name
    /// reads the same in any language; seconds keep two takes in one minute
    /// apart.
    static func fileName(
        source: RecordingHistoryEntry.Source,
        createdAt: Date,
        fileExtension: String,
        timeZone: TimeZone = .current
    ) -> String {
        "\(source.displayName) \(fileStamp(createdAt, timeZone: timeZone)).\(fileExtension)"
    }

    private static func fileStamp(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter.string(from: date)
    }

    // MARK: - Several recordings

    /// What a selection can be exported as, in the Export… menu's order.
    enum BatchKind: CaseIterable, Sendable {
        case oneMarkdown
        case markdownFiles
        case audio
        case screenVideo

        /// Whether `entry` has what this exports, `hasAudio` telling whether its
        /// audio is still on this Mac. The rest of the selection is left out,
        /// and `BatchResult.message` says so.
        func includes(_ entry: RecordingHistoryEntry, hasAudio: (RecordingHistoryEntry) -> Bool) -> Bool {
            switch self {
            case .oneMarkdown, .markdownFiles: return !entry.transcriptIsPlaceholder
            case .audio: return hasAudio(entry)
            case .screenVideo: return entry.videoFileName != nil
            }
        }

        /// What a recording it leaves out doesn't have.
        fileprivate var lack: String {
            switch self {
            case .oneMarkdown, .markdownFiles: return "transcript yet"
            case .audio: return "audio"
            case .screenVideo: return "screen video"
            }
        }
    }

    /// The recordings a batch writes: those that qualify, in the list's order
    /// for a file each, oldest first inside one document, which reads from top
    /// to bottom the way Copy's text does.
    static func batch(
        _ entries: [RecordingHistoryEntry],
        as kind: BatchKind,
        hasAudio: (RecordingHistoryEntry) -> Bool
    ) -> [RecordingHistoryEntry] {
        let kept = entries.filter { kind.includes($0, hasAudio: hasAudio) }
        guard kind == .oneMarkdown else { return kept }
        return kept.enumerated()
            .sorted { ($0.element.createdAt, $0.offset) < ($1.element.createdAt, $1.offset) }
            .map(\.element)
    }

    /// Several `markdown(_:header:turns:)` documents as one, a rule between them.
    static func combined(_ documents: [String]) -> String {
        documents.joined(separator: "\n---\n\n")
    }

    /// "Recordings 2026-12-24 at 10.02.15.md", dated when it was exported.
    static func combinedFileName(exportedAt: Date, timeZone: TimeZone = .current) -> String {
        "Recordings \(fileStamp(exportedAt, timeZone: timeZone)).\(Format.markdown.fileExtension)"
    }

    /// `name`, or `name` with " 2", " 3"… before its extension when `taken`
    /// has it already, and adds the result to `taken`: the names in use, in
    /// lowercase, as Mac volumes ignore case.
    static func availableName(_ name: String, taken: inout Set<String>) -> String {
        let base = (name as NSString).deletingPathExtension
        let fileExtension = (name as NSString).pathExtension
        var candidate = name
        var number = 2
        while taken.contains(candidate.lowercased()) {
            candidate = fileExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(fileExtension)"
            number += 1
        }
        taken.insert(candidate.lowercased())
        return candidate
    }

    /// How a batch went, and the sentence that says it.
    struct BatchResult: Equatable, Sendable {
        let kind: BatchKind
        /// Everything selected.
        let selected: Int
        /// Left out by `BatchKind.includes`.
        let skipped: Int
        var exported = 0
        var failed = 0
        var wasStopped = false

        /// Whether everything selected was written.
        var isComplete: Bool { exported == selected }

        /// "Exported 9 of 10. 1 has no transcript yet."
        var message: String {
            guard !isComplete else {
                return exported == 1 ? "Exported 1 recording." : "Exported \(exported) recordings."
            }
            var sentences = ["Exported \(exported) of \(selected)."]
            if wasStopped { sentences.insert("Stopped.", at: 0) }
            if skipped > 0 {
                let verb = skipped == 1 ? "has" : "have"
                sentences.append("\(skipped) \(verb) no \(kind.lack).")
            }
            if failed > 0 { sentences.append("\(failed) couldn't be saved.") }
            return sentences.joined(separator: " ")
        }
    }
}

extension RecordingHistoryEntry {
    /// The active transcript as the row shows and copies it: speaker names
    /// applied over the stored "Speaker N" labels.
    nonisolated var displayTranscript: String {
        SpeakerRelabeler.apply(names: speakerNames ?? [:], to: transcript)
    }
}

// MARK: - Checklist

/// What lands on the pasteboard when action items are copied — and in an
/// exported document, so the two never disagree about a checklist's shape.
nonisolated enum InsightClipboard {
    /// A markdown checklist — one line per item, done state preserved, owner
    /// and due appended when the transcript named them. Markdown because the
    /// destination is almost always a notes app or a ticket, both of which
    /// render "- [ ]" as a real checkbox.
    static func markdownChecklist(_ items: [ActionItem]) -> String {
        items.map { item in
            var line = item.isDone ? "- [x] \(item.text)" : "- [ ] \(item.text)"
            if let owner = item.owner, !owner.isEmpty {
                line += " — \(owner)"
            }
            if let due = item.due, !due.isEmpty {
                line += " (\(due))"
            }
            return line
        }
        .joined(separator: "\n")
    }
}
