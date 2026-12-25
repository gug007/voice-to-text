import Observation
import SwiftUI

// MARK: - Landing on a search result
//
// Choosing a result in the sidebar (`SettingsIndex`) takes three steps that
// belong to three different views:
//
//   1. the sidebar switches `selection` to the entry's pane;
//   2. a disclosure that hides the row opens itself
//      (`.settingsDisclosure(_:isExpanded:)`), seeing `request`;
//   3. a moment later, once the pane and the disclosure's rows are on screen,
//      the first of the entry's anchors that is mounted becomes `target`, and
//      that row scrolls itself into view and glows (`.settingsAnchor(_:)`).
//
// Nothing in a pane has to know about search beyond those two modifiers, and
// every `SettingsRow` already carries the anchor for its title. (Shortcut's
// default button also reads `isSearching`, to leave Return to the results.)

/// The search result being revealed. One app-wide instance, like
/// `SettingsRouter`: the request outlives the pane swap it starts.
@Observable
@MainActor
final class SettingsReveal {
    static let shared = SettingsReveal()

    /// A result just chosen, read by disclosures. Cleared once it lands.
    struct Request: Equatable {
        let token: UUID
        let disclosure: String?
    }

    /// The row to land on: a one-shot event — anchors act on a change, never
    /// on appear, so revisiting a pane later doesn't glow again.
    struct Target: Equatable {
        let token: UUID
        let anchor: String
        /// The row was asked for to enter an API key, not found by a search.
        let opensKeyField: Bool
    }

    private(set) var request: Request?
    private(set) var target: Target?

    /// True while the sidebar lists results. Return opens the result then,
    /// so a pane's default button (Shortcut's Change) stands down: a plain
    /// key equivalent can reach the window before the focused field does.
    var isSearching = false

    /// How many views carry each anchor right now. Not observed: only read
    /// when a request resolves.
    @ObservationIgnored private var mounted: [String: Int] = [:]

    /// Long enough for the pane swap's first frame and a disclosure's rows to
    /// be built, short enough to read as one motion with the click.
    private static let settleDelay: Duration = .milliseconds(150)

    private init() {}

    /// Step 2 and 3 for `entry`; the caller has already switched panes.
    func reveal(_ entry: SettingsIndex.Entry, opensKeyField: Bool = false) {
        let request = Request(token: UUID(), disclosure: entry.disclosure)
        self.request = request
        Task { @MainActor in
            try? await Task.sleep(for: Self.settleDelay)
            // A newer choice supersedes this one.
            guard self.request == request else { return }
            self.request = nil
            guard let anchor = entry.anchors.first(where: { self.mounted[$0, default: 0] > 0 }) else { return }
            target = Target(token: request.token, anchor: anchor, opensKeyField: opensKeyField)
        }
    }

    /// Lands on `provider`'s row in Models, which opens its key field if it
    /// has no key.
    func revealKey(of provider: CloudProvider) {
        guard let entry = SettingsIndex.keyEntry(provider: provider.rawValue) else { return }
        reveal(entry, opensKeyField: true)
    }

    fileprivate func mount(_ anchor: String) {
        mounted[anchor, default: 0] += 1
    }

    fileprivate func unmount(_ anchor: String) {
        let count = mounted[anchor, default: 0] - 1
        mounted[anchor] = count > 0 ? count : nil
    }
}

// MARK: - Scroll proxy

extension EnvironmentValues {
    /// The pane's scroll view, published by `PaneScaffold`, so an anchor can
    /// scroll itself into view.
    @Entry var settingsScrollProxy: ScrollViewProxy? = nil
}

// MARK: - Anchor

/// The shape of the glow behind a revealed setting.
enum SettingsAnchorStyle {
    /// Edge to edge behind a row of a `SettingsGroup`; the plate clips it.
    case row
    /// A rounded rect a little larger than a control that sits on its own.
    case control
}

extension View {
    /// Marks this view as where the search result `id` lands: scrolled into
    /// view, centred, and given a soft fill that fades over about 1.5s.
    /// A no-op for an id `SettingsIndex` doesn't list, which is why every
    /// `SettingsRow` can call it with its title.
    ///
    /// ```swift
    /// shortcutRow(.dictation).settingsAnchor("Dictation shortcut")
    /// capturePicker.settingsAnchor(SettingsIndex.Anchor.capture, style: .control)
    /// ```
    func settingsAnchor(_ id: String, style: SettingsAnchorStyle = .row) -> some View {
        modifier(SettingsAnchorModifier(id: id, style: style, isIndexed: SettingsIndex.anchorIDs.contains(id)))
    }

    /// Opens a collapsed disclosure when a search result inside it is chosen.
    /// `id` is one of `SettingsIndex.Disclosure`.
    ///
    /// ```swift
    /// optionsGroup.settingsDisclosure(SettingsIndex.Disclosure.recordingOptions, isExpanded: $optionsExpanded)
    /// ```
    func settingsDisclosure(_ id: String, isExpanded: Binding<Bool>) -> some View {
        modifier(SettingsDisclosureModifier(id: id, isExpanded: isExpanded))
    }
}

private struct SettingsAnchorModifier: ViewModifier {
    let id: String
    let style: SettingsAnchorStyle
    let isIndexed: Bool

    @Environment(\.settingsScrollProxy) private var proxy
    @Environment(\.motion) private var motion
    @Environment(\.increaseContrast) private var increaseContrast
    @AccessibilityFocusState private var hasVoiceOverFocus: Bool
    @State private var isLit = false
    @State private var fade: Task<Void, Never>?

    private var reveal: SettingsReveal { .shared }

    func body(content: Content) -> some View {
        if isIndexed {
            content
                .background { glow }
                .id(id)
                .accessibilityFocused($hasVoiceOverFocus)
                .onAppear { reveal.mount(id) }
                .onDisappear {
                    reveal.unmount(id)
                    fade?.cancel()
                }
                .onChange(of: reveal.target) { _, target in
                    if target?.anchor == id { land() }
                }
        } else {
            content
        }
    }

    /// Ink at the hover-fill strength (doubled under Increase Contrast), so
    /// it reads as "here" rather than as a selection.
    @ViewBuilder
    private var glow: some View {
        let fill = Palette.accent.opacity(increaseContrast ? 0.18 : 0.10)
        Group {
            switch style {
            case .row:
                Rectangle().fill(fill)
            case .control:
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(fill)
                    .padding(-Space.s3)
            }
        }
        .opacity(isLit ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Scrolls the row to the middle of the pane, lights it at once, and lets
    /// it fade once the scroll has landed. VoiceOver moves to it too.
    private func land() {
        withAnimation(motion.layout) {
            proxy?.scrollTo(id, anchor: .center)
        }
        fade?.cancel()
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { isLit = true }
        hasVoiceOverFocus = true
        fade = Task { @MainActor in
            try? await Task.sleep(for: motion.revealHold)
            guard !Task.isCancelled else { return }
            withAnimation(motion.revealFade) { isLit = false }
        }
    }
}

private struct SettingsDisclosureModifier: ViewModifier {
    let id: String
    @Binding var isExpanded: Bool
    @Environment(\.motion) private var motion

    func body(content: Content) -> some View {
        content
            // On appear: the result's pane was just swapped in.
            .onAppear { openIfRequested() }
            // On change: the pane was already on screen.
            .onChange(of: SettingsReveal.shared.request) { _, _ in openIfRequested() }
    }

    private func openIfRequested() {
        guard SettingsReveal.shared.request?.disclosure == id, !isExpanded else { return }
        withAnimation(motion.layout) { isExpanded = true }
    }
}
