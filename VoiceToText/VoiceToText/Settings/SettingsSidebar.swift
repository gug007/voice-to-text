import AppKit
import SwiftUI

// MARK: - Sidebar
//
// A search field, then two groups driven by an explicit array
// (`SettingsView.sidebarGroups`), each under a small header:
//
//   [ Search ]
//   Dictate     General, Conversations, History
//   Configure   Shortcut, Models, Actions, Corrections, iPhone, Updates
//
// Selection is one capsule at 28pt row height, ink at 22% under a semibold
// title, that slides between rows via `matchedGeometryEffect` on
// `Motion.select`. The pinned footer is a live status chip ("Ready · GPT
// Transcribe") that opens Models; while a conversation records it is a small
// recorder instead (`SidebarRecorder`).
//
// While the field has text the groups give way to results from
// `SettingsIndex`: a title and its breadcrumb each. ↑ ↓ walk them and Return
// or a click opens one — the pane, any disclosure hiding the setting, and the
// row itself, scrolled into view and glowing (`SettingsReveal`). The results
// stay until the field is cleared (Esc), so the next one is a click away.
//
// WHY NOT `List(selection:)`: macOS draws the sidebar selection highlight in the
// NSTableView row view, below anything `.listRowBackground` can reach, so a List
// cannot host a custom capsule — the two highlights would stack. Rows are
// therefore buttons; arrow-key navigation is re-implemented below.

/// One block of sidebar rows. `title` is its header and its VoiceOver
/// container label.
struct SidebarGroup: Identifiable {
    let title: String
    let sections: [SettingsView.Section]
    var id: String { title }
}

/// What the sidebar's selected row, and the result the keys are on, sit on.
private enum SidebarSelection {
    /// Ink at 22%: with the semibold title, enough to tell the row apart
    /// without a colour.
    static let fill = Palette.accent.opacity(0.22)
    /// The icon column every row and result shares.
    static let iconWidth: CGFloat = 18
}

struct SettingsSidebar: View {
    @Binding var selection: SettingsView.Section

    @Namespace private var selectionPill
    @FocusState private var isFocused: Bool
    @Environment(\.motion) private var motion
    /// The search field's text. While it has any, the sidebar lists results.
    @State private var query = ""
    /// What `query` finds, matched when it changes rather than on every pass
    /// (each ↑ ↓ is one).
    @State private var results: [SettingsIndex.Entry] = []
    /// The result ↑ ↓ are on and Return opens.
    @State private var cursor = 0
    /// Bumped by ⌘F; the field takes focus when it changes.
    @State private var searchFocusRequest = 0

    /// Flattened row order — what the arrow keys walk.
    private var orderedSections: [SettingsView.Section] {
        SettingsView.sidebarGroups.flatMap(\.sections)
    }

    private var isSearching: Bool { SettingsIndex.isActive(query) }

