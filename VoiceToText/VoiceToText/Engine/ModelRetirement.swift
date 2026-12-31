import Foundation

/// The day a provider closes one of its models, and what its users move to.
///
/// Until that day the model works, the Models pane says when it ends, and no
/// list offers it as a new choice. From that day on, whatever was set to it
/// runs on `replacementID` instead (`ModelPicks.movingOff`).
nonisolated struct ModelRetirement: Hashable, Sendable {
    /// A calendar day counted in UTC. OpenAI names a day and no time zone, so
    /// every Mac moves over at the same moment, wherever it is.
    struct Day: Hashable, Sendable {
        let year: Int
        let month: Int
        let day: Int

        var start: Date {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantFuture
        }

        /// "26 February 2027", the same day in every time zone.
        var text: String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .gmt
            formatter.dateFormat = "d MMMM yyyy"
            return formatter.string(from: start)
        }
    }

    /// From developers.openai.com/api/docs/deprecations, checked in December
    /// 2026: whisper-1, gpt-4o-transcribe, gpt-4o-mini-transcribe and
    /// gpt-4o-transcribe-diarize all close on this day.
    static let openAITranscriptionDay = Day(year: 2027, month: 2, day: 26)

    let day: Day
    /// The catalog id everything set to this model moves to.
    let replacementID: String
    /// For a live model, the live one that could take its place. It costs
    /// more, so the user is asked and never moved to it.
    var liveReplacementID: String? = nil

    /// For a model that labels speakers, another provider's that does too:
    /// `replacementID` doesn't. It uploads the audio to that provider, on a key
    /// of its own, so the user is shown it and never moved to it.
    var speakerLabelsID: String? = nil
    /// Whether what `replacementID` transcribes loses its speaker labels.
    var endsSpeakerLabels: Bool { speakerLabelsID != nil }

    func isOver(at date: Date) -> Bool { date >= day.start }

    /// `liveReplacementID` where `role` can use it: a conversation is never
    /// transcribed live.
    func liveReplacementID(for role: ModelPicks.Role) -> String? {
        role == .conversations ? nil : liveReplacementID
    }

    /// `speakerLabelsID` where `role` can use it: only a conversation gets
    /// labels, never dictated text.
    func speakerLabelsID(for role: ModelPicks.Role) -> String? {
        role == .conversations ? speakerLabelsID : nil
    }

    /// Now. A debug build can stand on another day, to walk the change before
    /// it comes: `defaults write <bundle id> debug.today 2027-02-26T00:00:00Z`.
    static var today: Date {
        #if DEBUG
        if let stored = UserDefaults.standard.string(forKey: "debug.today"),
           let date = try? Date(stored, strategy: .iso8601) {
            return date
        }
        #endif
        return Date()
    }
}

/// The three models the user has chosen, by catalog id.
nonisolated struct ModelPicks: Equatable, Sendable {
    enum Role: String, Codable, CaseIterable, Sendable {
        case dictation, conversations, secondShortcut
    }

    var dictation: String
    /// Nil follows dictation.
    var conversations: String?
    var secondShortcut: String?

    /// Dictation always has a model, so setting it to nil does nothing.
    subscript(role: Role) -> String? {
        get {
            switch role {
            case .dictation: return dictation
            case .conversations: return conversations
            case .secondShortcut: return secondShortcut
            }
        }
        set {
            switch role {
            case .dictation: dictation = newValue ?? dictation
            case .conversations: conversations = newValue
            case .secondShortcut: secondShortcut = newValue
            }
        }
    }

    /// The picks with every one on a closed model moved to its replacement,
    /// and what moved. `closure` returns a model's retirement once it is
    /// closed, and nil for every other id, one it doesn't know included.
    func movingOff(
        _ closure: (String) -> ModelRetirement?
    ) -> (picks: ModelPicks, moves: [ClosedModelNotice.Move]) {
        var picks = self
        var moves: [ClosedModelNotice.Move] = []
        for role in Role.allCases {
            guard let id = self[role], let replacement = closure(id)?.replacementID else { continue }
            picks[role] = replacement
            moves.append(.init(role: role, from: id, to: replacement))
        }
        return (picks, moves)
    }
}

/// What the app moved off closed models, until the user has seen it. Kept
/// across launches, so a move made at login is still there to read.
nonisolated struct ClosedModelNotice: Codable, Equatable, Sendable {
    struct Move: Codable, Equatable, Sendable {
        let role: ModelPicks.Role
        let from: String
        let to: String
    }

    private(set) var moves: [Move]
    /// The one-line notice after a dictation has been shown.
    var isAnnounced = false

    init?(moves: [Move]) {
        guard !moves.isEmpty else { return nil }
        self.moves = moves
    }

    /// The moves still in force: a role the user has since given another
    /// model has nothing left to say. Nil when none is.
    func standing(in picks: ModelPicks) -> ClosedModelNotice? {
        var notice = self
        notice.moves = moves.filter { picks[$0.role] == $0.to }
        return notice.moves.isEmpty ? nil : notice
    }
}
