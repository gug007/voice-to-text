import AppKit
import Observation
import OSLog
import ScreenCaptureKit

/// A window chosen in macOS's picker: the filter that films it, and what to
/// call it.
///
/// `@unchecked Sendable`: the filter is never changed once it is handed over.
nonisolated struct PickedWindow: @unchecked Sendable {
    let filter: SCContentFilter
    var id: ObjectIdentifier { ObjectIdentifier(filter) }
    /// Nil before macOS 15.2, which doesn't say which window was picked.
    private let windowID: CGWindowID?
    let appName: String
    let title: String

    init(filter: SCContentFilter) {
        self.filter = filter
        var window: SCWindow?
        if #available(macOS 15.2, *) { window = filter.includedWindows.first }
        windowID = window?.windowID
        appName = window?.owningApplication?.applicationName ?? ""
        title = window?.title ?? ""
    }

    /// Whether it still exists; minimized, hidden and on another Space all
    /// count, as does one its app only hides when it is closed. True where
    /// that can't be told.
    var isOpen: Bool {
        guard let windowID else { return true }
        // By description: the window list's own `optionIncludingWindow` leaves
        // out a minimized window.
        var id = UnsafeRawPointer(bitPattern: UInt(windowID))
        guard let ids = CFArrayCreate(nil, &id, 1, nil) else { return true }
        let found = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]]
        return found?.isEmpty == false
    }
}

extension SCContentFilter {
    /// `display` as a conversation films it: without VoiceToText's windows.
    nonisolated convenience init(display: SCDisplay, excludingOwnWindowsIn content: SCShareableContent) {
        let ownApp = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        self.init(display: display, excludingApplications: ownApp, exceptingWindows: [])
    }
}

/// What Screen + Audio films, for the card that chooses it, the recording that
/// films it and everything that says so.
@Observable
@MainActor
final class ScreenVideoSources {
    static let shared = ScreenVideoSources()

    private(set) var choice = ScreenVideoChoice.stored(in: .standard)
    private(set) var displays: [ConnectedDisplay] = []
    private(set) var pickedWindow: PickedWindow?
    /// The chosen window as last seen by `refresh`.
    private(set) var isWindowOpen = false
    /// macOS refused to open its picker, until it is asked again.
    private(set) var pickerFailed = false

    @ObservationIgnored private var picker: WindowPicker?

    private init() {
        refresh()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { ScreenVideoSources.shared.refresh() }
        }
    }

    var source: ScreenVideoSource {
        ScreenVideoSource(choice: choice, displays: displays, window: window)
    }

    private var window: ScreenVideoWindow {
        guard let pickedWindow else { return .none }
        return isWindowOpen ? .open(name: pickedWindow.appName) : .closed
    }

    /// Reads the displays and the chosen window again. Nothing says when a
    /// window closes, so whoever is about to speak of it asks.
    func refresh() {
        let connected = NSScreen.screens.compactMap(ConnectedDisplay.init)
        if connected != displays { displays = connected }
        let isOpen = pickedWindow?.isOpen ?? false
        if isOpen != isWindowOpen { isWindowOpen = isOpen }
    }

    func choose(_ choice: ScreenVideoChoice) {
        self.choice = choice
        choice.store(in: .standard)
        pickerFailed = false
    }

    /// Opens macOS's window picker. False when it was closed without a choice;
    /// what was chosen before then stands. Asked for again while it is up, it
    /// comes back to the front, and whoever asked first gets the answer.
    func pickWindow() async -> Bool {
        if let picker {
            picker.present()
            return false
        }
        let picker = WindowPicker()
        self.picker = picker
        defer { self.picker = nil }
        pickerFailed = false
        switch await picker.pick() {
        case .picked(let window):
            pickedWindow = window
            isWindowOpen = true
            choose(.window)
            return true
        case .cancelled:
            return false
        case .failed:
            pickerFailed = true
            return false
        }
    }

    /// What a recording starting now films. `startedOn` is the display it is
    /// started on.
    func subject(startedOn: CGDirectDisplayID?) throws -> ScreenVideoRecorder.Subject {
        refresh()
        switch source.target(startedOn: startedOn) {
        case .display(let id):
            return .display(id)
        case .window:
            guard let pickedWindow else { throw ScreenVideoError.noWindowChosen }
            return .window(pickedWindow)
        case .nothing(let reason):
            throw reason
        }
    }

    /// "your screen" or "one window": what the next conversation records
    /// beside its audio, or nil when it is audio alone, by choice or for want
    /// of a window.
    var upcomingPhrase: String? {
        ConversationVideoSetting.isOn ? source.shortPhrase : nil
    }
}

extension ConnectedDisplay {
    @MainActor
    init?(_ screen: NSScreen) {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid) as String? else { return nil }
        // "Built-in Retina Display" is cut short under its tile; System
        // Settings leaves the middle word out too.
        let name = CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : screen.localizedName
        self.init(id: id, uuid: string, name: name)
    }
}

/// One showing of macOS's picker, limited to a single window.
private final class WindowPicker: NSObject, SCContentSharingPickerObserver {
    enum Result: Sendable {
        case picked(PickedWindow)
        case cancelled
        case failed
    }

    private var continuation: CheckedContinuation<Result, Never>?

    func pick() async -> Result {
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = .singleWindow
        configuration.allowsChangingSelectedContent = false
        configuration.excludedBundleIDs = Bundle.main.bundleIdentifier.map { [$0] } ?? []
        picker.defaultConfiguration = configuration
        picker.add(self)
        picker.isActive = true
        defer {
            picker.remove(self)
            // Off again, or macOS goes on offering to share a window with the
            // app from the menu bar.
            picker.isActive = false
        }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            present()
        }
    }

    func present() {
        SCContentSharingPicker.shared.present(using: .window)
    }

    private func finish(_ result: Result) {
        continuation?.resume(returning: result)
        continuation = nil
    }

    // The picker calls these from a thread of its own.

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        let window = PickedWindow(filter: filter)
        Task { @MainActor in self.finish(.picked(window)) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in self.finish(.cancelled) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        AppLog.audio.error("Window picker couldn't start: \(error.localizedDescription, privacy: .public)")
        Task { @MainActor in self.finish(.failed) }
    }
}
