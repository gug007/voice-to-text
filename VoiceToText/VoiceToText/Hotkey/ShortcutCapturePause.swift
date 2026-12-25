import AppKit
import Carbon.HIToolbox
import OSLog

/// Keeps every global shortcut quiet while the Shortcut pane listens for a
/// new one, so the keys reach the pane instead of doing what they normally do:
/// ⌘Space would open Spotlight, and the current dictation shortcut would start
/// a take.
///
/// `start` pauses the system's shortcuts (`PushSymbolicHotKeyMode`, which
/// works only with Accessibility access and only while this app is frontmost)
/// and this app's own (`HotkeyManager.suspend`). `stop` undoes both, and may be
/// called any number of times: whatever ends a capture just calls it. A
/// capture that loses the keyboard — the window resigns key or closes, the app
/// deactivates — is ended from here, through `onInterruption`, so the pause
/// can't outlive the listening.
@MainActor
final class ShortcutCapturePause {
    private var isActive = false
    private var modeToken: UnsafeMutableRawPointer?
    private var observers: [NSObjectProtocol] = []

    /// `onInterruption` runs after the pause is already over.
    func start(in window: NSWindow?, onInterruption: @escaping @MainActor () -> Void) {
        stop()
        isActive = true
        modeToken = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
        HotkeyManager.shared.suspend()

        let interrupted: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive else { return }
                self.stop()
                onInterruption()
            }
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: interrupted),
            // Any window when the pane's isn't known: only the key one resigns.
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main, using: interrupted),
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main, using: interrupted),
        ]
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let modeToken {
            PopSymbolicHotKeyMode(modeToken)
            self.modeToken = nil
        }
        HotkeyManager.shared.resume()
    }
}
