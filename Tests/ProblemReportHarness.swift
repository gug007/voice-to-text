import Foundation

struct ProblemReportHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ProblemReportHarnessFailure(description: message)
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw ProblemReportHarnessFailure(description: "\(message)\n  expected: \(expected)\n  actual:   \(actual)")
    }
}

private typealias Report = ProblemReport

/// Holds "Report a Problem…": what the report says, that it never carries the
/// home folder or anything shaped like a key, and that the GitHub issue URL
/// stays under its limit with the full report still reachable.
@main
struct ProblemReportHarness {
    static func main() throws {
        try writesTheReport()
        try saysWhatEachModelIsWaitingFor()
        try keepsFailuresShortAndFew()
        try carriesTheLogOnlyWhenAsked()
        try redactsTheHomeFolder()
        try redactsKeys()
        try theReportIsRedacted()
        try namesTheBuild()
        try opensAnIssueWithTheWholeReport()
        try shortensALongReportAndSaysSo()
        try cutsWhatStillDoesntFit()
        try fencesTheReport()
        try remembersTheLastFiveFailures()
        print("Problem report harness passed")
    }

    // MARK: - Fixture

    private static let zone = TimeZone(secondsFromGMT: 4 * 3600)!
    private static let home = "/Users/ann"
    private static let repository = URL(string: "https://github.com/gug007/voice-to-text")!