    var body: some View {
        VStack(spacing: 0) {
            SidebarSearchField(
                text: $query,
                focusRequest: searchFocusRequest,
                // The list's keys, from the field too — so they work the same
                // when the window opens with the field focused.
                onMove: { delta in move(by: delta) != .ignored },
                onSubmit: { submit() != .ignored },
                onExit: { isFocused = true }
            )
            .padding(.horizontal, Space.s4)
            .padding(.top, Space.s2)

            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if isSearching {
                            SidebarSearchResults(
                                query: query,
                                results: results,
                                cursor: cursor,
                                namespace: selectionPill
                            ) { index in
                                choose(at: index)
                                // As a row click does: the keys carry on
                                // from the list.
                                isFocused = true
                            }
                        } else {
                            paneGroups
                        }
                    }
                    .padding(.horizontal, Space.s4)
                    .padding(.vertical, Space.s5)
                }
                .accessibilityLabel("Settings sections")
                // The least scrolling that keeps the keys' result in view.
                .onChange(of: cursor) { _, index in
                    guard isSearching, results.indices.contains(index) else { return }
                    withAnimation(motion.select) { proxy.scrollTo(results[index].id) }
                }
            }
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onKeyPress(.upArrow) { move(by: -1) }
            .onKeyPress(.downArrow) { move(by: 1) }
            .onKeyPress(.return) { submit() }
            .onKeyPress(.escape) {
                guard isSearching else { return .ignored }
                query = ""
                return .handled
            }

            if StarPrompt.shared.isAsking {
                SidebarStarCard()
                    .transition(.opacity)
            }

            SidebarStatusChip()
        }
        .animation(motion.layout, value: StarPrompt.shared.isAsking)
        .background(Palette.sidebar.ignoresSafeArea())
        .background { searchShortcut }
        .onChange(of: query) { _, newQuery in
            results = SettingsIndex.search(newQuery)
            cursor = 0
            SettingsReveal.shared.isSearching = SettingsIndex.isActive(newQuery)
        }
        .onDisappear { SettingsReveal.shared.isSearching = false }
    }

    /// The two groups of panes under their headers.
    private var paneGroups: some View {
        VStack(alignment: .leading, spacing: Space.s5) {
            ForEach(SettingsView.sidebarGroups) { group in
                VStack(alignment: .leading, spacing: Space.s1) {
                    SidebarHeader(group.title)
                        // The group's container label says it already.
                        .accessibilityHidden(true)
                    ForEach(group.sections) { section in
                        SidebarRow(
                            section: section,
                            isSelected: selection == section,
                            namespace: selectionPill
                        ) {
                            selection = section
                            // Clicking a row hands focus to the column
                            // so the arrow keys keep working from there.
                            isFocused = true
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(group.title)
            }
        }
        .animation(motion.select, value: selection)
    }

    /// ⌘F has no menu item to sit on, so an invisible button carries it —
    /// except on History, whose own ⌘F searches the transcripts.
    @ViewBuilder
    private var searchShortcut: some View {
        if selection != .history {
            HiddenShortcutButton("Search Settings", key: "f") { searchFocusRequest += 1 }
        }
    }

    // MARK: Keys

    /// ↑ ↓ on the list: the panes, or the results while searching.
    private func move(by delta: Int) -> KeyPress.Result {
        if isSearching {
            moveCursor(by: delta)
            return .handled
        }
        let all = orderedSections
        guard let index = all.firstIndex(of: selection) else { return .ignored }
        let next = index + delta
        guard all.indices.contains(next) else { return .handled }
        selection = all[next]
        return .handled
    }

    /// Moves the keys' result without opening it, and says which it is —
    /// VoiceOver is still in the search field.
    private func moveCursor(by delta: Int) {
        guard !results.isEmpty else { return }
        let next = min(max(cursor + delta, 0), results.count - 1)
        guard next != cursor else { return }
        cursor = next
        AccessibilityNotification.Announcement(SidebarSearchResults.spokenLabel(for: results[next])).post()
    }

    /// Return on the list or in the field: opens the keys' result while
    /// searching.
    private func submit() -> KeyPress.Result {
        guard isSearching else { return .ignored }
        choose(at: cursor)
        return .handled
    }

    /// Opens a result: its pane now, then `SettingsReveal` opens what hides
    /// it and lands on its row.
    private func choose(at index: Int) {
        guard results.indices.contains(index),
              let pane = SettingsView.Section(results[index].pane) else { return }
        cursor = index
        selection = pane
        SettingsReveal.shared.reveal(results[index])
    }
}

extension SettingsView.Section {
    /// The section a search result lives in. The index names panes by these
    /// raw values and spells out their titles for matching; a debug build
    /// stops if the two drift apart.
    init?(_ pane: SettingsIndex.Pane) {
        guard let section = Self(rawValue: pane.rawValue) else {
            assertionFailure("SettingsIndex.Pane.\(pane) has no sidebar section")
            return nil
        }
        assert(section.title == pane.title, "SettingsIndex titles \(pane) “\(pane.title)”, the sidebar “\(section.title)”")
        self = section
    }
}

// MARK: - Header

/// "Dictate", "Configure", "3 Results": the small Title Case header the
/// app's menus and popovers use, inset to the rows' icon column.
private struct SidebarHeader: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Typo.sidebarHeader)
            .foregroundStyle(Palette.inkMuted)
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Results

/// What the sidebar lists while searching: a count, then each result as its
/// title over its breadcrumb, or a line saying nothing matched.
private struct SidebarSearchResults: View {
    let query: String
    let results: [SettingsIndex.Entry]
    let cursor: Int
    let namespace: Namespace.ID
    let onChoose: (Int) -> Void

    @Environment(\.motion) private var motion

    /// "Remove silence, Conversations › Recording Options".
    static func spokenLabel(for entry: SettingsIndex.Entry) -> String {
        "\(entry.title), \(entry.breadcrumb)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            SidebarHeader(header)
                .accessibilityAddTraits(.isHeader)
            if results.isEmpty {
                Text("Nothing matches “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.s4)
            }
            ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                SearchResultRow(
                    entry: entry,
                    isSelected: index == cursor,
                    namespace: namespace
                ) {
                    onChoose(index)
                }
                .id(entry.id)
            }
        }
        .animation(motion.select, value: cursor)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search results")
    }

    private var header: String {
        switch results.count {
        case 0: return "No Results"
        case 1: return "1 Result"
        default: return "\(results.count) Results"
        }
    }
}

