import SwiftUI

// Stepping through a search's matches in an open recording: "2 of 7 matches",
// the arrows and ⌘G. The transcript stays one selectable `Text`; where a match
// sits is read from the text's own layout (`Text.LayoutKey`), so it is right
// at any width and costs no second layout.

// MARK: - Navigator

/// Which match of the open recording's transcript is current, and the one
/// scroll that shows it. Owned by the pane, since rows are lazy, and read only
/// by the bar and the marker, so a step doesn't lay the transcript out again.
@Observable
@MainActor
final class TranscriptMatchNavigator {
    /// The transcript being stepped through, as last drawn.
    struct Subject: Equatable {
        let recordingID: UUID
        let query: String
        let text: String
    }

    /// A scroll still owed, made once: on opening, on a step, and when the
    /// query changes under an open recording.
    struct Scroll: Equatable {
        let serial: Int
        /// How long to let the row, or the typing, settle first.
        let delay: Duration
    }

    private(set) var subject: Subject?
    private(set) var matches = TranscriptMatches(ranges: [])
    @ObservationIgnored private(set) var paragraphs: [Range<Int>] = []
    private(set) var pendingScroll: Scroll?
    /// A row to bring back first: scrolled well away, a lazy row has no
    /// transcript to find a match in.
    private(set) var rowToReveal: (id: UUID, serial: Int)?
    /// The transcript on screen, and the view that shows it: when one view
    /// replaces another, the old one can leave after the new one is there.
    @ObservationIgnored private var mounted: (recordingID: UUID, view: UUID)?
    @ObservationIgnored private var serial = 0

    /// Rows open over `Motion.layout`'s 0.28s; a scroll inside that lands short.
    private static let openingDelay: Duration = .milliseconds(320)
    private static let typingDelay: Duration = .milliseconds(350)
    private static let stepDelay: Duration = .milliseconds(30)

    /// A transcript is on screen in `view`, as `new`. The same one coming back after
    /// being scrolled away keeps its place and moves nothing; nor does one
    /// whose text changed, with a speaker renamed or another version shown.
    func appeared(_ new: Subject, in view: UUID) {
        mounted = (new.recordingID, view)
        guard new != subject else { return }
        let isOpening = subject?.recordingID != new.recordingID
        let isSameSearch = isStepping(new.recordingID, query: new.query)
        let kept = isSameSearch ? matches.index : 0
        subject = new
        let found = HistorySearch.matchRanges(in: new.text, query: new.query)
        matches = TranscriptMatches(found, in: new.text, index: kept)
        paragraphs = found.isEmpty ? [] : TranscriptLineStarts.paragraphs(of: new.text)
        if matches.isEmpty {
            pendingScroll = nil
        } else if !isSameSearch {
            scroll(after: isOpening ? Self.openingDelay : Self.typingDelay)
        }
    }

    /// Whether the matches held are this recording's, for this search.
    func isStepping(_ recordingID: UUID, query: String) -> Bool {
        subject?.recordingID == recordingID && subject?.query == query
    }

    func disappeared(_ view: UUID) {
        if mounted?.view == view { mounted = nil }
    }

    /// The open recording closed, or another one opened.
    func closed(except openID: UUID?) {
        if let subject, subject.recordingID != openID { dropped(subject) }
    }

    /// `old` is no longer being stepped through: closed, or the search ended.
    func dropped(_ old: Subject) {
        guard subject == old else { return }
        subject = nil
        matches = TranscriptMatches(ranges: [])
        paragraphs = []
        pendingScroll = nil
    }

    func step(by delta: Int) {
        guard let subject, !matches.isEmpty else { return }
        matches.step(by: delta)
        AccessibilityNotification.Announcement(matches.announcement).post()
        if mounted?.recordingID != subject.recordingID { reveal(subject.recordingID) }
        scroll(after: Self.stepDelay)
    }

    func scrollToCurrent() {
        guard let subject, !matches.isEmpty else { return }
        if mounted?.recordingID != subject.recordingID { reveal(subject.recordingID) }
        scroll(after: Self.openingDelay)
    }

    func reveal(_ recordingID: UUID) {
        serial += 1
        rowToReveal = (recordingID, serial)
    }

    /// The scroll was made, or the reader moved on before it could be.
    func settle(_ scroll: Scroll) {
        if pendingScroll == scroll { pendingScroll = nil }
    }

    private func scroll(after delay: Duration) {
        serial += 1
        pendingScroll = Scroll(serial: serial, delay: delay)
    }
}

// MARK: - The pane's side

