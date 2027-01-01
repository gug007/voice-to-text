import AppKit
import AVFoundation
import Combine
import SwiftUI

/// Started by `AppEntry`, which runs first so the Intel slice's transcription
/// worker never starts the app.
struct VoiceToTextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var registry = ModelRegistry.shared

    init() {
        UserDefaults.standard.register(defaults: ["review.beforePaste": true])
        // Before anything can ask for the microphone: whether it is already
        // allowed is how an install that finished setup before the test-take
        // step existed is told from a first run.
        _ = FirstRunSetupStore.shared
        // Otherwise the app delegate does, once it is settled that the app
        // stays where it is: a model downloaded now would be for nothing.
        if !AppRelocation.shared.isPending { Self.startServices() }
    }

    fileprivate static func startServices() {
        DictationController.shared.installHotkey()
        MeetingController.shared.installHotkey()
        ModelRegistry.shared.moveOffClosedModels()
        ModelRegistry.shared.bootstrapActiveModelIfNeeded()
        ModelRegistry.shared.warmActiveModelAfterLaunch()
        // Created now so it observes API key changes from launch: a key
        // replaced in Settings → Actions before anything else asked for it
        // would otherwise leave the old key's out-of-credit flag standing.
        _ = CloudCreditStatus.shared
        Task { await AppUpdater.shared.autoCheckLoop() }
    }

    var body: some Scene {
        Window("VoiceToText", id: WindowID.main) {
            MainWindowView(registry: registry)
        }
        // 900 × 620 default, 720 × 480 minimum (SettingsView) — narrow enough
        // that a 13" MacBook Air at scaled resolution can show this beside a
        // document, which 880 × 560 could not.
        .defaultSize(width: 900, height: 620)
        .windowResizability(.contentMinSize)
        // `.windowStyle(.hiddenTitleBar)` is gone. It only existed so each
        // pane's header could sit at the very top of the content area, and it
        // cost a real toolbar plus 32pt of pane padding to keep the traffic
        // lights off the content. The panes carry a system toolbar now.
    }
}

struct MainWindowView: View {
    let registry: ModelRegistry
    @Environment(\.openWindow) private var openWindow
    @State private var micStatus = MicPermission.status
    private var setup: FirstRunSetupStore { .shared }

