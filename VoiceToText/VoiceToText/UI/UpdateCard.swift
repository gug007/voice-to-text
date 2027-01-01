import AppKit
import Observation
import OSLog
import SwiftUI

/// What the update card says about a release.
struct UpdateOffer: Equatable {
    let version: String
    /// The first line of the release's notes, when they have one.
    let headline: String?

    init(version: String, notes: String) {
        self.version = version
        headline = ReleaseNotes.headline(from: notes)
    }

    var title: String { "VoiceToText \(version) is available" }

    var caption: String {
        headline ?? "You have version \(AppUpdater.shared.currentVersion). Installing quits and reopens the app."
    }
}

@Observable
@MainActor
final class UpdateCardState {
    /// Held while the card fades out, after the updater has let it go.
    var offer: UpdateOffer?
    let presence = HUDCardPresence()
}

/// Concrete for the same reason as the dictation panel's
/// `FirstMouseHostingView`. First mouse, so a button works on the first click
/// while another app is frontmost.
private final class UpdateCardHostingView: NSHostingView<UpdateCardView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The floating card that offers an update (`AppUpdater.cardOffer`). It never
/// takes the keyboard, and it leaves while the user dictates, records or
/// answers another card, and comes back when that is over.
@MainActor
final class UpdateCardPanel {
    static let shared = UpdateCardPanel()

    private var panel: HUDPanel?
    private let state = UpdateCardState()
    private var watch: Task<Void, Never>?
    private var announcedVersion: String?

    /// The bottom trailing corner: clear of the dictation card at the bottom
    /// centre, the conversation card at the top, and macOS's own notifications
    /// at the top trailing corner.
    let placement = HUDPanelPlacement(
        edge: .bottom,
        anchorsDefaultsKey: "update.card.anchors"
    ) { visible in
        NSPoint(
            x: visible.maxX - Space.s5 - HUDMetrics.callPromptCardSize.width / 2,
            y: visible.minY + Space.s5
        )
    }

    private init() {}

    /// Follows the updater's offer until it is answered or withdrawn. A clock
    /// rather than observation, as for the call prompt: a dictation over the
    /// local API and the setup window have nothing to observe.
    func follow() {
        guard watch == nil else { return }
        watch = Task {
            // A few quiet seconds first, so the card doesn't flash up between
            // one dictation and the next.
            var quiet = ScheduledInstallPolicy.Quiet()
            while let offer = AppUpdater.shared.cardOffer {
                if quiet.hasSettled(
                    isClear: !AppUpdater.shared.cardMustWait,
                    now: ProcessInfo.processInfo.systemUptime
                ) {
                    present(offer)
                } else {
                    dismiss()
                }
                try? await Task.sleep(for: .seconds(1))
            }
            dismiss()
            watch = nil
        }
    }

    private func present(_ offer: UpdateOffer) {
        let panel = ensurePanel()
        let onScreen = panel.isVisible && !state.presence.isDismissing
        guard !onScreen || state.offer != offer else { return }

        state.offer = offer
        state.presence.present(isVisible: panel.isVisible)
        if !onScreen {
            state.presence.markPlaced()
            placement.expect(cardSize: HUDMetrics.callPromptCardSize, animated: false)
            placement.applyFrame(cardSize: HUDMetrics.callPromptCardSize, animated: false)
            panel.orderFrontRegardless()
            AppLog.hud.info("Update card shown at \(String(describing: panel.frame))")
        }
        guard announcedVersion != offer.version else { return }
        announcedVersion = offer.version
        // The card never takes focus, so VoiceOver would not hear it arrive.
        AccessibilityNotification.Announcement("\(offer.title). \(offer.caption)").post()
    }

    private func dismiss() {
        state.presence.dismiss(panel, placement: placement)
    }

    /// Runs a button's answer, unless the card only just appeared under a
    /// pointer busy with something else.
    private func answer(_ action: () -> Void) {
        guard state.presence.acceptsClick(on: "Update card"), !state.presence.isDismissing else { return }
        action()
        dismiss()
    }

    private func ensurePanel() -> HUDPanel {
        if let panel { return panel }
        let p = HUDPanel.makeFloating()
        let hosting = UpdateCardHostingView(
            rootView: UpdateCardView(state: state) {
                UpdateCardPanel.shared.answer { AppUpdater.shared.installFromCard() }
            } onLater: {
                UpdateCardPanel.shared.answer { AppUpdater.shared.postponeOffer() }
            } onSkip: {
                UpdateCardPanel.shared.answer { AppUpdater.shared.skipOffer() }
            }
        )
        hosting.frame = NSRect(origin: .zero, size: p.frame.size)
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting
        placement.attach(p)
        panel = p
        return p
    }
}

struct UpdateCardView: View {
    let state: UpdateCardState
    let onInstall: () -> Void
    let onLater: () -> Void
    let onSkip: () -> Void

    var body: some View {
        if let offer = state.offer {
            VStack(alignment: .leading, spacing: HUDMetrics.gap) {
                HUDPromptHeader(icon: NSApp.applicationIconImage, title: offer.title, caption: Text(offer.caption))
                controls
                    .frame(height: HUDMetrics.controlRowHeight)
            }
            .padding(HUDMetrics.inset)
            .frame(width: HUDMetrics.callPromptCardSize.width)
            .modifier(HUDCardChrome(
                cornerRadius: Radius.hud,
                showsGrabber: true,
                placement: UpdateCardPanel.shared.placement
            ))
            .modifier(HUDPresentation(
                presentationCount: state.presence.presentationCount,
                isDismissing: state.presence.isDismissing
            ))
            .padding(HUDMetrics.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .motionEnvironment()
        }
    }

    private var controls: some View {
        HStack(spacing: Space.s4) {
            HUDButton(title: "Skip This Version", role: .secondary, action: onSkip)
                .fixedSize()
                .help("Don't offer this version again")
            Spacer(minLength: Space.s4)
            HUDButton(title: "Later", role: .secondary, action: onLater)
                .fixedSize()
                .help("Ask again in a few days. The update stays in Settings › Updates.")
                .accessibilityHint("Closes this for a few days. The update stays in Settings, Updates.")
            HUDButton(title: "Install", role: .primary, action: onInstall)
                .fixedSize()
                .help("Download the update, then quit and reopen VoiceToText")
                .accessibilityHint("Downloads the update, then quits and reopens VoiceToText")
        }
    }
}