extension View {
    /// Puts `navigator` within reach of the rows in this list, and brings a
    /// row back when a step needs it.
    func transcriptMatches(_ navigator: TranscriptMatchNavigator, expandedID: UUID?) -> some View {
        modifier(TranscriptMatchesList(navigator: navigator, expandedID: expandedID))
    }
}

private struct TranscriptMatchesList: ViewModifier {
    let navigator: TranscriptMatchNavigator
    let expandedID: UUID?

    @Environment(\.settingsScrollProxy) private var proxy

    func body(content: Content) -> some View {
        content
            .environment(navigator)
            .onChange(of: expandedID) { _, id in navigator.closed(except: id) }
            .onChange(of: navigator.rowToReveal?.serial) { _, _ in
                guard let id = navigator.rowToReveal?.id else { return }
                proxy?.scrollTo(id, anchor: .top)
            }
    }
}

/// ⌘G and ⇧⌘G, for as long as the pane is on screen. They work while the
/// search field has the keys, and do nothing rather than beep when there is
/// nothing to step to.
struct TranscriptMatchShortcuts: View {
    let step: (Int) -> Void

    var body: some View {
        HiddenShortcutButton("Next Match", key: "g") { step(1) }
        HiddenShortcutButton("Previous Match", key: "g", modifiers: [.command, .shift]) { step(-1) }
    }
}

// MARK: - The transcript's side

extension View {
    /// The match bar over a transcript and the mark on its current match.
    /// `recordingID` is nil for a transcript that isn't stepped through.
    /// `onHiddenMatch` is called when the current match is past the lines a
    /// clamped (`isClamped`) transcript shows.
    func steppedMatches(
        recordingID: UUID?,
        text: String,
        query: String,
        isClamped: Bool,
        onHiddenMatch: @escaping () -> Void
    ) -> some View {
        modifier(SteppedMatches(
            subject: recordingID.map { .init(recordingID: $0, query: query, text: text) },
            isClamped: isClamped,
            onHiddenMatch: onHiddenMatch
        ))
    }
}

private struct SteppedMatches: ViewModifier {
    let subject: TranscriptMatchNavigator.Subject?
    let isClamped: Bool
    let onHiddenMatch: () -> Void

    @State private var id = UUID()
    @Environment(TranscriptMatchNavigator.self) private var navigator: TranscriptMatchNavigator?

    private static let barHeight = FormMetrics.iconButton + 2 * Space.s1
    /// Clear of the pane's fade under the toolbar.
    private static let barTopInset = Space.s6

    func body(content: Content) -> some View {
        let showsBar = subject != nil && navigator?.subject == subject && navigator?.matches.isEmpty == false
        content
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                if showsBar, let navigator, let layout = layouts.first {
                    CurrentMatchMark(
                        layout: layout,
                        navigator: navigator,
                        isClamped: isClamped,
                        onHiddenMatch: onHiddenMatch
                    )
                }
            }
            .padding(.top, showsBar ? Self.barHeight + Space.s4 : 0)
            .overlay {
                // The bar holds its place at the top of the pane while its
                // transcript scrolls by: past the first match it would
                // otherwise be gone.
                if showsBar, let navigator {
                    GeometryReader { geometry in
                        let scrolledPast = Self.barTopInset - geometry.frame(in: .scrollView).minY
                        MatchBar(navigator: navigator)
                            .frame(height: Self.barHeight)
                            .offset(y: min(max(0, scrolledPast), max(0, geometry.size.height - Self.barHeight)))
                    }
                }
            }
            .onChange(of: subject, initial: true) { old, new in
                if let new {
                    navigator?.appeared(new, in: id)
                } else if let old {
                    navigator?.dropped(old)
                }
            }
            .onAppear {
                if let subject { navigator?.appeared(subject, in: id) }
            }
            .onDisappear { navigator?.disappeared(id) }
    }
}

/// "2 of 7 matches", previous and next. One match needs no arrows.
private struct MatchBar: View {
    let navigator: TranscriptMatchNavigator

