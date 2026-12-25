import SwiftUI

/// One frame of a recording's screen video with play on it, at the head of its
/// row. A click opens the video. The same size whatever it shows, so a list
/// doesn't move as its frames arrive.
struct ScreenVideoThumbnail: View {
    let url: URL
    /// "Watch screen video from today at 15:00".
    let label: String
    /// False while selecting: only a picture then, and the row takes the click.
    let isInteractive: Bool
    let action: () -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.increaseContrast) private var increaseContrast
    @Environment(\.motion) private var motion
    @State private var thumbnail: ScreenVideoThumbnails.Thumbnail?
    @State private var isHovering = false

    static let size = CGSize(width: 96, height: 58)
    private static let badge: CGFloat = 24

    private var image: CGImage? {
        switch thumbnail {
        case .image(let image): return image
        case .unreadable, .missing: return nil
        case nil: return ScreenVideoThumbnails.shared.cached(url)
        }
    }

    private var isMissing: Bool {
        if case .missing = thumbnail { return true }
        return false
    }

    var body: some View {
        Button(action: action) { picture }
            .buttonStyle(.plain)
            .disabled(isMissing)
            // Not disabled while selecting, which would grey the picture.
            .allowsHitTesting(isInteractive)
            .focusable(isInteractive && !isMissing)
            .onHover { isHovering = $0 }
            .animation(motion.hover, value: isHovering)
            .help(isMissing ? "The video's file is missing" : label)
            .accessibilityLabel(isMissing ? "Screen video, file missing" : label)
            .accessibilityHidden(!isInteractive)
            .task(id: url) {
                let pixels = CGSize(width: Self.size.width * displayScale, height: Self.size.height * displayScale)
                var loaded = await ScreenVideoThumbnails.shared.thumbnail(of: url, covering: pixels)
                if case .missing = loaded {
                    // A new recording's row can be here before its video has
                    // been moved in beside it.
                    try? await Task.sleep(for: .seconds(1.5))
                    guard !Task.isCancelled else { return }
                    loaded = await ScreenVideoThumbnails.shared.thumbnail(of: url, covering: pixels)
                }
                if let loaded { thumbnail = loaded }
            }
    }

    private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return ZStack {
            Palette.wellFill
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .scaledToFill()
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipped()
                if isInteractive { playBadge }
            } else {
                Image(systemName: "film")
                    .font(Typo.title)
                    .foregroundStyle(Palette.inkFaint(increaseContrast: increaseContrast))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(isHovering && isInteractive
                ? Palette.hairlineHover(increaseContrast: increaseContrast)
                : Palette.hairline(increaseContrast: increaseContrast))
        }
        .contentShape(shape)
    }

    /// Ink on the plate's own colour, so it reads on any frame.
    private var playBadge: some View {
        Image(systemName: "play.fill")
            .font(Typo.caption)
            .foregroundStyle(Palette.ink)
            .frame(width: Self.badge, height: Self.badge)
            .background(Circle().fill(isHovering
                ? Palette.plateHover(increaseContrast: increaseContrast)
                : Palette.plate))
            .overlay(Circle().strokeBorder(Palette.hairline(increaseContrast: increaseContrast)))
    }
}