    private static func date(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    private static func report(
        failures: [Report.Failure] = [Report.Failure(date: date(9, 14, 2, 11), message: "OpenAI is rate-limiting requests.")],
        log: [Report.LogLine]? = nil
    ) -> Report {
        Report(
            environment: Report.Environment(
                appVersion: "0.3.20",
                build: "123",
                flavor: .release,
                macOSVersion: "15.2 (24C101)",
                architecture: "arm64",
                macModel: "Mac14,2"
            ),
            models: [
                Report.Model(role: "Dictation", name: "Parakeet TDT v3", state: .ready),
                Report.Model(role: "Conversations", name: "Parakeet TDT v3 (same as dictation)", state: .ready),
                Report.Model(role: "Second shortcut", name: "GPT Transcribe (OpenAI)", state: .noKey),
                Report.Model(role: "Actions", name: "OpenAI gpt-5.5", state: .keySet),
            ],
            permissions: [
                Report.Permission(name: "Microphone", state: .granted),
                Report.Permission(name: "Accessibility", state: .notGranted),
                Report.Permission(name: "Screen Recording", state: .notAsked),
                Report.Permission(name: "Input Monitoring", state: .denied),
            ],
            failures: failures,
            log: log,
            generatedAt: date(9, 14, 5)
        )
    }

    private static func text(_ report: Report) -> String {
        report.text(homeDirectory: home, timeZone: zone)
    }

    // MARK: - Text

    private static func writesTheReport() throws {
        try expectEqual(text(report()), """
            VoiceToText 0.3.20 (123), Release
            macOS 15.2 (24C101), arm64, Mac14,2
            Report made 2026-12-09 14:05 +04:00

            Models
              Dictation: Parakeet TDT v3, ready
              Conversations: Parakeet TDT v3 (same as dictation), ready
              Second shortcut: GPT Transcribe (OpenAI), no API key
              Actions: OpenAI gpt-5.5, API key set

            Permissions
              Microphone: granted
              Accessibility: not granted
              Screen Recording: not asked yet
              Input Monitoring: denied

            Recent failures, newest first
              2026-12-09 14:02:11  OpenAI is rate-limiting requests.
            """, "the report reads as the spec lays it out")

        var noModel = report()
        noModel.environment.macModel = nil
        try expect(text(noModel).contains("\nmacOS 15.2 (24C101), arm64\n"), "an unknown Mac model is left out")
    }

    private static func saysWhatEachModelIsWaitingFor() throws {
        let states: [(Report.ModelState, String)] = [
            (.ready, "ready"),
            (.downloading(fraction: 0.416), "downloading, 42%"),
            (.notDownloaded, "not downloaded"),
            (.failed("Not enough disk space."), "failed: Not enough disk space."),
            (.failed(""), "failed"),
            (.keySet, "API key set"),
            (.noKey, "no API key"),
        ]
        for (state, label) in states {
            try expectEqual(state.label, label, "label for \(state)")
        }
        var unchosen = report()
        unchosen.models = [
            Report.Model(role: "Conversations", name: nil, state: .notChosen),
            Report.Model(role: "Dictation", name: nil, state: .ready),
        ]
        let lines = text(unchosen)
        try expect(lines.contains("  Conversations: none chosen\n"), "a role with no model says so: \(lines)")
        try expect(lines.contains("  Dictation: none chosen\n"), "a role with no name says none chosen whatever its state")
    }

    private static func keepsFailuresShortAndFew() throws {
        let none = text(report(failures: []))
        try expect(none.hasSuffix("Recent failures, newest first\n  None since VoiceToText started."), "no failures says so")

        let many = (0..<8).map { Report.Failure(date: date(9, 10, $0), message: "Failure \($0)\nsecond line") }
        let shown = text(report(failures: many))
        try expect(shown.contains("2026-12-09 10:00:00  Failure 0 second line"), "a failure is one line")
        try expect(shown.contains("Failure 4 "), "the fifth is shown")
        try expect(!shown.contains("Failure 5"), "only five are shown")
    }

    private static func carriesTheLogOnlyWhenAsked() throws {
        try expect(!text(report()).contains("Log,"), "no log section unless asked")

        let empty = text(report(log: []))
        try expect(empty.hasSuffix("Log, last 0 lines (private values show as <private>)\n  Nothing logged."), "an empty log says so: \(empty)")

        let lines = (0..<250).map {
            Report.LogLine(date: date(9, 13, $0 / 60, $0 % 60), category: "Dictation", message: "line \($0) <private>")
        }
        let withLog = text(report(log: lines))
        try expect(withLog.contains("Log, last 200 lines (private values show as <private>)"), "the header counts what's shown")
        try expect(withLog.contains("  12-09 13:00:50.000 [Dictation] line 50 <private>"), "the oldest kept line is the 50th, as time [category] message")
        try expect(withLog.hasSuffix("[Dictation] line 249 <private>"), "the newest line ends the report")
        try expect(!withLog.contains("line 49 "), "older lines are dropped")
    }

    // MARK: - Redaction

    private static func redactsTheHomeFolder() throws {
        let cases: [(String, String, String)] = [
            ("/Users/ann", "Couldn't open /Users/ann/Library/Caches/x.wav.", "Couldn't open ~/Library/Caches/x.wav."),
            ("/Users/ann", "file:///Users/ann/Music/a.m4a", "file://~/Music/a.m4a"),
            ("/Users/ann", "“/Users/ann”", "“~”"),
            ("/Users/ann", "/Users/ann\n/Users/ann/x", "~\n~/x"),
            ("/Users/ann", "/Users/anna/x and /Users/ann.backup", "/Users/anna/x and /Users/ann.backup"),
            ("/Users/ann/", "/Users/ann/x", "~/x"),
            ("/Users/Ann Lee", "/Users/Ann Lee/x and file:///Users/Ann%20Lee/y", "~/x and file://~/y"),
            ("/", "/Users/ann/x", "/Users/ann/x"),
            ("", "/Users/ann/x", "/Users/ann/x"),
        ]
        for (home, input, output) in cases {
            try expectEqual(Report.redacted(input, homeDirectory: home), output, "home \(home.debugDescription) in \(input.debugDescription)")
        }
    }

    private static func redactsKeys() throws {
        let cases: [(String, String)] = [
            ("Incorrect API key provided: sk-proj-********************************abcd.", "Incorrect API key provided: [key removed]."),
            ("key sk-abcdefghijklmnop1234", "key [key removed]"),
            ("xi key sk_0123456789abcdef0123456789abcdef", "xi key [key removed]"),
            ("groq gsk_ABCDEFGH12345678", "groq [key removed]"),
            // Joined at run time: whole, this fake trips GitHub's secret scanning.
            ("tailscale tskey-" + "auth-k123456CNTRL-abcdef", "tailscale [key removed]"),
            ("Authorization: Bearer abc.def.ghi12345", "Authorization: Bearer [removed]"),
            ("task-oriented-12345678, disk_image_12345678, risk-free, sk-1", "task-oriented-12345678, disk_image_12345678, risk-free, sk-1"),
        ]
        for (input, output) in cases {
            try expectEqual(Report.redacted(input, homeDirectory: home), output, "redacting \(input.debugDescription)")
        }
    }

    private static func theReportIsRedacted() throws {
        let leaky = report(
            failures: [Report.Failure(date: date(9, 14, 0), message: "Transcription failed: /Users/ann/Library/x.wav (sk-proj-abcdefgh12345678)")],
            log: [Report.LogLine(date: date(9, 14, 0), category: "Engine", message: "loaded /Users/ann/Library/Application Support/model")]
        )
        let full = text(leaky)
        try expect(!full.contains("/Users/ann"), "the home folder never leaves: \(full)")
        try expect(!full.contains("sk-proj"), "nor a key")
        try expect(full.contains("~/Library/x.wav ([key removed])"), "what's around them stays")

        let link = leaky.issueLink(repository: repository, homeDirectory: home, timeZone: zone)
        let body = try issueBody(link.url)
        try expect(!body.contains("/Users/ann") && !body.contains("sk-proj"), "nor through the issue URL")
    }

    private static func namesTheBuild() throws {
        try expectEqual(Report.Flavor.of(bundleIdentifier: "voice-to-text-ai.VoiceToText.dev", isDebug: true, hasSigningTeam: true), .dev, "the dev bundle")
        try expectEqual(Report.Flavor.of(bundleIdentifier: "voice-to-text-ai.VoiceToText", isDebug: true, hasSigningTeam: false), .debug, "a debug build")
        try expectEqual(Report.Flavor.of(bundleIdentifier: "voice-to-text-ai.VoiceToText", isDebug: false, hasSigningTeam: true), .release, "a signed release")
        try expectEqual(Report.Flavor.of(bundleIdentifier: "voice-to-text-ai.VoiceToText", isDebug: false, hasSigningTeam: false), .unsigned, "an unsigned build")
        try expectEqual(Report.Flavor.of(bundleIdentifier: nil, isDebug: false, hasSigningTeam: true), .release, "no bundle id")
    }

    // MARK: - Issue

    private static func issueBody(_ url: URL) throws -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let body = components?.queryItems?.first(where: { $0.name == "body" })?.value else {
            throw ProblemReportHarnessFailure(description: "no body in \(url)")
        }
        return body
    }

