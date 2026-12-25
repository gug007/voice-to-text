import Foundation

/// When the call prompt asks, and when it keeps quiet.
///
/// Each call app on the microphone is one session, from the moment it starts
/// capturing until it has been off the microphone for `sessionGap`. A session
/// is asked about at most once. Not now, letting the card time out, and Record
/// all settle it; Record settles every session, since the conversation it
/// starts takes in whatever else is on the microphone too. A session that
/// starts while a conversation records is settled on the spot — the recording
/// already has the call — and so is every call already going when watching
/// begins (`adoptBaseline`): the prompt is for a call starting, and a relaunch
/// mid-call must not ask again about a call the person already answered.
/// So is a call in an app the person has silenced (`update`'s `silenced`),
/// which is why switching the app back on mid-call asks about its next call
/// and not this one.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone;
/// `CallPromptController` feeds it the watcher's snapshots and the clock.
nonisolated struct CallPromptPolicy {
    /// What the rest of the app is doing, as far as the prompt is concerned.
    enum Activity: Equatable, Sendable {
        /// Nothing in the way.
        case free
        /// Dictation is running. A new prompt waits for it to end; one
        /// already on screen stays — it sits at the other end of the screen
        /// from the dictation card, and leaves on its own.
        case dictating
        /// A conversation is being saved, a file imported, or one is between
        /// starting and stopping. Record could not start one, so a prompt on
        /// screen is withdrawn and new ones wait. A transcript running for the
        /// last call is not this: the next call can be recorded meanwhile.
        case conversationBusy
        /// A conversation is recording, and has the call already.
        case recordingConversation
    }

    enum Answer: Equatable, Sendable {
        case record
        case notNow
        case timedOut
        /// Not now, and never again for this app: the caller silences it.
        case never
    }

    enum Change: Equatable, Sendable {
        case none
        case show(CallApp)
        /// The prompt on screen no longer applies; it closes unanswered.
        case withdraw
    }

    /// How long an app has to be off the microphone before its next capture
    /// counts as a new call. Long enough to ride out an app reopening its
    /// input — a pre-join screen handing over to the call, a headset
    /// connecting, mute in an app that stops capturing for it — and short
    /// enough that back-to-back meetings still each get asked.
    static let sessionGap: TimeInterval = 60

    private struct Session {
        let app: CallApp
        let startedAt: TimeInterval
        /// When it left the microphone, while it is off it; nil while on.
        var offMicSince: TimeInterval?
        var isSettled: Bool
    }

    private var sessions: [String: Session] = [:]
    /// The app the prompt on screen is asking about.
    private(set) var shown: CallApp?

    init() {}

    /// A session that would be asked about if nothing were in the way: the
    /// controller keeps re-checking while one waits.
    var hasWaiting: Bool {
        shown == nil && sessions.values.contains { !$0.isSettled && $0.offMicSince == nil }
    }

    /// The first snapshot after watching starts. Whatever is on the microphone
    /// already is treated as answered.
    mutating func adoptBaseline(onMic: [CallApp], now: TimeInterval) {
        sessions = [:]
        shown = nil
        for app in onMic {
            sessions[app.id] = Session(app: app, startedAt: now, offMicSince: nil, isSettled: true)
        }
    }

    /// Takes the call apps on the microphone now and what the app is doing,
    /// and says what the prompt should do. Safe to call with an unchanged
    /// snapshot: the controller re-checks on a timer while a prompt waits.
    /// `silenced` holds the ids of the apps never to ask about; a prompt on
    /// screen for one of them is withdrawn.
    mutating func update(
        onMic: [CallApp],
        silenced: Set<String> = [],
        activity: Activity,
        now: TimeInterval
    ) -> Change {
        track(onMic: onMic, now: now)
        for id in sessions.keys where silenced.contains(id) { sessions[id]?.isSettled = true }
        if let shown, silenced.contains(shown.id) { return withdrawShown() }

        switch activity {
        case .recordingConversation:
            for id in sessions.keys { sessions[id]?.isSettled = true }
            return withdrawShown()
        case .conversationBusy:
            return withdrawShown()
        case .dictating:
            return .none
        case .free:
            guard shown == nil else { return .none }
            // The longest-waiting call first; one prompt at a time.
            let next = sessions.values
                .filter { !$0.isSettled && $0.offMicSince == nil }
                .min { $0.startedAt < $1.startedAt }
            guard let next else { return .none }
            shown = next.app
            return .show(next.app)
        }
    }

    /// The person's answer to the prompt on screen, or its timing out.
    mutating func answer(_ answer: Answer) {
        guard let app = shown else { return }
        shown = nil
        switch answer {
        case .record:
            for id in sessions.keys { sessions[id]?.isSettled = true }
        case .notNow, .timedOut, .never:
            sessions[app.id]?.isSettled = true
        }
    }

    // MARK: Sessions

    private mutating func track(onMic: [CallApp], now: TimeInterval) {
        let onMicIDs = Set(onMic.map(\.id))
        for (id, session) in sessions {
            if let off = session.offMicSince, now - off >= Self.sessionGap, id != shown?.id {
                // Gone past the gap: over. Back on the mic, it is a new call,
                // re-created below.
                sessions[id] = nil
            } else if onMicIDs.contains(id) {
                sessions[id]?.offMicSince = nil
            } else if session.offMicSince == nil {
                sessions[id]?.offMicSince = now
            }
        }
        for app in onMic where sessions[app.id] == nil {
            sessions[app.id] = Session(app: app, startedAt: now, offMicSince: nil, isSettled: false)
        }
    }

    /// Settles the session on screen without an answer.
    private mutating func withdrawShown() -> Change {
        guard let app = shown else { return .none }
        shown = nil
        sessions[app.id]?.isSettled = true
        return .withdraw
    }
}
