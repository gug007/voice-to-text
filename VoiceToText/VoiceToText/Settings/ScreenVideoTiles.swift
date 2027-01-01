import AppKit
import OSLog
import ScreenCaptureKit
import SwiftUI

/// What Screen + Audio films, one tile to a display and one for a single
/// window, each showing what is on it now. The chosen one is ringed.
struct ScreenVideoTiles: View {
    /// False without Screen Recording access: macOS would ask for it, and
    /// opening a pane is no time for that. The tiles show glyphs then.
    let showsPreviews: Bool

    private let sources = ScreenVideoSources.shared
    @State private var previews = ScreenVideoPreviews()
    @State private var window = WindowReference()
    @Environment(\.motion) private var motion

    private static let tileSize = CGSize(width: 112, height: 70)

    var body: some View {
        let source = sources.source
        VStack(alignment: .leading, spacing: Space.s4) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Self.tileSize.width, maximum: Self.tileSize.width), spacing: Space.s5, alignment: .top)],
                alignment: .leading,
                spacing: Space.s4
            ) {
                ForEach(source.tiles, id: \.self) { tile(for: $0, in: source) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("What to film")

            if let note = sources.pickerFailed ? "macOS couldn't open its window picker. Try again." : source.note {
                Text(note)
                    .typo(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if source.canChooseAnotherWindow {
                Button("Choose Another Window…", action: pickWindow)
                    .buttonStyle(TextLinkButtonStyle(font: Typo.caption))
                    .help("Choose another window to record")
                    .transition(.opacity)
            }
        }
        .background(WindowReader(reference: window))
        .animation(motion.select, value: source)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            sources.refresh()
        }
        // The last window's still isn't the new one's.
        .onChange(of: sources.pickedWindow?.id) { previews.forgetWindow() }
        .task(id: showsPreviews) {
            sources.refresh()
            guard showsPreviews else { return }
            await previews.run(size: Self.tileSize) { window.isOnScreen }
        }
    }

    @ViewBuilder
    private func tile(for tile: ScreenVideoSource.Tile, in source: ScreenVideoSource) -> some View {
        let isSelected = source.selectedTile == tile
        switch tile {
        case .whereYouStart:
            ScreenVideoTile(
                title: "Where You Start",
                symbol: "cursorarrow",
                help: "Record the display you are using when the conversation starts",
                size: Self.tileSize,
                isSelected: isSelected
            ) { sources.choose(.whereYouStart) }
        case .display(let uuid):
            if let display = source.displays.first(where: { $0.uuid == uuid }) {
                ScreenVideoTile(
                    title: display.name,
                    symbol: "display",
                    image: previews.displays[display.id],
                    help: "Record everything on \(display.name), except VoiceToText's own windows",
                    size: Self.tileSize,
                    isSelected: isSelected
                ) { sources.choose(source.choice(for: display)) }
            }
        case .window:
            windowTile(source, isSelected: isSelected)
        }
    }

    @ViewBuilder
    private func windowTile(_ source: ScreenVideoSource, isSelected: Bool) -> some View {
        if case .open = source.window, let picked = sources.pickedWindow, !picked.appName.isEmpty {
            ScreenVideoTile(
                title: picked.appName,
                detail: picked.title,
                symbol: "macwindow",
                image: previews.window,
                help: isSelected
                    ? "Choose another window to record"
                    : "Record only this window: \([picked.appName, picked.title].filter { !$0.isEmpty }.joined(separator: ", "))",
                size: Self.tileSize,
                isSelected: isSelected
            ) {
                if isSelected { pickWindow() } else { sources.choose(.window) }
            }
        } else {
            ScreenVideoTile(
                title: "One Window…",
                symbol: "macwindow",
                image: source.window == .closed ? nil : previews.window,
                help: "Choose one window to record, and nothing around it",
                size: Self.tileSize,
                isSelected: isSelected,
                action: pickWindow
            )
        }
    }

    private func pickWindow() {
        Task { _ = await sources.pickWindow() }
    }
}