/// One result: the pane's icon, the setting's title, and where it lives.
private struct SearchResultRow: View {
    let entry: SettingsIndex.Entry
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.motion) private var motion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
                Image(systemName: SettingsView.Section(entry.pane)?.icon ?? "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.inkMuted)
                    .frame(width: SidebarSelection.iconWidth, alignment: .center)
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(entry.title)
                        .typo(isSelected ? .headline : .body)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    Text(entry.breadcrumb)
                        .typo(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s3)
            .background {
                if isSelected {
                    shape
                        .fill(SidebarSelection.fill)
                        // Its own pill, so leaving the results never morphs
                        // the panes' capsule into a card.
                        .matchedGeometryEffect(id: "sidebar.searchSelection", in: namespace)
                } else if isHovering {
                    shape.fill(Palette.wellFill)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(motion.hover) { isHovering = hovering }
        }
        .help(SidebarSearchResults.spokenLabel(for: entry))
        .accessibilityLabel(SidebarSearchResults.spokenLabel(for: entry))
        .accessibilityHint("Shows this setting")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Row

private struct SidebarRow: View {
    let section: SettingsView.Section
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    /// Radius.sidebarRow (28) is the row *height* the capsule is built from —
    /// a capsule's radius is half its height, so one number defines both.
    private let rowHeight = Radius.sidebarRow

    @State private var isHovering = false
    @Environment(\.motion) private var motion

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s4) {
                Image(systemName: section.icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: SidebarSelection.iconWidth, alignment: .center)
                Text(section.title)
                    .typo(isSelected ? .headline : .body)
                Spacer(minLength: 0)
                badge
            }
            // Icon and label share one derived colour — nothing in this view
            // tracks the selection tint by hand. Weight, not colour, marks
            // the selected row.
            .foregroundStyle(isSelected ? Palette.accent : Palette.ink)
            .padding(.horizontal, Space.s4)
            .frame(height: rowHeight)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(SidebarSelection.fill)
                        // ONE pill for the whole sidebar: it slides between
                        // rows rather than fading out and in somewhere else.
                        .matchedGeometryEffect(id: "sidebar.selection", in: namespace)
                } else if isHovering {
                    Capsule(style: .continuous)
                        .fill(Palette.wellFill)
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(motion.hover) { isHovering = hovering }
        }
        .accessibilityLabel(section.badge.map { "\(section.title), \($0.spoken)" } ?? section.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .help(section.title)
    }

    @ViewBuilder
    private var badge: some View {
        switch section.badge {
        case .dot:
            Circle()
                .fill(Palette.accent)
                .frame(width: 6, height: 6)
        case .waiting(let count):
            Text(UntranscribedBadge.label(count))
                .typo(.mono)
                .foregroundStyle(isSelected ? Palette.accent : Palette.inkMuted)
        case nil:
            EmptyView()
        }
    }
}

// MARK: - Footer: star prompt