    @Environment(\.increaseContrast) private var increaseContrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        HStack(spacing: Space.s1) {
            Text(navigator.matches.label)
                .typo(.captionMedium)
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
            Spacer(minLength: Space.s4)
            if navigator.matches.ranges.count > 1 {
                IconButton("chevron.up", label: "Previous match (⇧⌘G)") { navigator.step(by: -1) }
                IconButton("chevron.down", label: "Next match (⌘G)") { navigator.step(by: 1) }
            }
        }
        .padding(.leading, Space.s4)
        .padding(.trailing, Space.s1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Opaque: the transcript scrolls under it.
        .background(shape.fill(Palette.wellFill))
        .background(shape.fill(Palette.plate))
        .overlay(shape.strokeBorder(Palette.hairline(increaseContrast: increaseContrast), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search matches in this transcript")
    }
}

/// The ring round the current match, over the wash every match has, and the
/// point the pane scrolls to.
private struct CurrentMatchMark: View {
    let layout: Text.LayoutKey.AnchoredLayout
    let navigator: TranscriptMatchNavigator
    let isClamped: Bool
    let onHiddenMatch: () -> Void

    @Environment(\.settingsScrollProxy) private var proxy
    @Environment(\.motion) private var motion

    private static let scrollID = "transcript.currentMatch"
    /// Text kept in view above and below the match, clear of the bar.
    private static let context: CGFloat = 96

    private struct ScrollKey: Equatable {
        let scroll: TranscriptMatchNavigator.Scroll?
        let isHidden: Bool
    }

    var body: some View {
        GeometryReader { geometry in
            let place = MatchPlace(
                of: navigator.matches.current,
                in: layout.layout,
                paragraphs: navigator.paragraphs,
                size: geometry.size
            )
            // Not `Text.Layout.isTruncated`, which a cut at a paragraph's end
            // doesn't set.
            let isHidden = isClamped && place.rects.isEmpty
            let origin = geometry[layout.origin]
            ZStack(alignment: .topLeading) {
                ForEach(Array(place.rects.enumerated()), id: \.offset) { _, rect in
                    let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
                    shape
                        .fill(Palette.accent.opacity(0.12))
                        .overlay(shape.strokeBorder(Palette.accent, lineWidth: 1.5))
                        .frame(width: rect.width + 3, height: rect.height + 2)
                        .offset(x: origin.x + rect.minX - 1.5, y: origin.y + rect.minY - 1)
                }
                // Laid out at the match rather than offset to it: scrolling
                // goes by where a view was laid out. It may start above the
                // text, so that a match on the first line clears the bar.
                VStack(spacing: 0) {
                    Color.clear.frame(height: max(0, origin.y + place.y))
                    Color.clear.frame(height: 2 * Self.context).id(Self.scrollID)
                }
                .padding(.top, -Self.context)
            }
            .task(id: ScrollKey(scroll: navigator.pendingScroll, isHidden: isHidden)) {
                guard let scroll = navigator.pendingScroll else { return }
                // Expanding lays the text out again, which starts this over.
                if isHidden { return onHiddenMatch() }
                try? await Task.sleep(for: scroll.delay)
                guard !Task.isCancelled else { return }
                navigator.settle(scroll)
                withAnimation(motion.select) { proxy?.scrollTo(Self.scrollID) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Where a match sits in a laid-out transcript.
private struct MatchPlace {
    /// One rect per line the match touches; empty when it couldn't be found
    /// exactly, and `y` is then near it.
    var rects: [CGRect] = []
    var y: CGFloat = 0

    init(of match: Range<Int>?, in layout: Text.Layout, paragraphs: [Range<Int>], size: CGSize) {
        guard let match, let end = paragraphs.last?.upperBound, end > 0 else { return }
        y = size.height * CGFloat(match.lowerBound) / CGFloat(end)

        var zero: Text.Layout.CharacterIndex?
        let lines: [Int?] = layout.map { line in
            // A right-to-left run counts down, so its lowest is at one end or
            // the other.
            let lowest = line.compactMap { run -> Text.Layout.CharacterIndex? in
                let indices = run.characterIndices
                guard let first = indices.first, let last = indices.last else { return nil }
                return min(first, last)
            }.min()
            if zero == nil { zero = lowest }
            guard let zero, let lowest else { return nil }
            return zero.distance(to: lowest)
        }
        guard let zero, let offsets = TranscriptLineStarts.offsets(lines: lines, paragraphs: paragraphs) else { return }
        let starts = lines.enumerated().map { index, lowest in lowest.map { offsets[index] + $0 } }
        let firstLine = starts.lastIndex { $0.map { $0 <= match.lowerBound } ?? false } ?? 0
        for index in firstLine..<layout.count {
            guard let start = starts[index] else { continue }
            guard start < match.upperBound else { break }
            var hit: CGRect?
            let line = layout[index]
            for run in line {
                for (position, character) in run.characterIndices.enumerated()
                where match.contains(offsets[index] + zero.distance(to: character)) {
                    // The last glyph of a clamped transcript is its "…".
                    if layout.isTruncated, index == layout.count - 1, position == run.count - 1,
                       run == line.last { continue }
                    let rect = run[position..<(position + 1)].typographicBounds.rect
                    hit = hit?.union(rect) ?? rect
                }
            }
            if let hit { rects.append(hit) }
        }
        if let first = rects.first { y = first.midY }
    }
}
