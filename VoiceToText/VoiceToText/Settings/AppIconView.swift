import AppKit
import SwiftUI

/// The icons of the apps takes were pasted into, by bundle ID. Looked up off
/// the main actor and kept for the session: a lookup asks Launch Services and
/// reads the icon from disk, too slow to do as rows scroll by.
@Observable
@MainActor
final class AppIconCache {
    static let shared = AppIconCache()

    enum Icon {
        case loading
        /// The app is no longer on this Mac.
        case missing
        case image(CGImage)
    }

    private var icons: [String: Icon] = [:]

    private init() {}

    func icon(for bundleID: String) -> Icon { icons[bundleID] ?? .loading }

    func load(_ bundleID: String) {
        guard icons[bundleID] == nil else { return }
        icons[bundleID] = .loading
        Task {
            let image = await Task.detached(priority: .utility) { Self.image(for: bundleID) }.value
            icons[bundleID] = image.map(Icon.image) ?? .missing
        }
    }

    /// Drawn at the size it is shown, for a Retina display.
    private nonisolated static func image(for bundleID: String) -> CGImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let side = AppIconView.side * 2
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        return NSWorkspace.shared.icon(forFile: url.path)
            .cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}

/// An app's icon at caption size; nothing for an app that is gone, so its name
/// stands alone.
struct AppIconView: View {
    nonisolated static let side: CGFloat = 14

    let bundleID: String

    var body: some View {
        Group {
            switch AppIconCache.shared.icon(for: bundleID) {
            case .loading:
                Color.clear.frame(width: Self.side, height: Self.side)
            case .missing:
                EmptyView()
            case .image(let image):
                Image(decorative: image, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: Self.side, height: Self.side)
            }
        }
        .onAppear { AppIconCache.shared.load(bundleID) }
        .accessibilityHidden(true)
    }
}