private struct ScreenVideoTile: View {
    let title: String
    var detail: String = ""
    let symbol: String
    var image: CGImage?
    let help: String
    let size: CGSize
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.motion) private var motion
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        Button(action: action) {
            VStack(spacing: Space.s2) {
                ZStack {
                    shape.fill(Palette.wellFill)
                    if let image {
                        // Whole, so an ultrawide display isn't shown cropped.
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Image(systemName: symbol)
                            .font(Typo.title)
                            .foregroundStyle(Palette.inkFaint)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(
                        isSelected ? Palette.accent : (isHovering ? Palette.hairlineHover : Palette.hairline),
                        lineWidth: isSelected ? 2 : 1
                    )
                }
                VStack(spacing: 0) {
                    Text(title)
                        .foregroundStyle(isSelected ? Palette.ink : Palette.inkMuted)
                    if !detail.isEmpty {
                        Text(detail)
                            .foregroundStyle(Palette.inkFaint)
                    }
                }
                .typo(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .frame(width: size.width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(motion.hover, value: isHovering)
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.isEmpty ? title : "\(title), \(detail)")
        .accessibilityHint(help)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }
}

// MARK: - Previews

/// Small stills of the displays and the chosen window, taken again every
/// couple of seconds for as long as `run` is running.
@Observable
@MainActor
private final class ScreenVideoPreviews {
    private(set) var displays: [CGDirectDisplayID: CGImage] = [:]
    private(set) var window: CGImage?

    /// Returns when its task is cancelled, which the pane going away does.
    /// Takes nothing while `isOnScreen` is false.
    func run(size: CGSize, isOnScreen: () -> Bool) async {
        defer {
            displays = [:]
            window = nil
        }
        while !Task.isCancelled {
            if isOnScreen() { await refresh(size: size) }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func forgetWindow() { window = nil }

    private func refresh(size: CGSize) async {
        let sources = ScreenVideoSources.shared
        sources.refresh()
        // Once here rather than trusting the pane: access can be taken away
        // while it is open, and asking for a still would then prompt.
        guard ScreenCapturePermission.isGranted, !MeetingController.shared.isRecorderBusy,
              let content = try? await SCShareableContent.current else { return }
        var stills: [CGDirectDisplayID: CGImage] = [:]
        for display in content.displays {
            guard !Task.isCancelled else { return }
            let filter = SCContentFilter(display: display, excludingOwnWindowsIn: content)
            stills[display.displayID] = await still(of: filter, size: size)
        }
        guard !Task.isCancelled else { return }
        displays = stills
        if let picked = sources.pickedWindow, picked.isOpen {
            let still = await still(of: picked.filter, size: size)
            // A minimized window has nothing to show; its last still stands.
            if let still, !Task.isCancelled, sources.pickedWindow?.id == picked.id { window = still }
        } else {
            window = nil
        }
    }

    private func still(of filter: SCContentFilter, size: CGSize) async -> CGImage? {
        let content = filter.contentRect.size
        guard content.width > 0, content.height > 0 else { return nil }
        let factor = min(size.width / content.width, size.height / content.height) * 2
        let configuration = SCStreamConfiguration()
        configuration.width = max(2, Int(content.width * factor))
        configuration.height = max(2, Int(content.height * factor))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}

/// The window a view is in, to tell when nobody can see it.
@MainActor
private final class WindowReference {
    weak var window: NSWindow?
    var isOnScreen: Bool { window?.occlusionState.contains(.visible) == true }
}

private struct WindowReader: NSViewRepresentable {
    let reference: WindowReference

    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.reference = reference
        return view
    }

    func updateNSView(_ view: Reader, context: Context) {}

    final class Reader: NSView {
        var reference: WindowReference?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            reference?.window = window
        }
    }
}
