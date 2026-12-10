import Foundation

/// The plain-text report behind "Report a Problem…": which VoiceToText runs on
/// which Mac, the models in use and whether they're ready, the permissions,
/// the last failures the user saw and, when asked, the end of the app's own
/// log. The app sends no crash reports or telemetry, so this is what an issue
/// can go on instead of "it stopped pasting".
///
/// Everything that leaves the app this way passes through here, and this is
/// where the promise under the preview is kept: no transcripts, audio or
/// keys. The inputs carry none by construction (names, states, the failure
/// card's own sentences, log lines whose private values the system already
/// hides), and `redacted(_:homeDirectory:)` takes the home folder out of
/// paths and anything shaped like an API key out of what's left.
///
/// The sheet gathers the inputs; the wording, redaction, truncation and the
/// GitHub issue URL are here, Foundation-only and `nonisolated`, so the
/// harness can hold them.
nonisolated struct ProblemReport: Equatable, Sendable {
    struct Environment: Equatable, Sendable {
        var appVersion: String
        var build: String
        var flavor: Flavor
        /// "15.2 (24C101)".
        var macOSVersion: String
        /// "arm64", or "x86_64 (Rosetta)" for the Intel slice on Apple silicon.
        var architecture: String
        /// "Mac14,2", when the system says.
        var macModel: String?
    }

    /// Which build this is. The Mac app isn't sold through the App Store, so
    /// a signed release is the GitHub one.
    enum Flavor: String, Equatable, Sendable {
        case release = "Release"
        case dev = "Dev build"
        case debug = "Debug build"
        case unsigned = "Local build, unsigned"

        static func of(bundleIdentifier: String?, isDebug: Bool, hasSigningTeam: Bool) -> Flavor {
            if bundleIdentifier?.hasSuffix(".dev") == true { return .dev }
            if isDebug { return .debug }
            return hasSigningTeam ? .release : .unsigned
        }
    }

    struct Model: Equatable, Sendable {
        /// "Dictation", "Conversations", "Second shortcut", "Actions".
        var role: String
        /// The name the app shows; nil when none is chosen.
        var name: String?
        var state: ModelState
    }

    enum ModelState: Equatable, Sendable {
        case ready
        case downloading(fraction: Double)
        case notDownloaded
        case failed(String)
        /// A cloud model whose provider's API key is set.
        case keySet
        /// A cloud model with no key for its provider.
        case noKey
        case notChosen

        var label: String {
            switch self {
            case .ready: return "ready"
            case .downloading(let fraction): return "downloading, \(Int((fraction * 100).rounded()))%"
            case .notDownloaded: return "not downloaded"
            case .failed(let reason): return reason.isEmpty ? "failed" : "failed: \(reason)"
            case .keySet: return "API key set"
            case .noKey: return "no API key"
            case .notChosen: return "none chosen"
            }
        }
    }

    struct Permission: Equatable, Sendable {
        var name: String
        var state: PermissionState
    }

    enum PermissionState: String, Equatable, Sendable {
        case granted = "granted"
        case notGranted = "not granted"
        case denied = "denied"
        case notAsked = "not asked yet"
    }

    struct Failure: Equatable, Sendable {
        var date: Date
        /// What the failure card said.
        var message: String
    }

    struct LogLine: Equatable, Sendable {
        var date: Date
        var category: String
        var message: String
    }

    var environment: Environment
    var models: [Model]
    var permissions: [Permission]
    /// Newest first.
    var failures: [Failure]
    /// The log's last lines, oldest first; nil when the log wasn't asked for.
    var log: [LogLine]?
    var generatedAt: Date

    /// How many of the log's last lines a report may carry.
    static let logLineLimit = 200
    /// How many failures `RecentFailures` keeps and a report shows.
    static let failureLimit = 5
    /// GitHub, and browsers, stop accepting a new-issue URL somewhere past
    /// 8 KB; this leaves room for whatever a browser adds.
    static let issueURLLimit = 7000
    /// A failure message's length in the shortened report.
    static let shortFailureLength = 200

    // MARK: - Text

    /// The report as the sheet previews and copies it, redacted.
    func text(homeDirectory: String, timeZone: TimeZone = .current) -> String {
        var lines: [String] = []
        let env = environment
        lines.append("VoiceToText \(env.appVersion) (\(env.build)), \(env.flavor.rawValue)")
        lines.append((["macOS \(env.macOSVersion)", env.architecture] + [env.macModel].compactMap { $0 }).joined(separator: ", "))
        lines.append("Report made \(Self.format(generatedAt, "yyyy-MM-dd HH:mm ZZZZZ", timeZone))")

        lines.append("")
        lines.append("Models")
        for model in models {
            if let name = model.name, model.state != .notChosen {
                lines.append("  \(model.role): \(name), \(model.state.label)")
            } else {
                lines.append("  \(model.role): \(ModelState.notChosen.label)")
            }
        }

        lines.append("")
        lines.append("Permissions")
        for permission in permissions {
            lines.append("  \(permission.name): \(permission.state.rawValue)")
        }

        lines.append("")
        lines.append("Recent failures, newest first")
        if failures.isEmpty {
            lines.append("  None since VoiceToText started.")
        } else {
            let time = Self.formatter("yyyy-MM-dd HH:mm:ss", timeZone)
            for failure in failures.prefix(Self.failureLimit) {
                lines.append("  \(time.string(from: failure.date))  \(Self.oneLine(failure.message))")
            }
        }

        if let log {
            lines.append("")
            lines.append("Log, last \(min(log.count, Self.logLineLimit)) lines (private values show as <private>)")
            if log.isEmpty {
                lines.append("  Nothing logged.")
            }
            let time = Self.formatter("MM-dd HH:mm:ss.SSS", timeZone)
            for line in log.suffix(Self.logLineLimit) {
                lines.append("  \(time.string(from: line.date)) [\(line.category)] \(Self.oneLine(line.message))")
            }
        }

        return Self.redacted(lines.joined(separator: "\n"), homeDirectory: homeDirectory)
    }

    /// The report without its log and with each failure cut short, for an
    /// issue URL the full one doesn't fit in.
    var shortened: ProblemReport {
        var short = self
        short.log = nil
        short.failures = failures.map { failure in
            var cut = failure
            let message = Self.oneLine(failure.message)
            if message.count > Self.shortFailureLength {
                cut.message = String(message.prefix(Self.shortFailureLength - 1)) + "…"
            }
            return cut
        }
        return short
    }

    // MARK: - Redaction

    /// `text` with the home folder written as "~" (also inside a file URL,
    /// percent-encoded) and anything shaped like an API key or bearer token
    /// removed.
    static func redacted(_ text: String, homeDirectory: String) -> String {
        var result = text
        var home = homeDirectory
        while home.count > 1, home.hasSuffix("/") { home.removeLast() }
        // "/" or "" would turn every path into "~".
        if home.count > 1 {
            var forms = [home]
            if let encoded = home.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), encoded != home {
                forms.append(encoded)
            }
            for form in forms {
                // Not "/Users/ann" inside "/Users/anna".
                let pattern = NSRegularExpression.escapedPattern(for: form) + #"(?=/|$|[^A-Za-z0-9._%-])"#
                if let regex = try? NSRegularExpression(pattern: pattern) {
                    result = replacing(regex, in: result, with: "~")
                }
            }
        }
        for (regex, replacement) in secretPatterns {
            result = replacing(regex, in: result, with: replacement)
        }
        return result
    }

    /// OpenAI ("sk-…", "sk-proj-…", masked or not), ElevenLabs ("sk_…"),
    /// Groq ("gsk_…") and Tailscale ("tskey-…") keys, and bearer tokens.
    /// Compiled once: the preview redacts on every change of what it shows.
    private static let secretPatterns: [(NSRegularExpression, String)] = [
        (regex(#"\b(?:sk|gsk|rk)[-_][A-Za-z0-9_*\-]{8,}"#), "[key removed]"),
        (regex(#"\btskey-[A-Za-z0-9_\-]{8,}"#), "[key removed]"),
        (regex(#"(?i)\bbearer\s+[A-Za-z0-9._~+/=\-]{8,}"#), "Bearer [removed]"),
    ]

    // MARK: - GitHub issue

    struct IssueLink: Equatable, Sendable {
        let url: URL
        /// The URL carries a shortened report; the caller puts the full one
        /// on the clipboard, as the issue body says.
        let isShortened: Bool
    }

    /// A new-issue URL on `repository` with the report in its body, under
    /// `issueURLLimit` characters. When the full report doesn't fit, the body
    /// holds `shortened` (cut further if it must be) and says the full one is
    /// on the clipboard.
    func issueLink(
        repository: URL,
        homeDirectory: String,
        timeZone: TimeZone = .current,
        limit: Int = ProblemReport.issueURLLimit
    ) -> IssueLink {
        issueLink(
            fullText: text(homeDirectory: homeDirectory, timeZone: timeZone),
            repository: repository,
            homeDirectory: homeDirectory,
            timeZone: timeZone,
            limit: limit
        )
    }

    /// `issueLink(repository:…)` for a caller that already holds this
    /// report's `text(homeDirectory:timeZone:)`, made with the same home
    /// folder and time zone.
    func issueLink(
        fullText full: String,
        repository: URL,
        homeDirectory: String,
        timeZone: TimeZone = .current,
        limit: Int = ProblemReport.issueURLLimit
    ) -> IssueLink {
        let fullURL = Self.issueURL(repository: repository, body: Self.issueBody(report: full, shortened: false))
        if fullURL.absoluteString.count <= limit {
            return IssueLink(url: fullURL, isShortened: false)
        }

        let short = shortened.text(homeDirectory: homeDirectory, timeZone: timeZone)
        let shortURL = Self.issueURL(repository: repository, body: Self.issueBody(report: short, shortened: true))
        if shortURL.absoluteString.count <= limit {
            return IssueLink(url: shortURL, isShortened: true)
        }

        // Still too long (a very long list of models or permissions can't
        // happen today, but a URL past the limit fails outright): the longest
        // prefix of the short report that fits.
        let characters = Array(short)
        var low = 0
        var high = characters.count
        var best = Self.issueURL(repository: repository, body: Self.issueBody(report: "…", shortened: true))
        while low <= high {
            let mid = (low + high) / 2
            let candidate = Self.issueURL(
                repository: repository,
                body: Self.issueBody(report: String(characters.prefix(mid)) + "\n…", shortened: true)
            )
            if candidate.absoluteString.count <= limit {
                best = candidate
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return IssueLink(url: best, isShortened: true)
    }

    /// The issue's body: room for the user's own words, then the report in a
    /// fenced block so GitHub keeps its lines as they are.
    static func issueBody(report: String, shortened: Bool) -> String {
        let fence = fence(for: report)
        var lines = [
            "### What happened",
            "",
            "<!-- What you did, what happened, and what you expected instead. -->",
            "",
            "",
            "### Diagnostics",
            "",
        ]
        if shortened {
            lines += ["Full report copied: paste it here, in place of the shortened one below.", ""]
        }
        lines += ["\(fence)text", report, fence]
        return lines.joined(separator: "\n")
    }

    static func issueURL(repository: URL, body: String) -> URL {
        let base = repository.absoluteString.hasSuffix("/")
            ? String(repository.absoluteString.dropLast())
            : repository.absoluteString
        let encoded = body.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? ""
        return URL(string: "\(base)/issues/new?body=\(encoded)") ?? repository
    }

    /// Unreserved characters only: a "+" or "&" left as is would end or
    /// change the body.
    private static let queryValueAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    /// A code fence longer than any run of backticks in `text`.
    private static func fence(for text: String) -> String {
        var longest = 0
        var run = 0
        for character in text {
            run = character == "`" ? run + 1 : 0
            longest = max(longest, run)
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }

    // MARK: - Helpers

    private static func oneLine(_ text: String) -> String {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func format(_ date: Date, _ pattern: String, _ timeZone: TimeZone) -> String {
        formatter(pattern, timeZone).string(from: date)
    }

    /// One per pattern for a loop: the log runs to `logLineLimit` lines.
    private static func formatter(_ pattern: String, _ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are literals; one that doesn't compile is a bug the
        // harness catches.
        try! NSRegularExpression(pattern: pattern)
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: NSRegularExpression.escapedTemplate(for: template)
        )
    }
}
