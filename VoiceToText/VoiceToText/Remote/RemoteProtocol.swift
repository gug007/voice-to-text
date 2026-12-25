import Foundation

/// The wire contract between the Mac app and the iPhone app's "Mac" features:
/// the port, the paths and every JSON body, in one Foundation-only file that
/// both targets compile (Mobile/project.yml lists it) and the harness tests.
///
/// The Mac serves plain HTTP/1.1 on `port`. Over Tailscale the transport is
/// already WireGuard-encrypted end to end and the Mac checks every caller's
/// identity (`RemoteAccessPolicy`), so the HTTP layer adds neither TLS nor a
/// token. `version` goes up on a change an older phone would misread, and
/// when the Mac gains a route, so the phone knows before asking whether this
/// Mac answers it (`Since`); adding an optional field doesn't need it.
nonisolated enum RemoteProtocol {
    static let version = 2
    /// Fixed so the phone never has to discover it. Unassigned by IANA and
    /// unused by anything else in this app.
    static let port: UInt16 = 47610

    /// The first `version` with each route added after 1. A Mac below it
    /// doesn't have the route, and the phone does without it.
    enum Since {
        /// `Path.searchConversations`. Before it the phone searches only
        /// each row's `preview`.
        static let fullTextSearch = 2
    }

    enum Path {
        static let status = "/v1/status"
        static let startConversation = "/v1/conversation/start"
        static let stopConversation = "/v1/conversation/stop"
        /// Stop & Save: stops like `stopConversation` but files the audio
        /// without transcribing it. Only on a Mac whose status says
        /// `stopAndSave`; an older one answers 404.
        static let saveConversation = "/v1/conversation/save"
        static let liveAudio = "/v1/conversation/live"
        static let conversations = "/v1/conversations"
        /// `GET` with `?q=`: `RemoteSearchResults`. Its own path rather than
        /// a query on `conversations`, which an older Mac would answer with
        /// the whole list as if nothing had been asked; here it says 404.
        static let searchConversations = "\(conversations)/search"

        static func conversation(_ id: UUID) -> String {
            "\(conversations)/\(id.uuidString)"
        }

        static func audio(_ id: UUID) -> String {
            "\(conversation(id))/audio"
        }

        /// The search path with `text` as `q`, percent-encoded so `&`, `+`,
        /// `#` and the rest arrive as typed.
        static func search(for text: String) -> String {
            "\(searchConversations)?q=\(text.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? "")"
        }

        private static let queryValueAllowed: CharacterSet = {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&+=?#")
            return allowed
        }()
    }

    /// Reads back what `Path.search(for:)` sent: a raw
    /// `q` value, percent-decoded, `+` read as a space as forms send it.
    /// Nil when there is nothing to search for.
    static func searchText(fromQueryValue raw: String?) -> String? {
        guard let raw,
              let text = raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// Dates as seconds since 1970: both ends are Swift, and it round-trips
    /// sub-second precision that ISO 8601 would drop.
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}

/// `GET /v1/status`, and the reply to start and stop: the Mac's conversation
/// recorder as the phone shows it.
nonisolated struct RemoteStatus: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        case idle
        case recording
        case transcribing
        /// Transcribing a file dropped onto the Mac. The phone shows it as
        /// transcribing; it is its own case so the Mac never claims a
        /// recording it isn't making.
        case importing
        case error
    }

    var state: State
    /// Seconds recorded so far; 0 unless recording.
    var elapsed: Double
    /// The error text in `.error`; the last save confirmation while idle.
    var message: String?
    /// The Mac's own name, for the phone's card.
    var mac: String
    var appVersion: String
    var `protocol`: Int
    var liveListen: Bool? = nil
    var listeners: Int? = nil
    /// True when this Mac answers `Path.saveConversation`. Absent from a Mac
    /// that predates Stop & Save, so the phone offers it only where it works.
    var stopAndSave: Bool? = nil
    /// True while `.transcribing` is only filing a recording that has just
    /// stopped, so the phone says Saving rather than Transcribing.
    var saving: Bool? = nil
    /// How many recordings are being transcribed, or wait to be, while the
    /// recorder is free for the next one. Absent when none are, and from a Mac
    /// that reports `.transcribing` until a transcript is done.
    var pendingTranscripts: Int? = nil
}

