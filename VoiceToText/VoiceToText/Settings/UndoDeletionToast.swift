import SwiftUI

/// A minimal, iOS-style "Undo" toast shown briefly after a recording (or a Clear
/// All) is deleted, or an insight or transcript version removed from one. A
/// floating glass pill at the bottom of the History /
/// Conversations panes: a label and a single Undo action. Tapping Undo restores
/// the recording; otherwise the deletion commits when the store's grace window
/// elapses. The only countdown chrome is a small ring inside Undo that drains
/// over that window; the pointer on the toast holds it, and the commit with it.
///
/// This is glass surface #3 of the inventory in `GlassSurface.swift`. It used to
/// hand-roll its own `.regularMaterial` + stroke, which meant Reduce
/// Transparency flattened the HUD and left the toast translucent over it —
/// `glassSurface` owns both now, on every OS version and both accessibility
/// branches. Elevation stays here (see `reduceTransparency` below): the glass
/// modifier deliberately carries no shadow, because two of its four call sites
/// are popovers whose own window already draws one.
struct UndoDeletionToast: View {
    let title: String
    /// A smaller second line: which recording it was.
    var detail: String?
    /// The window the deletion commits on, when the caller has one to show.
    var countdown: UndoCountdown?
    /// Off while a newer undo on the same pane holds ⌘Z (see `UndoButton`).
    var takesCommandZ = true
    let onUndo: () -> Void

    /// L3 elevation is the one thing `glassSurface` does NOT own — it applies
    /// blur, hairline and the opaque fallback, and the HUD adds its own shadow
    /// on top of it for exactly the same reason. Without this the toast is the
    /// only floating surface in the app with no elevation on macOS 15, where the
    /// fallback is plain `.regularMaterial`, and it reads as part of the list it
    /// is supposed to be sitting above.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: Space.s5) {
            Image(systemName: "trash")
                .font(Typo.headline)
                .foregroundStyle(Palette.inkMuted)

            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title)
                    .typo(.headline)
                    .foregroundStyle(Palette.ink)
                if let detail {
                    Text(detail)
                        .typo(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.inkMuted)
                        .truncationMode(.middle)
                }
            }
            .lineLimit(1)

            Spacer(minLength: Space.s5)

            UndoButton(countdown: countdown, takesCommandZ: takesCommandZ, action: onUndo)
                .help("Undo (⌘Z)")
                .accessibilityLabel("Undo deletion")
        }
        .padding(.horizontal, Space.s6)
        .padding(.vertical, Space.s5)
        .glassSurface(in: Capsule())
        .floatingShadow(reduceTransparency: reduceTransparency)
        .frame(maxWidth: 460)
        .undoNotice(countdown: countdown, announcing: [title, detail].compactMap { $0 }.joined(separator: ". "))
    }
}

/// The Undo every undo notice offers: the window's ring, when there is one,
/// beside "Undo", on ⌘Z. The caller adds the help and VoiceOver label that
/// say what it undoes.
struct UndoButton: View {
    var countdown: UndoCountdown?
    /// Off while another Undo on the same pane holds ⌘Z: of two buttons on
    /// one key equivalent, SwiftUI fires whichever it finds first, so the
    /// caller gives the key to the newer one.
    var takesCommandZ = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s3) {
                if let countdown {
                    UndoCountdownRing(countdown: countdown)
                }
                Text("Undo")
            }
        }
        .buttonTier(.secondary)
        .keyboardShortcut(takesCommandZ ? KeyboardShortcut("z", modifiers: .command) : nil)
    }
}

extension View {
    /// What an undo notice does around its `UndoButton`: the pointer on the
    /// notice holds `countdown`, and VoiceOver hears "<subject>. Undo
    /// available." as it appears — an insertion isn't reliably announced, and
    /// the notice must never be the only way to learn undo exists.
    func undoNotice(countdown: UndoCountdown?, announcing subject: String) -> some View {
        self
            .onHover { countdown?.setPaused($0) }
            // Taken away under the pointer, it never sees the pointer leave.
            .onDisappear { countdown?.setPaused(false) }
            .onAppear {
                var message = AttributedString(subject + ". Undo available.")
                message.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(message).post()
            }
    }
}

