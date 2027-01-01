import Foundation

// MARK: - Settings search index
//
// Every setting the panes show, as data, so the sidebar's search field can
// find one by its title, its caption or a word people use for it ("hotkey"
// for Shortcut, "api key" for a provider in Models). Titles are copied from the panes as
// they appear on screen; captions are the row's own words (its default
// caption, where it has several). Choosing a result is `SettingsReveal`'s
// job: it switches pane, opens the disclosure that hides the row, and hands
// the row's anchor to `.settingsAnchor(_:)`.
//
// A central list rather than metadata on each row: it keeps the edits to the
// pane files to one anchor modifier where a row isn't a `SettingsRow` (those
// anchor themselves by title), and it can be matched without building a view.
//
// Pure Foundation, so `Tests/SettingsIndexHarness.swift` compiles it on its own.

nonisolated enum SettingsIndex {

    /// The sidebar panes. Raw values are `SettingsView.Section`'s and titles
    /// are the sidebar's; `SettingsView.Section.init?(_ pane:)` checks the two
    /// agree in debug builds.
    enum Pane: String, CaseIterable, Sendable {
        case general, meetings, history, hotkey, models, actions, corrections, iphone, updates

        var title: String {
            switch self {
            case .general: return "General"
            case .meetings: return "Conversations"
            case .history: return "History"
            case .hotkey: return "Shortcut"
            case .models: return "Models"
            case .actions: return "Actions"
            case .corrections: return "Corrections"
            case .iphone: return "iPhone"
            case .updates: return "Updates"
            }
        }
    }

    /// One setting.
    struct Entry: Identifiable, Equatable, Sendable {
        /// Stable and unique: "<pane>.<setting>".
        let id: String
        /// The row's title, exactly as the pane shows it.
        let title: String
        /// The row's caption (its default one where it changes).
        let caption: String?
        let pane: Pane
        /// Group header and/or disclosure between the pane and the row:
        /// ["Recording Options"], ["Dictation"]. Empty for an untitled group.
        let path: [String]
        /// The collapsed disclosure that hides the row, if any — see
        /// `Disclosure`.
        let disclosure: String?
        /// Other words for it, lowercase. Matched below the title and above
        /// the caption.
        let keywords: [String]
        /// Where to land, best first: the row's anchor, then stand-ins for a
        /// row that only exists in some states ("Keep original" only while
        /// Remove silence is on). Empty when the setting has no row of its
        /// own (a toolbar menu item): choosing it just opens the pane.
        let anchors: [String]
        /// "Conversations › Recording Options" — the line under a result.
        let breadcrumb: String
        /// What matching compares, normalized as the entry is made: the
        /// index is a `static let`, so a search normalizes only its query.
        fileprivate let folded: Folded

        init(
            _ id: String,
            _ title: String,
            caption: String? = nil,
            pane: Pane,
            path: [String] = [],
            disclosure: String? = nil,
            keywords: [String] = [],
            anchor: String? = nil,
            fallbacks: [String] = [],
            hasAnchor: Bool = true
        ) {
            self.id = id
            self.title = title
            self.caption = caption
            self.pane = pane
            self.path = path
            self.disclosure = disclosure
            self.keywords = keywords
            self.anchors = hasAnchor ? [anchor ?? title] + fallbacks : fallbacks
            self.breadcrumb = ([pane.title] + path).joined(separator: " › ")
            self.folded = Folded(title: title, keywords: keywords, caption: caption, breadcrumb: breadcrumb)
        }
    }

    /// An entry's matched fields, each through `normalized(_:)`.
    fileprivate struct Folded: Equatable, Sendable {
        let title: String
        let keywords: [String]
        let caption: String
        let breadcrumb: String
        /// Every field, for a match mid-word.
        let haystack: String

        init(title: String, keywords: [String], caption: String?, breadcrumb: String) {
            self.title = SettingsIndex.normalized(title)
            self.keywords = keywords.map(SettingsIndex.normalized)
            self.caption = caption.map(SettingsIndex.normalized) ?? ""
            self.breadcrumb = SettingsIndex.normalized(breadcrumb)
            haystack = ([self.title, self.caption, self.breadcrumb] + self.keywords).joined(separator: "\n")
        }
    }

    /// Disclosures a result can open. Each pairs with a
    /// `.settingsDisclosure(_:isExpanded:)` on the view that owns the state.
    enum Disclosure {
        static let recordingOptions = "conversations.recordingOptions"
        /// Inside Recording Options, so a result there opens that as well.
        static let callPromptApps = "conversations.callPromptApps"
        static let permissions = "general.permissions"
        /// Models' cloud providers, which its Show menu can leave out.
        static let cloudModels = "models.cloud"
    }

    /// Anchors that aren't a row title. A `SettingsRow` anchors itself by its
    /// title; anything else carries `.settingsAnchor(_:)` with one of these.
    enum Anchor {
        static let capture = "conversations.capture"
        static let reviewCard = "shortcut.reviewCard"
        static let iPhoneApp = "iphone.app"
        static let tailscale = "iphone.tailscale"
        static let version = "updates.version"
        static let vocabulary = "corrections.vocabulary"
        static let gpu = "models.gpu"

        /// A Models › In Use row, by its title.
        static func inUse(_ title: String) -> String { "models.inUse.\(title)" }

        /// A row of General › Permissions, by its `StatusItem` id.
        static func permission(_ id: String) -> String { "general.permission.\(id)" }
    }

    // MARK: - The entries

    /// In sidebar order, pane by pane and top to bottom within a pane — the
    /// order results with the same rank are listed in.
    static let entries: [Entry] = general + shortcut + conversations + history + models
        + actions + corrections + iPhone + updates

    private static let general: [Entry] = [
        Entry(
            "general.microphone", "Microphone",
            caption: "Used for dictation and conversations.",
            pane: .general, path: ["Dictation"],
            keywords: ["mic", "input", "input device", "audio input", "headset", "airpods", "test microphone"]
        ),
        Entry(
            "general.language", "Language",
            caption: "Pick one if short takes come back in the wrong language.",
            pane: .general, path: ["Dictation"],
            keywords: ["spoken language", "auto-detect", "detect language", "english"]
        ),
        Entry(
            "general.review", "Review before pasting",
            caption: "Every take opens in the review card first.",
            pane: .general, path: ["Dictation"],
            keywords: ["review card", "confirm", "check before paste", "edit before paste", "always", "never", "long takes"]
        ),
        Entry(
            "general.longTakes", "Long means over",
            caption: "Takes longer than this open in the review card: 10, 15, 30 or 60 seconds.",
            pane: .general, path: ["Dictation"],
            keywords: ["long takes", "long take", "threshold", "seconds", "take length"],
            // Only shown while Review before pasting is on Long takes.
            fallbacks: ["Review before pasting"]
        ),
        Entry(
            "general.hud", "Dictation HUD",
            caption: "Floats while you dictate: a pill with the timer and meter.",
            pane: .general, path: ["Dictation"],
            keywords: ["hud", "overlay", "floating card", "recording card", "size", "small", "medium", "large"]
        ),
        Entry(
            "general.launchAtLogin", "Launch at login",
            caption: "Starts VoiceToText in the background when you sign in.",
            pane: .general, path: ["App"],
            keywords: ["startup", "start at login", "open at login", "login items"]
        ),
        Entry(
            "general.dock", "Show in Dock",
            caption: "Turn off to keep VoiceToText in the menu bar only.",
            pane: .general, path: ["App"],
            keywords: ["dock icon", "hide dock icon", "menu bar only"]
        ),
        Entry(
            "general.menuBar", "Show in menu bar",
            caption: "Start dictation and reopen this window from the menu bar.",
            pane: .general, path: ["App"],
            keywords: ["menu bar icon", "status item", "tray"]
        ),
        Entry(
            "general.appearance", "Appearance",
            caption: "Follows macOS, including its light/dark schedule.",
            pane: .general, path: ["App"],
            keywords: ["dark mode", "light mode", "theme", "color scheme"]
        ),
        Entry(
            "general.appAPI", "Allow other apps to dictate",
            caption: "Other apps on this Mac can record and transcribe with your model.",
            pane: .general, path: ["App"],
            keywords: ["api", "app api", "local api", "integration", "lpm"]
        ),
        Entry(
            "general.permission.microphone", "Microphone",
            caption: "VoiceToText can record from your microphone.",
            pane: .general, path: ["Permissions"], disclosure: Disclosure.permissions,
            keywords: ["microphone access", "permission", "privacy"],
            anchor: Anchor.permission("microphone")
        ),
        Entry(
            "general.permission.accessibility", "Accessibility",
            caption: "Required for global shortcuts, Esc cancel, and typing text into other apps.",
            pane: .general, path: ["Permissions"], disclosure: Disclosure.permissions,
            keywords: ["accessibility access", "permission", "privacy", "paste into apps"],
            anchor: Anchor.permission("accessibility")
        ),
        Entry(
            "general.permission.hotkey", "Global hotkey",
            caption: "Whether the shortcuts are registered and work from any app.",
            pane: .general, path: ["Permissions"], disclosure: Disclosure.permissions,
            keywords: ["shortcut registration", "input monitoring", "permission"],
            anchor: Anchor.permission("hotkey")
        ),
    ]

    private static let shortcut: [Entry] = [
        Entry(
            "shortcut.dictation", "Dictation shortcut",
            caption: "Starts and stops dictation from any app.",
            pane: .hotkey, path: ["Dictation"],
            keywords: ["hotkey", "keyboard", "keyboard shortcut", "key", "option space", "right control", "trigger"]
        ),
        Entry(
            "shortcut.second", "Second shortcut",
            caption: "Starts and stops dictation from any app, with its own model.",
            pane: .hotkey, path: ["Dictation"],
            keywords: ["hotkey", "keyboard", "keyboard shortcut", "another shortcut", "second model"]
        ),
        Entry(
            "shortcut.mode", "Recording mode",
            caption: "Applies to both dictation shortcuts.",
            pane: .hotkey, path: ["Dictation"],
            keywords: ["hold to record", "press to toggle", "push to talk", "toggle", "hold"]
        ),
        Entry(
            "shortcut.escape", "Esc cancels dictation",
            caption: "Cancels while recording or reviewing. Turn off if Esc clashes with another app.",
            pane: .hotkey, path: ["Dictation"],
            keywords: ["escape", "esc key", "cancel"]
        ),
        Entry(
            "shortcut.conversation", "Conversation shortcut",
            caption: "Starts or stops a conversation recording from any app.",
            pane: .hotkey, path: ["Conversations"],
            keywords: ["hotkey", "keyboard", "keyboard shortcut", "meeting shortcut"]
        ),
        Entry(
            "shortcut.reviewCard", "In the Review Card",
            caption: "The keys for Paste, New line, Resume, Copy, Actions and Cancel.",
            pane: .hotkey,
            keywords: ["review card shortcuts", "keyboard", "paste", "return", "resume", "replace", "copy"],
            anchor: Anchor.reviewCard
        ),
    ]

    private static let recordingOptions = ["Recording Options"]

    private static let conversations: [Entry] = [
        Entry(
            "conversations.capture", "Screen + Audio",
            caption: "Records a display or one window, your microphone and everything playing on this Mac.",
            pane: .meetings,
            keywords: ["audio only", "screen recording", "record screen", "video", "capture", "what to record", "which screen", "display", "monitor", "window"],
            anchor: Anchor.capture
        ),
        Entry(
            "conversations.model", "Transcription model",
            caption: "Used for recordings and uploaded files.",
            pane: .meetings, path: recordingOptions, disclosure: Disclosure.recordingOptions,
            keywords: ["conversation model", "meeting model", "model", "same as dictation"],
            // Hidden while a file is imported.
            fallbacks: ["Remove silence"]
        ),
        Entry(
            "conversations.removeSilence", "Remove silence",
            caption: "Cuts stretches with no speech out of the saved audio before transcribing.",
            pane: .meetings, path: recordingOptions, disclosure: Disclosure.recordingOptions,
            keywords: ["trim", "pauses", "skip silence", "shorten"]
        ),
        Entry(
            "conversations.keepOriginal", "Keep original",
            caption: "Also saves the full recording next to the trimmed one.",
            pane: .meetings, path: recordingOptions, disclosure: Disclosure.recordingOptions,
            keywords: ["original audio", "untrimmed", "full recording"],
            // Only shown while Remove silence is on.
            fallbacks: ["Remove silence"]
        ),
        Entry(
            "conversations.callPrompt", "Suggest recording when a call starts",
            caption: "Zoom, Teams, FaceTime, Webex, Slack, Discord and browser calls. Nothing records until you click Record.",
            pane: .meetings, path: recordingOptions, disclosure: Disclosure.recordingOptions,
            keywords: ["call detection", "meeting detection", "auto record", "notification"]
        ),
        Entry(
            "conversations.callPromptApps", "Suggest recording for",
            caption: "Which call apps bring up the offer to record.",
            pane: .meetings, path: recordingOptions, disclosure: Disclosure.callPromptApps,
            keywords: [
                "never for", "call apps", "mute app", "ignore app", "zoom", "teams", "microsoft teams",
                "facetime", "webex", "discord", "slack", "huddle", "browser calls", "chrome", "safari", "arc", "edge",
                "firefox", "brave",
            ],
            // Only shown while "Suggest recording when a call starts" is on.
            fallbacks: ["Suggest recording when a call starts"]
        ),
        Entry(
            "conversations.callEndPrompt", "Offer to stop when the call ends",
            caption: "Asks once the call app lets go of the microphone and the recording goes quiet.",
            pane: .meetings, path: recordingOptions, disclosure: Disclosure.recordingOptions,
            keywords: ["call ended", "hang up", "auto stop", "stop recording", "end of call"],
            // Only shown while "Suggest recording when a call starts" is on.
            fallbacks: ["Suggest recording when a call starts"]
        ),
        Entry(
            "conversations.hud", "Conversation HUD",
            caption: "Floats over every app: meter, clock and the two Stop buttons.",
            pane: .meetings, path: recordingOptions, disclosure: Disclosure.recordingOptions,
            keywords: ["hud", "overlay", "floating card", "size", "small", "medium", "large", "off"]
        ),
    ]

    private static let historyOptions = ["History Options"]

    private static let history: [Entry] = [
        Entry(
            "history.saveNew", "Save New Dictations",
            caption: "Keeps each dictation in History with its audio.",
            pane: .history, path: historyOptions,
            keywords: ["save recordings", "keep dictations", "store", "privacy"],
            // The setting is a toolbar menu item; while it is off, the
            // pane's top row says so.
            anchor: "Saving new dictations is off"
        ),
        Entry(
            "history.showInFinder", "Show in Finder",
            caption: "Opens the folder your recordings are saved in.",
            pane: .history, path: historyOptions,
            keywords: ["folder", "files", "location"],
            hasAnchor: false
        ),
        Entry(
            "history.clearAll", "Clear All…",
            caption: "Permanently removes every saved recording and its transcript from this Mac.",
            pane: .history, path: historyOptions,
            keywords: ["delete all", "erase", "remove recordings"],
            hasAnchor: false
        ),
    ]

    private static let inUse = ["In Use"]

    private static let models: [Entry] = {
        var entries = [
            Entry(
                "models.dictation", "Dictation",
                caption: "The model that turns your dictation into text.",
                pane: .models, path: inUse,
                keywords: ["dictation model", "model", "engine", "whisper", "parakeet", "speech to text", "offline", "local"],
                anchor: Anchor.inUse("Dictation")
            ),
            Entry(
                "models.conversations", "Conversations",
                caption: "The model that transcribes conversations and imported files.",
                pane: .models, path: inUse,
                keywords: ["conversation model", "meeting model", "model"],
                anchor: Anchor.inUse("Conversations")
            ),
        ]
        entries += providerKeys
        #if arch(x86_64)
        entries.append(Entry(
            "models.gpu", "Use graphics card (GPU)",
            caption: "Local models transcribe faster on the graphics card.",
            pane: .models, path: ["On this Mac"],
            keywords: ["gpu", "graphics", "processor", "cpu", "intel", "speed"],
            anchor: Anchor.gpu
        ))
        #endif
        return entries
    }()

    private static let apiKey = ["API Key"]

    private static let providerKeys: [Entry] = [
        Entry(
            "models.key.openAI", "OpenAI",
            caption: "Transcription models · AI actions, summaries and Ask History",
            pane: .models, path: apiKey,
            disclosure: Disclosure.cloudModels,
            keywords: ["cloud", "api key", "key", "openai key", "gpt", "chatgpt"]
        ),
        Entry(
            "models.key.elevenLabs", "ElevenLabs",
            caption: "Transcription models · live streaming and speaker labels",
            pane: .models, path: apiKey,
            disclosure: Disclosure.cloudModels,
            keywords: ["cloud", "api key", "key", "eleven labs", "scribe", "realtime", "diarize", "who said what"]
        ),
        Entry(
            "models.key.groq", "Groq",
            caption: "Transcription models · fast and low cost",
            pane: .models, path: apiKey,
            disclosure: Disclosure.cloudModels,
            keywords: ["cloud", "api key", "key", "whisper"]
        ),
    ]

    /// The Microphone row, where the failure card's Check Microphone lands.
    static var microphone: Entry? {
        general.first { $0.id == "general.microphone" }
    }

    /// The entry of a provider's key row, by `CloudProvider`'s raw value.
    static func keyEntry(provider: String) -> Entry? {
        providerKeys.first { $0.id == "models.key.\(provider)" }
    }

    private static let actions: [Entry] = [
        Entry(
            "actions.add", "Add Action…",
            caption: "Enabled actions get ⌘1–⌘9 on the review card, top to bottom.",
            pane: .actions, path: ["Your Actions"],
            keywords: ["ai", "prompt", "translate", "summarize", "clean up", "rewrite", "fix grammar", "custom action", "review card"]
        ),
    ]

    private static let corrections: [Entry] = [
        Entry(
            "corrections.learn", "Learn from my edits",
            caption: "Fix a name or a term on the review card and VoiceToText offers to remember it.",
            pane: .corrections,
            keywords: ["learn", "autocorrect", "remember fixes"]
        ),
        Entry(
            "corrections.add", "Add Correction…",
            caption: "Made in every new transcript, dictation and conversations alike. A correction matches whole words, in any case.",
            pane: .corrections, path: ["Your Corrections"],
            keywords: ["replace", "replacement", "text replacement", "misspelled", "wrong word", "names", "terms"]
        ),
        Entry(
            "corrections.hint", "Hint these words to the model",
            caption: "Whisper and most cloud models get them as a hint.",
            pane: .corrections, path: ["Vocabulary"],
            keywords: ["vocabulary", "custom words", "dictionary", "jargon", "prompt"]
        ),
        Entry(
            "corrections.addWord", "Add Word…",
            caption: "Filled from your corrections. With a cloud model, the words travel with the audio.",
            pane: .corrections, path: ["Vocabulary"],
            keywords: ["vocabulary", "custom words", "dictionary", "names", "jargon"],
            anchor: Anchor.vocabulary
        ),
    ]

    private static let iPhone: [Entry] = [
        Entry(
            "iphone.app", "Voice to Text for iPhone",
            caption: "Free on the App Store. It records and transcribes on the phone, and controls this Mac.",
            pane: .iphone,
            keywords: ["phone", "ios", "app store", "mobile", "qr code", "scan"],
            anchor: Anchor.iPhoneApp
        ),
        Entry(
            "iphone.control", "Control from iPhone",
            caption: "Start and stop conversations, read them and play them back from the iPhone app.",
            pane: .iphone,
            keywords: ["phone", "remote", "remote control", "ios"]
        ),
        Entry(
            "iphone.listenLive", "Let iPhone listen live",
            caption: "Hear the conversation on your iPhone while this Mac records it.",
            pane: .iphone,
            keywords: ["phone", "live audio", "listen", "stream"],
            // Only shown while Control from iPhone is on.
            fallbacks: ["Control from iPhone"]
        ),
        Entry(
            "iphone.tailscale", "Tailscale",
            caption: "Sign in with the account your iPhone uses.",
            pane: .iphone,
            keywords: ["phone", "sign in", "account", "tailnet", "vpn", "network"],
            anchor: Anchor.tailscale,
            fallbacks: ["Control from iPhone"]
        ),
    ]

    private static let updates: [Entry] = [
        Entry(
            "updates.checkNow", "Check Now",
            caption: "The installed version, and whether a newer one is out.",
            pane: .updates,
            keywords: ["update", "version", "upgrade", "install update", "new version", "about"],
            anchor: Anchor.version
        ),
        Entry(
            "updates.automatic", "Check for updates automatically",
            caption: "At launch and once a day. VoiceToText asks before installing.",
            pane: .updates,
            keywords: ["auto update", "automatic updates"]
        ),
        Entry(
            "updates.releaseNotes", "Release notes",
            caption: "What changed in each version.",
            pane: .updates,
            keywords: ["changelog", "what's new", "changes", "github"]
        ),
        Entry(
            "updates.openSource", "Open source",
            caption: "MIT licensed. A star on GitHub helps other people find VoiceToText.",
            pane: .updates,
            keywords: ["github", "license", "source code", "star"]
        ),
        Entry(
            "updates.reportProblem", "Report a problem",
            caption: "Opens a GitHub issue with details of your setup. No transcripts, audio or keys.",
            pane: .updates,
            keywords: ["bug", "issue", "feedback", "support", "diagnostics", "crash", "help"]
        ),
    ]

    /// Every anchor an entry can land on. `.settingsAnchor(_:)` is a no-op
    /// for any other id, which is what lets every `SettingsRow` call it.
    static let anchorIDs: Set<String> = Set(entries.flatMap(\.anchors))

    // MARK: - Matching

    /// How well an entry matches, best first. An entry must match every term
    /// of the query somewhere; the rank says where.
    enum Rank: Int, Comparable, Sendable {
        /// The title is the query.
        case exactTitle
        /// The title starts with the query ("remove" → Remove silence).
        case titlePrefix
        /// A keyword is the query ("hotkey" → Dictation shortcut).
        case exactKeyword
        /// Every term starts a word of the title ("login launch").
        case titleWords
        /// A keyword starts with the query, or every term starts a word of
        /// the title or a keyword.
        case keywords
        /// … of the title, a keyword or the caption.
        case caption
        /// … of any of those or the breadcrumb ("recording options").
        case breadcrumb
        /// Every term occurs somewhere, mid-word included ("phone" in
        /// "Microphone").
        case anywhere

        static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// True when `query` has something to search for.
    static func isActive(_ query: String) -> Bool {
        !normalized(query).isEmpty
    }

    /// The entries matching `query`, best rank first and in index order
    /// within a rank. Empty for an empty query.
    static func search(_ query: String, in entries: [Entry] = entries) -> [Entry] {
        let query = normalized(query)
        guard !query.isEmpty else { return [] }
        let terms = terms(in: query)
        return entries.enumerated()
            .compactMap { index, entry in
                rank(of: entry, query: query, terms: terms).map { (rank: $0, index: index, entry: entry) }
            }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.entry)
    }

    /// How `entry` matches `query`, or nil if it doesn't.
    static func rank(of entry: Entry, query: String) -> Rank? {
        let query = normalized(query)
        guard !query.isEmpty else { return nil }
        return rank(of: entry, query: query, terms: terms(in: query))
    }

    private static func rank(of entry: Entry, query: String, terms: [String]) -> Rank? {
        let title = entry.folded.title
        let keywords = entry.folded.keywords
        let caption = entry.folded.caption
        let breadcrumb = entry.folded.breadcrumb

        if title == query { return .exactTitle }
        if title.hasPrefix(query) { return .titlePrefix }
        if keywords.contains(query) { return .exactKeyword }

        // Each term in the best field it starts a word of; the entry ranks as
        // its worst-placed term.
        let fields: [[String]] = [[title], keywords, [caption], [breadcrumb]]
        var worst = 0
        var allStartWords = true
        for term in terms {
            guard let field = fields.firstIndex(where: { $0.contains { startsWord(term, in: $0) } }) else {
                allStartWords = false
                break
            }
            worst = max(worst, field)
        }
        if allStartWords {
            switch worst {
            case 0: return .titleWords
            case 1: return .keywords
            case 2: return keywords.contains { $0.hasPrefix(query) } ? .keywords : .caption
            default: return keywords.contains { $0.hasPrefix(query) } ? .keywords : .breadcrumb
            }
        }
        if keywords.contains(where: { $0.hasPrefix(query) }) { return .keywords }

        return terms.allSatisfy { entry.folded.haystack.contains($0) } ? .anywhere : nil
    }

    // MARK: - Text

    /// Lowercased, without diacritics or apostrophes, whitespace collapsed:
    /// "Café’s  MODE" → "cafes mode". Both sides of every comparison go
    /// through this, so matching is case- and diacritic-insensitive.
    static func normalized(_ text: String) -> String {
        let folded = text
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
            .filter { $0 != "’" && $0 != "'" }
        return terms(in: folded).joined(separator: " ")
    }

    private static func terms(in text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Whether `term` occurs in `text` at the start of a word: at the very
    /// start, or after anything that isn't a letter or digit ("auto-detect"
    /// starts a word at "detect"; "iphone" doesn't at "phone").
    static func startsWord(_ term: String, in text: String) -> Bool {
        guard !term.isEmpty else { return false }
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let found = text.range(of: term, range: searchStart..<text.endIndex) {
            if found.lowerBound == text.startIndex { return true }
            let before = text[text.index(before: found.lowerBound)]
            if !before.isLetter && !before.isNumber { return true }
            searchStart = text.index(after: found.lowerBound)
        }
        return false
    }
}
