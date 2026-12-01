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
        try expect(policy.update(onMic: [webex], activity: .conversationBusy, now: 0), .none, "never while the last conversation transcribes")
        try expect(policy.hasWaiting, "the call waits")
        try expect(policy.update(onMic: [webex], activity: .conversationBusy, now: 90), .none, "still transcribing")
        try expect(policy.update(onMic: [webex], activity: .free, now: 120), .show(webex), "asks once the conversation is done")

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
}