nonisolated extension RecordingHistoryEntry {
    /// A recording as the phone should read it while the Mac transcribes it.
    /// Its stored status says what went wrong should the app never finish,
    /// which isn't true yet; a phone without `isTranscribing` then says "Not
    /// transcribed yet" rather than show that failure.
    var beingTranscribed: RecordingHistoryEntry {
        updatingStatus(.init(kind: .deferred, message: "Your Mac is transcribing it.")) ?? self
    }

    /// What every reply to the phone carries for this recording.
    /// `transcribing` are the ones being transcribed, or waiting to be.
    func asSeenByPhone(transcribing: Set<UUID>) -> RecordingHistoryEntry {
        transcribing.contains(id) ? beingTranscribed : self
    }
}

/// One conversation in `GET /v1/conversations`: enough for a list row, so
/// the list never carries every transcript in full.
nonisolated struct RemoteConversationRow: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    let durationSeconds: Double
    /// The transcript's opening, whitespace collapsed; empty when untranscribed.
    let preview: String
    let hasSummary: Bool
    let hasActionItems: Bool
    let isUntranscribed: Bool
    let modelName: String?
    /// True when it is untranscribed by choice (Stop & Save) rather than by
    /// a failure. Optional, and absent unless true: older Macs never send it.
    let isSavedForLater: Bool?
    /// The file it was imported from, if it was. Optional: older Macs never
    /// send it, and an older phone ignores it.
    let sourceFileName: String?
    /// True while the Mac is transcribing it, or about to. Optional like
    /// `isSavedForLater`, and only on a row with no transcript yet.
    let isTranscribing: Bool?

    /// Long enough for the two lines a row shows at the largest phone width.
    static let previewLength = 160

    init(
        id: UUID,
        createdAt: Date,
        durationSeconds: Double,
        preview: String,
        hasSummary: Bool,
        hasActionItems: Bool,
        isUntranscribed: Bool,
        modelName: String?,
        isSavedForLater: Bool? = nil,
        sourceFileName: String? = nil,
        isTranscribing: Bool? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.durationSeconds = durationSeconds
        self.preview = preview
        self.hasSummary = hasSummary
        self.hasActionItems = hasActionItems
        self.isUntranscribed = isUntranscribed
        self.modelName = modelName
        self.isSavedForLater = isSavedForLater
        self.sourceFileName = sourceFileName
        self.isTranscribing = isTranscribing
    }

    init(entry: RecordingHistoryEntry, isTranscribing: Bool = false) {
        let untranscribed = entry.transcriptIsPlaceholder
        self.init(
            id: entry.id,
            createdAt: entry.createdAt,
            durationSeconds: entry.durationSeconds,
            preview: untranscribed ? "" : Self.preview(of: entry.transcript),
            hasSummary: entry.summary != nil,
            hasActionItems: !(entry.actionItems?.items.isEmpty ?? true),
            isUntranscribed: untranscribed,
            modelName: entry.modelName,
            isSavedForLater: entry.isSavedForLater ? true : nil,
            sourceFileName: entry.sourceFileName,
            isTranscribing: untranscribed && isTranscribing ? true : nil
        )
    }

    static func preview(of transcript: String) -> String {
        let collapsed = transcript
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        guard collapsed.count > previewLength else { return collapsed }
        return String(collapsed.prefix(previewLength)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// `GET /v1/conversations`, newest first. An object rather than a bare
/// array so a later field (paging, a total) is not a breaking change.
nonisolated struct RemoteConversationList: Codable, Equatable, Sendable {
    let conversations: [RemoteConversationRow]

    /// Only conversations: dictations stay on the Mac. `transcribing` are the
    /// ones being transcribed, or waiting to be.
    static func make(from entries: [RecordingHistoryEntry], transcribing: Set<UUID> = []) -> RemoteConversationList {
        RemoteConversationList(conversations: entries
            .filter { $0.source == .meeting }
            .sorted { $0.createdAt > $1.createdAt }
            .map {
                RemoteConversationRow(
                    entry: $0.asSeenByPhone(transcribing: transcribing),
                    isTranscribing: transcribing.contains($0.id)
                )
            })
    }
}

/// One conversation found by `GET /v1/conversations/search`: its row, and
/// where the text matched, so the phone can show the words around a match
/// said an hour in rather than the opening lines.
nonisolated struct RemoteSearchHit: Codable, Identifiable, Hashable, Sendable {
    /// Which text the snippet comes from. A field this build doesn't know
    /// reads as `other` rather than failing the whole reply.
    enum Field: String, Codable, Sendable {
        case transcript
        case summary
        case actionItems
        case customResult
        /// The match is in something without a passage to show (the date,
        /// the model, a speaker's name, the file's name); the snippet is empty.
        case other

        init(from decoder: Decoder) throws {
            self = Field(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }

    /// Conversations have no title of their own: the row's date is what the
    /// phone heads one with, as it does in the list.
    let conversation: RemoteConversationRow
    let field: Field
    /// A custom result's own title, for a match in one.
    let label: String?
    /// `SearchSnippet.text`; empty for `other`.
    let snippet: String
    /// The match in `snippet`, in UTF-16 code units.
    let matchLocation: Int?
    let matchLength: Int?

    var id: UUID { conversation.id }

    /// The passage of `entry` the snippet shows: the transcript when any
    /// term is in it, else the summary, the action items, the custom results.
    /// `terms` are `HistorySearch.terms(in:)` of the query that found it.
    static func make(entry: RecordingHistoryEntry, terms: [String]) -> RemoteSearchHit {
        var passages: [(field: Field, label: String?, text: String)] = []
        if !entry.transcriptIsPlaceholder { passages.append((.transcript, nil, entry.transcript)) }
        if let summary = entry.summary { passages.append((.summary, nil, summary.text)) }
        for item in entry.actionItems?.items ?? [] {
            passages.append((.actionItems, nil, item.text))
            if let owner = item.owner { passages.append((.actionItems, nil, owner)) }
        }
        for custom in entry.customInsightList {
            passages.append((.customResult, custom.title, custom.title))
            passages.append((.customResult, custom.title, custom.text))
        }
        let row = RemoteConversationRow(entry: entry)
        for passage in passages {
            guard let found = SearchSnippet.make(in: passage.text, terms: terms) else { continue }
            return RemoteSearchHit(
                conversation: row,
                field: passage.field,
                label: passage.label,
                snippet: found.text,
                matchLocation: found.matchLocation,
                matchLength: found.matchLength
            )
        }
        return RemoteSearchHit(
            conversation: row, field: .other, label: nil, snippet: "",
            matchLocation: nil, matchLength: nil
        )
    }
}

/// `GET /v1/conversations/search?q=`: every conversation the Mac's own
/// History search finds for `q`, newest first, so a word said fourteen
/// minutes in is found too.
nonisolated struct RemoteSearchResults: Codable, Equatable, Sendable {
    let hits: [RemoteSearchHit]
}

/// The body of every 4xx/5xx reply.
nonisolated struct RemoteErrorBody: Codable, Equatable, Sendable {
    let error: String
}

/// Tailscale host names for the two apps. Fixed prefixes are how the phone
/// tells a VoiceToText Mac from every other machine on the tailnet; the rest
/// is the device's own name, so two Macs are told apart in the picker and in
/// the Tailscale admin console.
nonisolated enum RemoteHostName {
    static let macPrefix = "voicetotext-mac"
    static let phonePrefix = "voicetotext-iphone"

    /// A DNS label is at most 63 characters.
    static let maxLength = 63

    static func mac(computerName: String) -> String {
        make(prefix: macPrefix, deviceName: computerName)
    }

    /// iOS reports a generic "iPhone" for the device name unless the app holds
    /// an entitlement it doesn't, and "voicetotext-iphone-iphone" says
    /// nothing more than the prefix does.
    static func phone(deviceName: String) -> String {
        let name = sanitize(deviceName)
        if name == "iphone" || name == "ipad" { return phonePrefix }
        return make(prefix: phonePrefix, deviceName: deviceName)
    }

    /// Whether a peer's host name is a VoiceToText Mac's.
    static func isMac(_ hostName: String) -> Bool {
        let name = hostName.lowercased()
        return name == macPrefix || name.hasPrefix(macPrefix + "-")
    }

    /// "Gurgen’s MacBook Pro" → "gurgens-macbook-pro": Latin letters (accents
    /// folded, other scripts transliterated), digits and single hyphens.
    static func sanitize(_ name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let folded = latin.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out = ""
        var pendingHyphen = false
        for scalar in folded.unicodeScalars {
            switch scalar {
            case "a"..."z", "0"..."9":
                if pendingHyphen, !out.isEmpty { out.append("-") }
                pendingHyphen = false
                out.unicodeScalars.append(scalar)
            case "A"..."Z":
                if pendingHyphen, !out.isEmpty { out.append("-") }
                pendingHyphen = false
                out.unicodeScalars.append(Unicode.Scalar(scalar.value + 32)!)
            case "'", "\u{2019}", "\u{2018}", "`":
                continue
            default:
                pendingHyphen = true
            }
        }
        return out
    }

    private static func make(prefix: String, deviceName: String) -> String {
        let name = sanitize(deviceName)
        guard !name.isEmpty else { return prefix }
        let room = maxLength - prefix.count - 1
        var trimmed = String(name.prefix(room))
        while trimmed.hasSuffix("-") { trimmed.removeLast() }
        return trimmed.isEmpty ? prefix : "\(prefix)-\(trimmed)"
    }
}