private struct SidebarStarCard: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(alignment: .center, spacing: Space.s2) {
                Text("Enjoying VoiceToText?")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                IconButton("xmark", label: "Don't show again") {
                    StarPrompt.shared.markAnswered()
                }
            }
            Text("A star on GitHub helps other people find it.")
                .typo(.caption)
                .foregroundStyle(Palette.inkMuted)
            StarOnGitHubLink(font: Typo.captionMedium)
        }
        .padding(.leading, Space.s4)
        .padding(.trailing, Space.s2)
        .padding(.top, Space.s2)
        .padding(.bottom, Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Palette.wellFill))
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.5))
        .padding(.horizontal, Space.s3)
        .padding(.top, Space.s2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Star VoiceToText on GitHub")
    }
}

// MARK: - Footer: live status chip

/// The sidebar footer, the app's one labelled status readout:
///
///   ● Ready
///   ☁ Dictation · GPT Transcribe
///   💻 Conversations · Parakeet TDT v3   (only when it differs)
///
/// Clicking opens the dictation-model menu (`ActiveModelMenu`); "All Models…"
/// opens Models, where the conversation model is set. A conversation being
/// recorded takes the chip's place with its clock, meter and Stop.
private struct SidebarStatusChip: View {
    private var registry: ModelRegistry { .shared }
    @Environment(\.motion) private var motion

    /// The conversation model, when it isn't the dictation model.
    private var separateConversationModel: ModelDescriptor? {
        guard let conversation = registry.conversationModel,
              conversation.id != registry.activeModel?.id else { return nil }
        return conversation
    }

    private var isRecordingConversation: Bool { MeetingController.shared.state == .recording }

    var body: some View {
        Group {
            if isRecordingConversation {
                SidebarRecorder()
                    .transition(.opacity)
            } else {
                chip
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Space.s3)
        .padding(.bottom, Space.s4)
        .padding(.top, Space.s2)
        .animation(motion.layout, value: isRecordingConversation)
    }

    private var chip: some View {
        let status = AppStatus.current()

        return ActiveModelMenu(menuTitle: "Dictation model") {
            VStack(alignment: .leading, spacing: Space.s1) {
                // The chevron rides on the status line so the model lines
                // below get the chip's full width.
                HStack(spacing: Space.s3) {
                    StatusDot(status.tone)
                    // A long status shrinks to fit rather than lose its end.
                    Text(status.title)
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: Space.s2)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.inkMuted)
                        .accessibilityHidden(true)
                }
                RoleModelLine(role: "Dictation", model: registry.activeModel)
                if let conversation = separateConversationModel {
                    RoleModelLine(role: "Conversations", model: conversation)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(SidebarChipButtonStyle())
        .help("\(spokenLine(status)). Click to change the dictation model.")
        .accessibilityLabel("Status: \(spokenLine(status))")
        // Not the whole status: a download's percentage would fade at every step.
        .animation(motion.layout, value: status.tone)
        .task { await AccessibilityStatus.shared.observe() }
    }

    private func spokenLine(_ status: AppStatus) -> String {
        var parts = [status.title]
        if let model = registry.activeModel { parts.append("Dictation: \(model.nameWithSource)") }
        if let conversation = separateConversationModel { parts.append("Conversations: \(conversation.nameWithSource)") }
        return parts.joined(separator: ". ")
    }
}

/// "☁ Dictation · GPT Transcribe": the source glyph, the role, the model.
private struct RoleModelLine: View {
    let role: String
    let model: ModelDescriptor?

    var body: some View {
        HStack(spacing: Space.s2) {
            Image(systemName: model?.sourceSymbol ?? "questionmark.circle")
                .font(.system(size: 9, weight: .medium))
                .frame(width: 12)
                .accessibilityHidden(true)
            Text("\(role) · \(model?.sectionedDisplayName ?? "None")")
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .typo(.caption)
        .foregroundStyle(Palette.inkMuted)
    }
}

/// The chip's surface: well fill at rest, deeper on hover and press.
private struct SidebarChipButtonStyle: ButtonStyle {
    @Environment(\.motion) private var motion
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        configuration.label
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s3 + 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(fill(isPressed: configuration.isPressed)))
            .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.5))
            .contentShape(shape)
            .onHover { isHovering = $0 }
            .animation(motion.hover, value: isHovering)
    }

    private func fill(isPressed: Bool) -> Color {
        if isPressed { return Palette.ink.opacity(0.12) }
        return isHovering ? Palette.ink.opacity(0.08) : Palette.wellFill
    }
}
