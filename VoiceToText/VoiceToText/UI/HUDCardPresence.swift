import AppKit
import Observation
import OSLog
import SwiftUI

/// How a floating card comes and goes, for the cards whose panel leaves only
/// once they have faded out: what their view animates on (`HUDPresentation`),
/// and the guard on clicks aimed at whatever was there before. The
/// conversation card and the update card each have one.
@Observable
@MainActor
final class HUDCardPresence {
    /// Bumped each time the card appears from hidden, which replays its
    /// entrance (see `HUDPresentation`).
    private(set) var presentationCount = 0
    /// Set inside `hudExit` while the card leaves; the panel orders out when
    /// that animation finishes.
    private(set) var isDismissing = false
    /// When the card appeared or last changed size, on the monotonic clock.
    @ObservationIgnored private var placedAt: TimeInterval = 0
    /// Bumped by every show and every dismissal, so an exit animation that
    /// finishes after the card came back cannot order it out.
    @ObservationIgnored private var ticket = 0

    /// The card appeared, or its buttons moved: `acceptsClick` counts from now.
    func markPlaced() {
        placedAt = ProcessInfo.processInfo.systemUptime
    }

    /// A new presentation when the card was hidden (`isVisible` false) or on
    /// its way out; one already up only changes in place.
    func present(isVisible: Bool) {
        ticket &+= 1
        guard !isVisible || isDismissing else { return }
        isDismissing = false
        presentationCount &+= 1
    }

    /// Plays the card out on `hudExit`, then orders `panel` out — unless the
    /// card came back in the meantime.
    func dismiss(_ panel: HUDPanel?, placement: HUDPanelPlacement) {
        guard let panel, panel.isVisible, !isDismissing else { return }
        ticket &+= 1
        let ticket = ticket
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(Motion.hudExit(reduceMotion: reduceMotion)) {
            isDismissing = true
        } completion: { [weak self] in
            guard let self, self.ticket == ticket else { return }
            panel.orderOut(nil)
            placement.panelHidden()
        }
    }

    /// False, and logged, while the card has only just appeared or moved under
    /// the pointer. A button that pops up there must not take a click aimed at
    /// whatever was there before — see `LiveHUDState.click`.
    func acceptsClick(on label: String) -> Bool {
        let sincePlaced = ProcessInfo.processInfo.systemUptime - placedAt
        guard sincePlaced >= LiveHUDState.clickGuardAfterModeChange else {
            AppLog.hud.info("\(label, privacy: .public) click ignored \(Int(sincePlaced * 1000)) ms after it was placed")
            return false
        }
        return true
    }
}