/// Bottom overlay that surfaces the store's current `pendingDeletion`, or the
/// insight or version just removed from a recording (`undoableRemoval`), as an
/// `UndoDeletionToast`: one at a time, the newer. Drop it on a pane as an
/// `.overlay`. It fills the pane but only intercepts hits while a toast is
/// showing, so it never blocks the list underneath. Honors Reduce Motion.
struct UndoDeletionBar: View {
    let store: RecordingHistoryStore
    /// The pane's rows, so bringing an insight back also shows it.
    @Binding var insightTabs: [UUID: InsightTab]
    @Binding var expandedID: UUID?
    /// Off while a newer undo on the pane holds ⌘Z (see `UndoButton`).
    var takesCommandZ = true
    @Environment(\.motion) private var motion

    var body: some View {
        let removal = store.undoableRemoval
        let title = store.pendingDeletion.map { Self.title(for: $0) } ?? removal?.piece.removedTitle
        return FloatingBottomBar(item: title, animationValue: title != nil) { title in
            UndoDeletionToast(
                title: title,
                detail: store.pendingDeletion.flatMap { Self.detail(for: $0) },
                countdown: store.undoCountdown,
                takesCommandZ: takesCommandZ
            ) {
                if let removal {
                    store.undoPendingRemoval()
                    insightTabs[removal.entryID] = removal.piece.insightKind?.tab ?? .transcript
                    withAnimation(motion.layout) { expandedID = removal.entryID }
                } else {
                    store.undoPendingDeletion()
                }
            }
        }
    }

    /// The toast line, derived from what was deleted: Clear All reads "All
    /// recordings deleted", a selection is counted, and a single one names its
    /// kind.
    private static func title(for pending: RecordingHistoryStore.PendingDeletion) -> String {
        guard pending.entries.count == 1, let entry = pending.entries.first else {
            return pending.isClearAll
                ? "All recordings deleted"
                : HistorySelection.deletionTitle(count: pending.entries.count)
        }
        return (entry.source ?? .dictation) == .meeting ? "Conversation deleted" : "Recording deleted"
    }

    /// "Today at 14:07 · 1 h 34 min", or an imported file's name in place of
    /// the date. Nil for more than one recording.
    private static func detail(for pending: RecordingHistoryStore.PendingDeletion) -> String? {
        guard pending.entries.count == 1, let entry = pending.entries.first else { return nil }
        let name = entry.sourceFileName ?? RecordingDateFormat.rowLabel(entry.createdAt)
        return "\(name) · \(RecordingRow.durationLabel(entry.durationSeconds))"
    }
}

/// The bottom-of-pane slot the Undo toasts and the History selection bar float
/// in. It fills the pane but only takes hits while something is showing, and
/// enters on the HUD's spring: both are L3 glass arriving over content, and
/// under Reduce Motion both collapse to the 0.15s fade.
struct FloatingBottomBar<Value: Equatable, Content: View>: View {
    private let content: Content?
    private let animationValue: Value
    @Environment(\.motion) private var motion

    init<Item>(item: Item?, animationValue: Value, @ViewBuilder content: (Item) -> Content) {
        self.content = item.map(content)
        self.animationValue = animationValue
    }

    init(isPresented: Bool, animationValue: Value, @ViewBuilder content: () -> Content) {
        self.content = isPresented ? content() : nil
        self.animationValue = animationValue
    }

    var body: some View {
        ZStack {
            if let content {
                content
                    .padding(.horizontal, Space.s7)
                    .padding(.bottom, Space.s7)
                    .transition(
                        motion.reduceMotion
                        ? .opacity
                        : .move(edge: .bottom).combined(with: .opacity)
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(content != nil)
        .animation(motion.hudEnter, value: animationValue)
    }
}