    var body: some View {
        // Setup in order — the microphone, then whatever of it is left — and
        // the settings once it is over.
        Group {
            if AppRelocation.shared.isPending {
                relocation
            } else if micStatus != .authorized {
                PermissionGateView()
            } else if let plan = setup.plan {
                FirstRunSetupView(plan: plan)
            } else {
                SettingsView(registry: registry)
            }
        }
        // Resolve Reduce Motion once for the whole window and publish the motion
        // vocabulary downward; `Plate` and every pane read `\.motion` from here.
        .motionEnvironment()
        .task {
            WindowOpener.shared.register { [openWindow] in
                openWindow(id: WindowID.main)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        // Polling only earns its keep before the grant — it's what swaps the
        // gate out for the settings pane the moment the user allows the mic in
        // System Settings. macOS can't revoke access while the app runs, so
        // once authorized this stops rather than waking the main run loop every
        // second for the rest of the session.
        .task(id: micStatus) {
            guard micStatus != .authorized else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let current = MicPermission.status
                guard current != micStatus else { continue }
                micStatus = current
                return
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            micStatus = MicPermission.status
        }
    }

    /// Behind the question whether to move the app, and while it is moved.
    /// Setup would ask for the microphone as soon as it appeared.
    private var relocation: some View {
        ZStack {
            Palette.canvas
            if AppRelocation.shared.isMoving {
                ProgressView("Moving to Applications…")
            }
        }
    }
}

/// The one way to bring VoiceToText to the front — used by the reopen handler,
/// the menu bar item, and the Dock-visibility switch, so none of them has to
/// guess the open/activate ordering.
@MainActor
final class WindowOpener {
    static let shared = WindowOpener()
    private var open: (() -> Void)?
    private init() {}

    /// Registered by `MainWindowView`: SwiftUI's `openWindow` action is only
    /// reachable from inside a view.
    func register(open: @escaping () -> Void) {
        self.open = open
    }

    /// Opens the main window and activates the app, optionally landing on a
    /// specific settings pane. The section is parked in `SettingsRouter` so it
    /// survives the window being created from scratch by `openWindow`.
    func showMain(section: SettingsView.Section? = nil) {
        if let section {
            SettingsRouter.shared.pendingSection = section
        }
        open?()
    }

    /// Opens the main window on `provider`'s API key in Models.
    func showAPIKey(of provider: CloudProvider?) {
        SettingsRouter.shared.showAPIKey(of: provider)
        open?()
    }

    /// Opens the main window on the Microphone row in General.
    func showMicrophone() {
        SettingsRouter.shared.showMicrophone()
        open?()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var wasLaunchedAtLogin = false

    private var launchedAt = Date()
    // A voicetotext:// trigger is a background dictation action: it must never
    // surface the settings window or steal focus from the app the transcript
    // will be typed into. We remember when one last arrived so the reopen that
    // a URL open can generate doesn't pop the UI.
    private var lastExternalCommandAt = Date.distantPast

    // Earliest point where NSApp exists (it's still nil in VoiceToTextApp.init),
    // and early enough that a Dock-hidden launch never flashes an icon into the
    // Dock.
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppPresenceController.shared.applyDockPolicy()
        // Same reason as the Dock policy: pin the appearance before the first
        // window is placed, so a dark-pinned launch never flashes light.
        AppearanceController.shared.apply()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.wasLaunchedAtLogin = LaunchContext.shouldHideMainWindowOnLaunch(
            appleEvent: NSAppleEventManager.shared().currentAppleEvent,
            launchUserInfo: notification.userInfo
        )
        // An app that launches us to use the API (`--background`) wants the
        // microphone, not the settings window.
        let isNormalLaunch = !Self.wasLaunchedAtLogin && !LaunchContext.isBackgroundLaunch()
        guard AppRelocation.shared.isPending else {
            finishLaunching(isNormalLaunch: isNormalLaunch)
            return
        }
        Task {
            guard await !AppRelocation.shared.handsOver(isNormalLaunch: isNormalLaunch) else {
                NSApp.terminate(nil)
                return
            }
            VoiceToTextApp.startServices()
            finishLaunching(isNormalLaunch: isNormalLaunch)
        }
    }

    private func finishLaunching(isNormalLaunch: Bool) {
        launchedAt = Date()
        LoginItemController.shared.applyDefaultIfNeeded()
        AppPresenceController.shared.syncMenuBarItem()
        AppearanceController.shared.startObservingContrastChanges()
        // The floating conversation card follows MeetingController from here
        // on; it shows nothing until a conversation records.
        ConversationHUDPanel.shared.startObserving()
        // Watches the microphone for calls only while "Suggest recording when
        // a call starts" is on (off by default); its offer rides that card.
        CallPromptController.shared.applySetting()
        // Reclaim any meeting recording stranded by a crash/force-quit/power loss.
        MeetingController.recoverOrphanedTempFiles()
        CloudSession.removeSavedRequests()
        ExternalAPIController.shared.apply()
        // Brings the Tailscale node back up only if "Control from iPhone" was
        // left on; off (the default), nothing Tailscale runs.
        RemoteControlController.shared.applyAtLaunch()
        if !isNormalLaunch { hideMainWindows() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // A conversation still recording or transcribing gets a say before any quit
    // (⌘Q, the menu bar's Quit, logout, the updater's relaunch); with nothing
    // busy this is an immediate yes. See ConversationQuitGuard.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        ConversationQuitGuard.shared.reply(to: sender)
    }

    // History writes its index on a background queue; drain it so a change made
    // just before quitting (or before the updater relaunches us) reaches disk.
    // Quitting takes an Undo toast down with it, so its deletion is final.
    func applicationWillTerminate(_ notification: Notification) {
        RecordingHistoryStore.shared.commitPendingDeletion()
        RecordingHistoryStore.shared.flush()
        ExternalAPIController.shared.stopServing()
        RemoteControlController.shared.stopServing()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A reopen fired as a side effect of a voicetotext:// trigger must stay
        // headless — don't bring up the settings window.
        if Date().timeIntervalSince(lastExternalCommandAt) < 2 {
            return true
        }
        Task { @MainActor in
            WindowOpener.shared.showMain()
        }
        return true
    }

    /// Handle `voicetotext://` URLs opened by other apps so a button elsewhere
    /// can trigger dictation. Callers should open the URL without activating
    /// VoiceToText (NSWorkspace.OpenConfiguration.activates = false, or
    /// `open -g`) so the transcript pastes into their app, which stays frontmost.
    func application(_ application: NSApplication, open urls: [URL]) {
        let commandURLs = urls.filter { $0.scheme?.lowercased() == AppURLScheme.scheme }
        guard !commandURLs.isEmpty else { return }
        lastExternalCommandAt = Date()
        // A cold launch triggered by the URL auto-opens the settings window;
        // hide it so the trigger stays a headless, background action.
        if Date().timeIntervalSince(launchedAt) < 3 {
            hideMainWindows()
        }
        for url in commandURLs {
            DictationController.shared.handleExternalCommand(DictationController.ExternalCommand(url: url))
        }
    }

    private func hideMainWindows() {
        DispatchQueue.main.async {
            for window in NSApp.windows where window.canBecomeKey {
                window.orderOut(nil)
            }
            NSApp.deactivate()
        }
    }
}
