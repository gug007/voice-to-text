import Foundation

/// History's keyboard selection: the one row ↑ and ↓ move between, and the
/// row Space, Return, ⌘C, F and ⌫ act on. Not `HistorySelection` — that is
/// Select…'s set of rows for the batch bar; this is a single cursor, and what
/// it needs most is a sensible answer when the list changes under it.
/// Foundation-only so `Tests/HistoryKeyboardSelectionHarness.swift` can drive it.
nonisolated enum HistoryKeyboardSelection {
    /// The row `delta` steps from `current` in `ordered` (the rows in the order
    /// they are drawn), stopping at either end rather than wrapping — a list
    /// that jumps from the oldest recording to the newest reads as a glitch.
    /// With no current row on screen, ↓ starts at the top and ↑ at the bottom.
    static func moving(_ current: UUID?, by delta: Int, in ordered: [UUID]) -> UUID? {
        guard !ordered.isEmpty else { return nil }
        guard let current, let index = ordered.firstIndex(of: current) else {
            return delta < 0 ? ordered.last : ordered.first
        }
        return ordered[min(max(index + delta, 0), ordered.count - 1)]
    }

    /// Where the selection goes when the rows on screen change — a deletion, a
    /// filter, a search, a new recording. It stays on its row while that row
    /// is shown. When the row goes, it moves to the nearest row that was below
    /// it and still is — the one that slides up into a deleted row's place —
    /// else the nearest above; nil when none of its old neighbours are left.
    static func reconciling(_ current: UUID?, from old: [UUID], to new: [UUID]) -> UUID? {
        guard let current else { return nil }
        let shown = Set(new)
        if shown.contains(current) { return current }
        guard let index = old.firstIndex(of: current) else { return nil }
        if let below = old[(index + 1)...].first(where: shown.contains) { return below }
        return old[..<index].last(where: shown.contains)
    }
}
