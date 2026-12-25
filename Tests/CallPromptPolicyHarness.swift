import AppKit
import Foundation

struct CallPromptPolicyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw CallPromptPolicyHarnessFailure(description: message)
    }
}

private func expect(_ actual: CallPromptPolicy.Change, _ expected: CallPromptPolicy.Change, _ message: String) throws {
    if actual != expected {
        throw CallPromptPolicyHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

private func app(_ id: String) -> CallApp {
    CallApp.catalog.first { $0.id == id }!
}

@main
struct CallPromptPolicyHarness {
    static func main() throws {
        try catalog()
        try matching()
        try hostAppPaths()
        try oneSessionOneAsk()
        try notNowLastsUntilTheAppLeaves()
        try timingOutCountsAsNotNow()
        try recordSettlesEverything()
        try recordingConversationCoversTheCall()
        try conversationStartedElsewhereWithdraws()
        try busyConversationHoldsBack()
        try dictationHoldsBack()
        try baselineNeverAsks()
        try oneAtATime()
        try waitingFlag()
        try silencedNeverAsks()
        try silencingClosesTheCard()
        try switchedBackOnWaitsForTheNextCall()
        try silenceIsStored()
        try settingsListAndSummary()
        try neverButtonFitsTheCard()
        print("CallPromptPolicyHarness passed")
    }

    // MARK: Catalog

    static func catalog() throws {
        let ids = CallApp.catalog.map(\.id)
        try expect(Set(ids).count == ids.count, "catalog ids are unique")
        let bundleIDs = CallApp.catalog.flatMap(\.bundleIDs).map { $0.lowercased() }
        try expect(Set(bundleIDs).count == bundleIDs.count, "no bundle ID belongs to two apps")
        for entry in CallApp.catalog {
            try expect(!entry.bundleIDs.isEmpty, "\(entry.name) has a bundle ID")
            try expect(CallApp.identify(bundleID: entry.bundleIDs[0], hostBundleID: nil) == entry, "\(entry.name) identifies by its own ID")
        }
        for required in ["zoom", "teams", "facetime", "webex", "discord", "slack", "chrome", "safari", "arc", "edge", "firefox", "brave"] {
            try expect(CallApp.catalog.contains { $0.id == required }, "\(required) is in the catalog")
        }

        try expect(app("zoom").promptLabel == "Zoom", "a call app is named")
        try expect(app("teams").promptLabel == "Microsoft Teams", "Teams is named")
        try expect(app("chrome").promptLabel == "A browser call", "a browser is a browser call")
        try expect(app("safari").promptLabel == "A browser call", "Safari is a browser call")
    }

    static func matching() throws {
        func identify(_ bundleID: String?, host: String? = nil) -> String? {
            CallApp.identify(bundleID: bundleID, hostBundleID: host)?.id
        }
        try expect(identify("us.zoom.xos") == "zoom", "Zoom itself")
        try expect(identify("us.zoom.caphost", host: "us.zoom.xos") == "zoom", "a Zoom helper by the app it ships in")
        try expect(identify("us.zoom.caphost") == nil, "a Zoom helper alone says nothing")
        try expect(identify("com.google.Chrome.helper") == "chrome", "Chrome's helper without a path")
        try expect(identify("com.google.Chrome.helper.Renderer") == "chrome", "a nested Chrome helper")
        try expect(identify("com.google.Chrome.canary") == "chrome", "Chrome Canary")
        try expect(identify("com.google.Chrome.helper", host: "com.google.Chrome") == "chrome", "Chrome's helper with its app")
        try expect(identify("com.tinyspeck.slackmacgap.helper", host: "com.tinyspeck.slackmacgap") == "slack", "a Slack huddle")
        try expect(identify("com.microsoft.teams2") == "teams", "new Teams")
        try expect(identify("com.microsoft.teams") == "teams", "classic Teams")
        try expect(identify("com.microsoft.teams2x") == nil, "a prefix without a dot is a different app")
        try expect(identify("com.apple.avconferenced") == "facetime", "FaceTime's daemon")
        try expect(identify("com.apple.WebKit.GPU") == "safari", "Safari's WebKit process")
        try expect(identify("cisco-systems.spark") == "webex", "bundle IDs match case-insensitively")
        try expect(identify("com.edu.something", host: "com.hnc.Discord") == "discord", "the host wins over the process")
        try expect(identify("com.apple.Music") == nil, "an app that is not a call app")
        try expect(identify("voice-to-text-ai.VoiceToText", host: "voice-to-text-ai.VoiceToText") == nil, "never VoiceToText itself")
        try expect(identify(nil) == nil, "a process with no bundle ID")
        try expect(identify("", host: "") == nil, "empty IDs")
        try expect(identify("com.apple.SafariTechnologyPreview") == nil, "a longer ID without a dot is not Safari")
    }

    static func hostAppPaths() throws {
        let chromeHelper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/158.0/Helpers/Google Chrome Helper (Aperitif).app/Contents/MacOS/Google Chrome Helper (Aperitif)"
        try expect(CallApp.hostAppPath(forExecutable: chromeHelper) == "/Applications/Google Chrome.app", "a helper belongs to the outermost app")
        try expect(CallApp.hostAppPath(forExecutable: "/Applications/zoom.us.app/Contents/MacOS/zoom.us") == "/Applications/zoom.us.app", "an app's own executable")
        try expect(CallApp.hostAppPath(forExecutable: "/usr/libexec/avconferenced") == nil, "a daemon outside any app")
        try expect(
            CallApp.hostAppPath(forExecutable: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU") == nil,
            "an XPC service in a framework"
        )
    }

    // MARK: Sessions

    static func oneSessionOneAsk() throws {
        var policy = CallPromptPolicy()
        let zoom = app("zoom")
        try expect(policy.update(onMic: [], activity: .free, now: 0), .none, "nothing on the microphone")
        try expect(policy.update(onMic: [zoom], activity: .free, now: 1), .show(zoom), "a call app starting asks")
        try expect(policy.shown == zoom, "the prompt is Zoom's")
        try expect(policy.update(onMic: [zoom], activity: .free, now: 2), .none, "asked once, not again while shown")
        try expect(policy.update(onMic: [], activity: .free, now: 3), .none, "the app leaving does not close the prompt")
        try expect(policy.shown == zoom, "the prompt stays until answered")
        policy.answer(.notNow)
        try expect(policy.shown == nil, "answering closes it")
        try expect(policy.update(onMic: [zoom], activity: .free, now: 4), .none, "back within the gap is the same call")
    }

    static func notNowLastsUntilTheAppLeaves() throws {
        var policy = CallPromptPolicy()
        let teams = app("teams")
        try expect(policy.update(onMic: [teams], activity: .free, now: 0), .show(teams), "Teams asks")
        policy.answer(.notNow)
        try expect(policy.update(onMic: [teams], activity: .free, now: 30), .none, "Not now holds while Teams stays on the microphone")
        try expect(policy.update(onMic: [], activity: .free, now: 40), .none, "Teams leaves")
        let shortlyAfter = 40 + CallPromptPolicy.sessionGap - 1
        try expect(policy.update(onMic: [teams], activity: .free, now: shortlyAfter), .none, "a pause shorter than the gap is the same call")
        try expect(policy.update(onMic: [], activity: .free, now: shortlyAfter + 1), .none, "Teams leaves again")
        let nextCall = shortlyAfter + 1 + CallPromptPolicy.sessionGap
        try expect(policy.update(onMic: [teams], activity: .free, now: nextCall), .show(teams), "back after the gap is a new call")
    }

    static func timingOutCountsAsNotNow() throws {
        var policy = CallPromptPolicy()
        let discord = app("discord")
        try expect(policy.update(onMic: [discord], activity: .free, now: 0), .show(discord), "Discord asks")
        policy.answer(.timedOut)
        try expect(policy.shown == nil, "timing out closes it")
        try expect(policy.update(onMic: [discord], activity: .free, now: 20), .none, "a timed-out prompt does not come back for the same call")
    }

    static func recordSettlesEverything() throws {
        var policy = CallPromptPolicy()
        let zoom = app("zoom")
        let chrome = app("chrome")
        try expect(policy.update(onMic: [zoom], activity: .free, now: 0), .show(zoom), "Zoom asks")
        try expect(policy.update(onMic: [zoom, chrome], activity: .free, now: 1), .none, "Chrome waits behind Zoom")
        policy.answer(.record)
        try expect(policy.update(onMic: [zoom, chrome], activity: .conversationBusy, now: 2), .none, "nothing while the start is in flight")
        // The start failed (say, Screen Recording is off): nothing else asks.
        try expect(policy.update(onMic: [zoom, chrome], activity: .free, now: 3), .none, "Record answered for everything on the microphone")
        try expect(!policy.hasWaiting, "nothing waits after Record")
    }

    static func recordingConversationCoversTheCall() throws {
        var policy = CallPromptPolicy()
        let facetime = app("facetime")
        try expect(policy.update(onMic: [facetime], activity: .recordingConversation, now: 0), .none, "never while a conversation records")
        try expect(!policy.hasWaiting, "a call that starts during a recording is settled")
        try expect(policy.update(onMic: [facetime], activity: .free, now: 600), .none, "stopping the recording mid-call does not ask")
    }

    static func conversationStartedElsewhereWithdraws() throws {
        var policy = CallPromptPolicy()
        let slack = app("slack")
        try expect(policy.update(onMic: [slack], activity: .free, now: 0), .show(slack), "Slack asks")
        try expect(policy.update(onMic: [slack], activity: .recordingConversation, now: 2), .withdraw, "a conversation started from the pane closes the prompt")
        try expect(policy.shown == nil, "nothing on screen")
        try expect(policy.update(onMic: [slack], activity: .free, now: 300), .none, "and the call is not asked about after the recording")
    }

    static func busyConversationHoldsBack() throws {
        var policy = CallPromptPolicy()
        let webex = app("webex")
        try expect(policy.update(onMic: [webex], activity: .conversationBusy, now: 0), .none, "never while the last conversation is saved")
        try expect(policy.hasWaiting, "the call waits")
        try expect(policy.update(onMic: [webex], activity: .conversationBusy, now: 90), .none, "still being saved")
        try expect(policy.update(onMic: [webex], activity: .free, now: 120), .show(webex), "asks once the recorder is free, its transcript still running")

        var shownFirst = CallPromptPolicy()
        try expect(shownFirst.update(onMic: [webex], activity: .free, now: 0), .show(webex), "Webex asks")
        try expect(shownFirst.update(onMic: [webex], activity: .conversationBusy, now: 1), .withdraw, "a file import closes the prompt: Record could not start")
        try expect(shownFirst.update(onMic: [webex], activity: .free, now: 60), .none, "a withdrawn prompt is not asked again for the same call")
    }

    static func dictationHoldsBack() throws {
        var policy = CallPromptPolicy()
        let arc = app("arc")
        try expect(policy.update(onMic: [arc], activity: .dictating, now: 0), .none, "never while dictating")
        try expect(policy.hasWaiting, "the call waits for the dictation")
        try expect(policy.update(onMic: [arc], activity: .free, now: 8), .show(arc), "asks once the dictation ends")

        var left = CallPromptPolicy()
        try expect(left.update(onMic: [arc], activity: .dictating, now: 0), .none, "held back")
        try expect(left.update(onMic: [], activity: .dictating, now: 5), .none, "the browser stops capturing")
        try expect(!left.hasWaiting, "a call no longer on the microphone does not wait")
        try expect(left.update(onMic: [], activity: .free, now: 8), .none, "nothing to ask about after the dictation")
        try expect(left.update(onMic: [arc], activity: .free, now: 20), .show(arc), "back within the gap, still never asked: asks")

        var shown = CallPromptPolicy()
        try expect(shown.update(onMic: [arc], activity: .free, now: 0), .show(arc), "asks")
        try expect(shown.update(onMic: [arc], activity: .dictating, now: 3), .none, "a prompt already up stays through a dictation")
        try expect(shown.shown == arc, "still shown")
    }

    static func baselineNeverAsks() throws {
        var policy = CallPromptPolicy()
        let zoom = app("zoom")
        let edge = app("edge")
        policy.adoptBaseline(onMic: [zoom], now: 0)
        try expect(policy.update(onMic: [zoom], activity: .free, now: 1), .none, "a call already going when watching starts")
        try expect(policy.update(onMic: [zoom, edge], activity: .free, now: 2), .show(edge), "a call that starts afterwards asks")
        policy.answer(.notNow)
        try expect(policy.update(onMic: [], activity: .free, now: 3), .none, "both leave")
        try expect(policy.update(onMic: [zoom], activity: .free, now: 3 + CallPromptPolicy.sessionGap), .show(zoom), "the baseline call's next call asks")
    }

    static func oneAtATime() throws {
        var policy = CallPromptPolicy()
        let zoom = app("zoom")
        let brave = app("brave")
        try expect(policy.update(onMic: [zoom, brave], activity: .free, now: 0) != .none, "one of two simultaneous calls asks")
        let first = policy.shown!
        let second = first == zoom ? brave : zoom
        try expect(policy.update(onMic: [zoom, brave], activity: .free, now: 1), .none, "never two prompts at once")
        policy.answer(.notNow)
        try expect(policy.update(onMic: [zoom, brave], activity: .free, now: 2), .show(second), "Not now applies to that app only")

        var ordered = CallPromptPolicy()
        try expect(ordered.update(onMic: [zoom], activity: .dictating, now: 0), .none, "Zoom waits")
        try expect(ordered.update(onMic: [zoom, brave], activity: .dictating, now: 5), .none, "Brave waits")
        try expect(ordered.update(onMic: [brave, zoom], activity: .free, now: 9), .show(zoom), "the longest-waiting call asks first")
    }

    static func waitingFlag() throws {
        var policy = CallPromptPolicy()
        let firefox = app("firefox")
        try expect(!policy.hasWaiting, "nothing waits at first")
        _ = policy.update(onMic: [firefox], activity: .free, now: 0)
        try expect(!policy.hasWaiting, "a shown prompt is not waiting")
        policy.answer(.notNow)
        try expect(!policy.hasWaiting, "an answered call is not waiting")
        policy.answer(.record)
        try expect(policy.shown == nil, "answering with nothing shown is a no-op")
    }

    // MARK: Silenced apps

    static func silencedNeverAsks() throws {
        var policy = CallPromptPolicy()
        let slack = app("slack")
        let zoom = app("zoom")
        try expect(policy.update(onMic: [slack], silenced: ["slack"], activity: .free, now: 0), .none, "a silenced app never asks")
        try expect(!policy.hasWaiting, "and nothing waits for it")
        try expect(policy.update(onMic: [slack, zoom], silenced: ["slack"], activity: .free, now: 5), .show(zoom), "it doesn't stand in another app's way")
        policy.answer(.notNow)
        try expect(policy.update(onMic: [], silenced: ["slack"], activity: .free, now: 10), .none, "both leave")
        try expect(
            policy.update(onMic: [slack], silenced: ["slack"], activity: .free, now: 10 + CallPromptPolicy.sessionGap),
            .none, "nor does its next call"
        )

        var dictating = CallPromptPolicy()
        try expect(dictating.update(onMic: [slack], silenced: ["slack"], activity: .dictating, now: 0), .none, "nor while dictating")
        try expect(!dictating.hasWaiting, "a silenced call doesn't wait for the dictation")
        try expect(dictating.update(onMic: [slack], silenced: ["slack"], activity: .free, now: 9), .none, "nor after it")
    }

    static func silencingClosesTheCard() throws {
        let slack = app("slack")
        let zoom = app("zoom")
        // Never for Slack on the card.
        var policy = CallPromptPolicy()
        try expect(policy.update(onMic: [slack], activity: .free, now: 0), .show(slack), "Slack asks")
        policy.answer(.never)
        try expect(policy.shown == nil, "Never closes the card")
        try expect(policy.update(onMic: [slack], silenced: ["slack"], activity: .free, now: 1), .none, "and it stays closed")
        try expect(policy.update(onMic: [slack, zoom], silenced: ["slack"], activity: .free, now: 2), .show(zoom), "another app still asks")

        // Its switch in Settings, with the card up.
        var settings = CallPromptPolicy()
        try expect(settings.update(onMic: [slack], activity: .free, now: 0), .show(slack), "Slack asks")
        try expect(settings.update(onMic: [slack], silenced: ["zoom"], activity: .free, now: 1), .none, "silencing another app leaves it up")
        try expect(settings.update(onMic: [slack], silenced: ["slack"], activity: .free, now: 2), .withdraw, "silencing it takes the card down")
        try expect(settings.update(onMic: [slack], silenced: ["slack"], activity: .free, now: 3), .none, "once")
        // Even while dictating, when nothing else would close it.
        var dictating = CallPromptPolicy()
        try expect(dictating.update(onMic: [slack], activity: .free, now: 0), .show(slack), "Slack asks")
        try expect(dictating.update(onMic: [slack], silenced: ["slack"], activity: .dictating, now: 1), .withdraw, "silenced during a dictation")
    }

    static func switchedBackOnWaitsForTheNextCall() throws {
        var policy = CallPromptPolicy()
        let slack = app("slack")
        try expect(policy.update(onMic: [slack], silenced: ["slack"], activity: .free, now: 0), .none, "silenced as the call starts")
        try expect(policy.update(onMic: [slack], activity: .free, now: 60), .none, "switched back on mid-call: not about this call")
        try expect(!policy.hasWaiting, "nor waiting to")
        try expect(policy.update(onMic: [], activity: .free, now: 120), .none, "the call ends")
        try expect(policy.update(onMic: [slack], activity: .free, now: 120 + CallPromptPolicy.sessionGap), .show(slack), "the next call asks")
    }

    static func silenceIsStored() throws {
        let suite = "CallPromptPolicyHarness.\(ProcessInfo.processInfo.processIdentifier)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            throw CallPromptPolicyHarnessFailure(description: "could not open a defaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        try expect(CallPromptSilence.read(in: defaults).isEmpty, "nothing is silenced to begin with")
        CallPromptSilence.write(["slack", "discord"], in: defaults)
        try expect(CallPromptSilence.read(in: defaults) == ["slack", "discord"], "the choice round-trips")
        CallPromptSilence.write([], in: defaults)
        try expect(defaults.object(forKey: CallPromptSilence.defaultsKey) == nil, "nothing silenced leaves no key")
    }

    static func settingsListAndSummary() throws {
        let installed: Set<String> = ["zoom", "slack", "safari", "facetime"]
        func listed(_ silenced: Set<String>) -> [CallApp] {
            CallPromptSilence.listed(silenced: silenced) { installed.contains($0.id) }
        }
        func summary(_ silenced: Set<String>) -> String {
            CallPromptSilence.summary(listed: listed(silenced), silenced: silenced)
        }
        try expect(listed([]).map(\.id) == ["zoom", "facetime", "slack", "safari"], "installed apps, in catalog order")
        try expect(listed(["teams"]).map(\.id) == ["zoom", "teams", "facetime", "slack", "safari"], "a silenced app stays listed once removed")
        try expect(summary([]) == "All apps", "nothing silenced")
        try expect(summary(["slack"]) == "All but Slack", "one")
        try expect(summary(["teams", "slack"]) == "All but Teams and Slack", "two, by their short names")
        try expect(summary(["teams", "slack", "zoom"]) == "All but 3 apps", "more")
        try expect(summary(installed) == "No apps", "every one listed")
        try expect(summary(["gone-from-the-catalog"]) == "All apps", "an id the catalog dropped isn't counted")
    }

    /// The three buttons on one line of the card, each its title and 12pt
    /// either side, the way `GlassButtonStyle` pads them. 420 wide less the
    /// 12pt inset is `HUDMetrics.callPromptCardSize`'s row.
    static func neverButtonFitsTheCard() throws {
        try expect(app("slack").neverTitle == "Never for Slack", "a call app is named")
        try expect(app("teams").neverTitle == "Never for Teams", "a long name is shortened")
        try expect(app("chrome").neverTitle == "Never for Chrome", "a browser by its own name")
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        func button(_ title: String) -> CGFloat {
            (title as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 24
        }
        let row: CGFloat = 420 - 24
        // Record has a 13pt symbol and 8pt before its title.
        let others = button("Not now") + button("Record") + 20 + 8 * 3
        for entry in CallApp.catalog {
            let width = button(entry.neverTitle) + others
            try expect(width <= row - 24, "\(entry.neverTitle) leaves a gap before Not now: \(width) of \(row)")
        }
    }
}
