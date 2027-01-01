import AppKit
import AVFoundation
import Observation

enum MicPermission {
    static var status: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static var isGranted: Bool {
        status == .authorized
    }

    static var isDenied: Bool {
        status == .denied || status == .restricted
    }

    static func request() async -> Bool {
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    static func openSystemSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
        NSWorkspace.shared.open(url)
    }
}

enum AccessibilityPermission {
    static var isGranted: Bool {
        AXIsProcessTrusted()
    }

    static func promptForPermission() {
        let options: NSDictionary = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ]
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openSystemSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}

/// `AccessibilityPermission.isGranted` for the views that name it: General, the
/// sidebar's status and the open menu bar menu. macOS doesn't announce when it
/// changes, so it is read once a second, by one loop however many are looking,
/// and only while someone is.
@Observable
@MainActor
final class AccessibilityStatus {
    static let shared = AccessibilityStatus()

    private(set) var isGranted = AccessibilityPermission.isGranted

    @ObservationIgnored private var observers = 0
    @ObservationIgnored private var polling: Task<Void, Never>?

    private init() {}

    /// Keeps `isGranted` current for as long as the calling task runs, like
    /// `InputDeviceMonitor.observe()`.
    func observe() async {
        observers += 1
        if observers == 1 {
            polling = Task {
                while !Task.isCancelled {
                    refresh()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3_600))
        }
        observers -= 1
        if observers == 0 {
            polling?.cancel()
            polling = nil
        }
    }

    func refresh() {
        let current = AccessibilityPermission.isGranted
        if isGranted != current { isGranted = current }
    }
}

enum ListenEventPermission {
    static var isGranted: Bool {
        CGPreflightListenEventAccess()
    }

    @discardableResult
    static func request() -> Bool {
        CGRequestListenEventAccess()
    }

    static func openSystemSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
        NSWorkspace.shared.open(url)
    }
}
