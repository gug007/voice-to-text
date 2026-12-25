import Foundation

/// An app that can put a call on the microphone, as the call prompt names it.
/// `catalog` is the one list: the prompt, its harness and the Settings caption
/// all mean these.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone,
/// next to `CallPromptPolicy`.
nonisolated struct CallApp: Equatable, Hashable, Sendable {
    enum Kind: Sendable {
        /// A calling app: the card names it.
        case callApp
        /// A browser. The card says "a browser call": a tab in a call looks
        /// the same as any other page using the microphone, and the WebKit
        /// process that captures for Safari captures for every WebKit app.
        case browser
    }

    /// Stable key for the policy's bookkeeping, and what `CallPromptSilence`
    /// stores: never change one.
    let id: String
    let name: String
    /// What people call it, where `name` is too long for the card's button:
    /// "Teams", "Chrome".
    var shortName: String?
    let kind: Kind
    /// Every bundle ID that means this app. The first one is its own, whose
    /// icon the card shows; any after it are other editions of the app, or
    /// the system process that does its capturing.
    let bundleIDs: [String]

    /// What the card says is using the microphone.
    var promptLabel: String {
        switch kind {
        case .callApp: return name
        case .browser: return "A browser call"
        }
    }

    /// The call prompt's third button: "Never for Slack". A browser is named
    /// too — it is the browser that is recognized, not the site the call is on.
    var neverTitle: String { "Never for \(shortName ?? name)" }

    // MARK: Catalog

    /// Checked against what the HAL reports for each process capturing from
    /// a microphone (see `identify`). "Seen" marks an ID read off an
    /// installed app or a running HAL client on a real Mac; the rest are the
    /// IDs those apps are known to ship with, not checked against an install.
    static let catalog: [CallApp] = [
        // Seen, and so are its helpers (`us.zoom.caphost` and others) as HAL
        // clients of their own; `identify` traces those to zoom.us.app.
        CallApp(id: "zoom", name: "Zoom", kind: .callApp, bundleIDs: ["us.zoom.xos"]),
        // New Teams, then classic.
        CallApp(id: "teams", name: "Microsoft Teams", shortName: "Teams", kind: .callApp, bundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"]),
        // Seen, both. FaceTime's calls are carried by `avconferenced`, a
        // daemon with no app around it, so its own ID has to name FaceTime.
        CallApp(id: "facetime", name: "FaceTime", kind: .callApp, bundleIDs: ["com.apple.FaceTime", "com.apple.avconferenced"]),
        // The Webex app, then the older Webex Meetings.
        CallApp(id: "webex", name: "Webex", kind: .callApp, bundleIDs: ["Cisco-Systems.Spark", "com.webex.meetingmanager"]),
        CallApp(id: "discord", name: "Discord", kind: .callApp, bundleIDs: ["com.hnc.Discord", "com.hnc.DiscordPTB", "com.hnc.DiscordCanary"]),
        // Seen, with its `com.tinyspeck.slackmacgap.helper` processes, where
        // Electron does its audio — huddles included.
        CallApp(id: "slack", name: "Slack", kind: .callApp, bundleIDs: ["com.tinyspeck.slackmacgap"]),
        // Seen, with its `com.google.Chrome.helper` processes.
        CallApp(id: "chrome", name: "Google Chrome", shortName: "Chrome", kind: .browser, bundleIDs: ["com.google.Chrome"]),
        // Seen, both. Safari's media runs in WebKit's GPU process, which
        // lives in the system framework rather than in Safari.app.
        CallApp(id: "safari", name: "Safari", kind: .browser, bundleIDs: ["com.apple.Safari", "com.apple.WebKit.GPU"]),
        CallApp(id: "arc", name: "Arc", kind: .browser, bundleIDs: ["company.thebrowser.Browser"]),
        CallApp(id: "edge", name: "Microsoft Edge", shortName: "Edge", kind: .browser, bundleIDs: ["com.microsoft.edgemac"]),
        // Seen.
        CallApp(id: "firefox", name: "Firefox", kind: .browser, bundleIDs: ["org.mozilla.firefox"]),
        CallApp(id: "brave", name: "Brave", kind: .browser, bundleIDs: ["com.brave.Browser"]),
    ]

    // MARK: Matching

    /// The call app behind a process capturing from a microphone, or nil.
    ///
    /// `hostBundleID` is the app the process's executable ships inside (see
    /// `hostAppPath(forExecutable:)`) and is tried first: browsers and
    /// Electron apps capture in helper processes, and a helper's own ID
    /// ("us.zoom.caphost") need not resemble its app's. `bundleID` is the
    /// process's own, for capture that runs outside any app — FaceTime's
    /// daemon, Safari's WebKit process — and for a helper whose path could
    /// not be read.
    ///
    /// VoiceToText is not in the catalog, so its own processes never match;
    /// the watcher also never reports them.
    static func identify(bundleID: String?, hostBundleID: String?) -> CallApp? {
        for candidate in [hostBundleID, bundleID] {
            guard let candidate, !candidate.isEmpty else { continue }
            if let app = catalog.first(where: { $0.claims(candidate) }) { return app }
        }
        return nil
    }

    /// An exact match, or one of the app's helpers by the Chromium and
    /// Electron naming ("com.google.Chrome.helper", ".helper.Renderer"),
    /// which also covers the Beta and Canary channels. Bundle IDs are
    /// case-insensitive.
    func claims(_ bundleID: String) -> Bool {
        let candidate = bundleID.lowercased()
        return bundleIDs.contains { own in
            let own = own.lowercased()
            return candidate == own || candidate.hasPrefix(own + ".")
        }
    }

    /// The outermost `.app` bundle on an executable's path, or nil for one
    /// that is not inside an app. Outermost, because a helper is an app of its
    /// own nested in its parent's: `…/Google Chrome.app/…/Helpers/Google
    /// Chrome Helper.app/Contents/MacOS/…` belongs to Google Chrome.app.
    static func hostAppPath(forExecutable path: String) -> String? {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let index = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        return components[...index].joined(separator: "/")
    }
}
