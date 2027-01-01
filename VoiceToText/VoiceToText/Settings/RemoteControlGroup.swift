import CoreImage.CIFilterBuiltins
import SwiftUI

struct IPhonePane: View {
    static let appStoreURL = URL(string: "https://apps.apple.com/us/app/voice-to-text-offline-ai/id6835456541")!

    var body: some View {
        PaneScaffold {
            SettingsGroup {
                appRow
                    .settingsRowPadding()
                    .settingsAnchor(SettingsIndex.Anchor.iPhoneApp)
            }
            RemoteControlGroup()
        }
    }

    /// A `StatusRow` with its link under the text, leaving the end of the row
    /// to the code: the app belongs on the phone in the user's hand, and the
    /// link opens on this Mac.
    private var appRow: some View {
        HStack(alignment: .center, spacing: Space.s5) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
                Image(systemName: "iphone")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s1) {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text("Voice to Text for iPhone")
                            .typo(.body)
                            .foregroundStyle(Palette.ink)
                        Text("Free on the App Store. It records and transcribes on the phone, and controls this Mac with the switch below. Scan the code with your iPhone's camera to get it.")
                            .typo(.caption)
                            .foregroundStyle(Palette.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    ExternalLink("App Store", destination: Self.appStoreURL, font: Typo.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            AppStoreCode()
        }
    }
}

/// The App Store page as a QR code, drawn on this Mac. Black on white in dark
/// mode too, with the white margin a camera needs to find it.
private struct AppStoreCode: View {
    /// Whole points, so the squares keep hard edges.
    private static let pointsPerSquare: CGFloat = 2
    private static let image: CGImage? = {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(IPhonePane.appStoreURL.absoluteString.utf8)
        // Nothing smudges a code on a screen: fewer, larger squares instead.
        filter.correctionLevel = "L"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }()

    var body: some View {
        if let image = Self.image {
            Image(image, scale: 1, label: Text("QR code for the App Store page"))
                .interpolation(.none)
                .resizable()
                .frame(
                    width: CGFloat(image.width) * Self.pointsPerSquare,
                    height: CGFloat(image.height) * Self.pointsPerSquare
                )
                // The image brings one square of margin; a code needs four.
                .padding(3 * Self.pointsPerSquare)
                .background(Color.white, in: RoundedRectangle(cornerRadius: Radius.minimum, style: .continuous))
        }
    }
}

/// The iPhone pane's settings: the switch for
/// `RemoteControlController`, the Tailscale account it signs in with, and
/// whether the phone has been here. The rows below the switch only exist
/// while it is on, because nothing below it runs while it is off.
struct RemoteControlGroup: View {
    @Bindable private var remote = RemoteControlController.shared
    @Environment(\.motion) private var motion

    var body: some View {
        SettingsGroup(footer: footer) {
            SettingsRow(
                "Control from iPhone",
                caption: "Start and stop conversations, read them and play them back from the iPhone app.",
                isOn: $remote.isEnabled
            )
            if remote.isEnabled {
                SettingsRow(
                    "Let iPhone listen live",
                    caption: "Hear the conversation on your iPhone while this Mac records it. The Mac shows when an iPhone is listening.",
                    isOn: $remote.liveListenEnabled
                )
                // Whatever state it is in, and whatever its title says.
                accountRow
                    .settingsAnchor(SettingsIndex.Anchor.tailscale)
                if remote.tailnet.state.isRunning {
                    connectionRow
                }
            }
        }
        .animation(motion.layout, value: remote.isEnabled)
        .animation(motion.layout, value: remote.tailnet.state)
        .animation(motion.layout, value: remote.liveListeners)
    }

    private var footer: String {
        remote.isEnabled
            ? "Sign in to the same Tailscale account in Voice to Text on your iPhone. Only devices on that account can connect."
            : "Connects through Tailscale, built into the app. Nothing connects until you turn this on."
    }

    @ViewBuilder
    private var accountRow: some View {
        switch remote.tailnet.state {
        case .off, .starting:
            SettingsRow("Tailscale", caption: "Starting…") {
                ProgressView().controlSize(.small).accessibilityLabel("Starting Tailscale")
            }
        case .connecting:
            SettingsRow("Tailscale", caption: "Connecting…") {
                ProgressView().controlSize(.small).accessibilityLabel("Connecting to Tailscale")
            }
        case .signedOut:
            SettingsRow("Tailscale", caption: "Sign in with the account your iPhone uses.") {
                Button("Sign in with Tailscale") { remote.signIn() }
                    .buttonTier(.secondary)
            }
        case .needsLogin:
            SettingsRow("Tailscale", caption: "Finish signing in in your browser.") {
                HStack(spacing: Space.s4) {
                    Button("Cancel") { remote.cancelSignIn() }
                        .buttonTier(.tertiary)
                    Button("Open Sign-In Page") { remote.openSignInPage() }
                        .buttonTier(.secondary)
                }
            }
        case .running(let account):
            SettingsRow("Signed in as \(account)", caption: "Tailscale") {
                Button("Sign Out") { remote.signOut() }
                    .buttonTier(.secondary)
            }
        case .failed(let message):
            StatusRow(.error, title: "Tailscale", message: message) {
                Button("Try Again") { remote.retry() }
                    .buttonTier(.secondary)
            }
            .settingsRowPadding()
        case .refused(let message):
            StatusRow(.error, title: "Tailscale", message: message) {
                Button("Sign Out") { remote.signOut() }
                    .buttonTier(.secondary)
            }
            .settingsRowPadding()
        }
    }

    @ViewBuilder
    private var connectionRow: some View {
        if let error = remote.listenError {
            StatusRow(.error, title: "Can't accept connections", message: error)
                .settingsRowPadding()
        } else if remote.liveListeners > 0 {
            StatusRow(
                icon: "iphone.radiowaves.left.and.right",
                tint: Palette.signalLive,
                title: remote.liveListeners == 1 ? "iPhone listening" : "\(remote.liveListeners) iPhones listening",
                message: "Hearing this conversation live."
            )
            .settingsRowPadding()
        } else if let client = remote.lastClient {
            StatusRow(
                icon: "iphone",
                tint: Palette.signalReady,
                title: "Last connected: \(client.name)",
                message: client.at.formatted(.relative(presentation: .named))
            )
            .settingsRowPadding()
        } else {
            StatusRow(
                icon: "iphone",
                tint: Palette.inkMuted,
                title: "Waiting for your iPhone",
                message: "Open Voice to Text on the iPhone and sign in there too."
            )
            .settingsRowPadding()
        }
    }
}