    private static func opensAnIssueWithTheWholeReport() throws {
        var tricky = report()
        tricky.failures = [Report.Failure(date: date(9, 14, 0), message: "a+b & c=d #5 50% ?x “quoted” — ok")]
        let link = tricky.issueLink(repository: repository, homeDirectory: home, timeZone: zone)
        try expect(!link.isShortened, "a short report goes in whole")
        try expect(link.url.absoluteString.hasPrefix("https://github.com/gug007/voice-to-text/issues/new?body="), "a new issue on the repo: \(link.url)")
        try expect(link.url.absoluteString.count <= Report.issueURLLimit, "under the limit")
        let body = try issueBody(link.url)
        try expectEqual(body, Report.issueBody(report: text(tricky), shortened: false), "the body survives the URL, + & = # % included")
        try expect(body.contains("### What happened") && body.contains("### Diagnostics"), "the body leaves room for the user's own words")
        try expect(!body.contains("Full report copied"), "and doesn't mention the clipboard")
        try expect(body.contains("```text\nVoiceToText 0.3.20 (123), Release\n"), "the report is fenced")

        let slashed = tricky.issueLink(repository: URL(string: "https://github.com/gug007/voice-to-text/")!, homeDirectory: home, timeZone: zone)
        try expect(slashed.url.absoluteString.hasPrefix("https://github.com/gug007/voice-to-text/issues/new?"), "a trailing slash on the repo URL is fine")
    }

    private static func shortensALongReportAndSaysSo() throws {
        let lines = (0..<200).map {
            Report.LogLine(date: date(9, 13, $0 / 60, $0 % 60), category: "Engine", message: "a fairly long log line number \($0) about <private> things")
        }
        let longFailure = String(repeating: "word ", count: 120)
        let long = report(failures: [Report.Failure(date: date(9, 14, 0), message: longFailure)], log: lines)
        try expect(Report.issueURL(repository: repository, body: Report.issueBody(report: text(long), shortened: false)).absoluteString.count > Report.issueURLLimit, "the fixture is too long for a URL")

        let link = long.issueLink(repository: repository, homeDirectory: home, timeZone: zone)
        try expect(link.isShortened, "it's shortened, so the caller copies the full report")
        try expect(link.url.absoluteString.count <= Report.issueURLLimit, "under the limit: \(link.url.absoluteString.count)")
        let body = try issueBody(link.url)
        try expect(body.contains("Full report copied: paste it here"), "the body says where the full report is")
        try expect(!body.contains("Log,"), "the log is what goes first")
        try expect(body.contains("Permissions\n  Microphone: granted"), "the setup stays")
        try expect(body.contains(String(repeating: "word ", count: 39) + "word…"), "a long failure is cut to \(Report.shortFailureLength) characters")
        try expect(!body.contains(String(repeating: "word ", count: 41)), "and no longer")
    }

    private static func cutsWhatStillDoesntFit() throws {
        let limit = 900
        let link = report().issueLink(repository: repository, homeDirectory: home, timeZone: zone, limit: limit)
        try expect(link.isShortened, "a report that doesn't fit even shortened is cut")
        try expect(link.url.absoluteString.count <= limit, "to the limit: \(link.url.absoluteString.count)")
        let body = try issueBody(link.url)
        try expect(body.hasSuffix("\n…\n```"), "and says it was cut: \(body)")
        try expect(body.contains("```text\nVoiceToText 0.3.20"), "from the top")
        let tighter = report().issueLink(repository: repository, homeDirectory: home, timeZone: zone, limit: limit + 60)
        try expect(try issueBody(tighter.url).count > body.count, "a bigger limit keeps more")
    }

    private static func fencesTheReport() throws {
        let body = Report.issueBody(report: "a ```` b", shortened: false)
        try expect(body.contains("`````text\na ```` b\n`````"), "the fence outruns any backticks in the report")
    }

    // MARK: - Recent failures

    private static func remembersTheLastFiveFailures() throws {
        var entries: [Report.Failure] = []
        for index in 0..<7 {
            entries = RecentFailures.recording("  Failure \(index)\n", at: date(9, 9, index), in: entries)
        }
        try expectEqual(entries.map(\.message), ["Failure 6", "Failure 5", "Failure 4", "Failure 3", "Failure 2"], "newest first, five kept, trimmed")
        try expectEqual(entries.first?.date, date(9, 9, 6), "each keeps its time")
        try expectEqual(RecentFailures.recording(" \n", at: date(9, 9, 9), in: entries), entries, "a blank message isn't kept")
    }
}
