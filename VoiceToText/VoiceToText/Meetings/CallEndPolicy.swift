import Foundation

/// When the conversation card asks whether to stop a recording because the
/// call in it seems to be over — the reverse of `CallPromptPolicy`.
///
/// It follows the call apps that were on the microphone during the recording:
/// only the one whose call prompt started it, when one did, and every call app
/// for a recording started by hand. Once all of those have left the
/// microphone for `releaseGrace` and the recording has carried no sound for
/// `quietPeriod`, it asks — once. Keep Recording settles the question for the
/// rest of that recording; Stop & Transcribe ends the recording, and so does
/// letting the card time out, but only if the room stayed quiet the whole
/// time the card was up (`timeOut`). A followed app coming back to the
/// microphone takes the question back unanswered: the call goes on, and it may
/// be asked again when the app leaves for good. So does a card timing out over
/// a room that is talking again: the meeting outlived the call.
///
/// By hand, it waits for every call app it has seen to leave, not just one: a
/// recording that wasn't started from a prompt could be of any of them, and a
/// call app still on the microphone may be the call being recorded.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone;
/// `CallPromptController` feeds it the watcher's snapshots, the recording and
/// the clock.
nonisolated struct CallEndPolicy {
    /// The recording in progress, as far as the question is concerned.
    struct Recording: Equatable, Sendable {
        /// When it began, on the clock `update` is given. Also what tells one
        /// recording from the next.
        let startedAt: TimeInterval
        /// The app whose call prompt started it; nil for one started any
        /// other way (the pane, the shortcut, the menu bar, the iPhone).
        let trigger: CallApp?
        /// How long since the recording last carried sound (`isAudible`).
        let quietFor: TimeInterval
    }

    enum Change: Equatable, Sendable {
        case none
        /// Ask, naming the app that left the microphone.
        case show(CallApp)
        /// The question on screen no longer applies; it closes unanswered.
        case withdraw
    }

    /// How long the followed apps have to be off the microphone before it
    /// counts. Rides out an app reopening its input — a headset connecting,
    /// a device switch — the watcher seeing that as a brief gap.
    static let releaseGrace: TimeInterval = 5
    /// How long the recording has to have been silent. A call that is still
    /// going keeps playing through the Mac, which the recording hears even
    /// when the call app has stopped capturing (muted, in some apps), so
    /// silence is what tells a call that ended from one that paused.
    static let quietPeriod: TimeInterval = 10
    /// The smoothed meter level (`AudioLevel`, 0…1) that counts as sound:
    /// about -44 dBFS. Speech, the call's included, sits far above it; a
    /// quiet room's noise falls under `AudioLevel`'s -50 dBFS gate. Keys and
    /// fans in between only delay the question, never bring it on.
    static let audibleLevel: Double = 0.35

    static func isAudible(_ level: Double) -> Bool {
        level >= audibleLevel
    }

    private struct Followed {
        let app: CallApp
        /// When it left the microphone, while it is off it; nil while on.
        var offMicSince: TimeInterval?
    }

    /// The recording being followed, by its start.
    private var recordingStartedAt: TimeInterval?
    /// Call apps on the microphone at some point during that recording that
    /// it follows, by `CallApp.id`.
    private var followed: [String: Followed] = [:]
    /// Answered: nothing more is asked during this recording.
    private var isSettled = false
    /// The previous snapshot, which held until this one arrived.
    private var lastOnMic: [CallApp] = []
    /// The app the question on screen names.
    private(set) var shown: CallApp?
    /// When that question went up, on `update`'s clock.
    private var shownAt: TimeInterval?

    init() {}

    /// Whether the controller should keep re-checking on a clock: the
    /// question is up, or every followed app has left and only time (the
    /// grace, the quiet) stands in the way. Otherwise only the next snapshot
    /// can change the answer.
    var needsRecheck: Bool {
        shown != nil || (!isSettled && lastToLeave != nil)
    }

    /// Takes the call apps on the microphone now, the recording in progress
    /// (nil while none records, or while the offer is switched off), and
    /// says what the question should do. Safe to call with an unchanged
    /// snapshot: the controller re-checks on a timer while one waits.
    mutating func update(onMic: [CallApp], recording: Recording?, now: TimeInterval) -> Change {
        defer { lastOnMic = onMic }
        let wasShown = shown != nil
        guard let recording else {
            forgetRecording()
            return wasShown ? .withdraw : .none
        }
        if recording.startedAt != recordingStartedAt {
            forgetRecording()
            recordingStartedAt = recording.startedAt
            // The last recording's question, should a new one have started
            // before it was taken down.
            if wasShown { return .withdraw }
        }
        follow(onMic: onMic, trigger: recording.trigger, now: now)
        guard !isSettled else { return .none }

        let left = lastToLeave
        if shown != nil {
            // A sound alone leaves it up: it shouldn't vanish under a pointer
            // on its way to the card. `timeOut` weighs the sound instead.
            guard left != nil else {
                // A followed app is back on the microphone: the call goes on.
                takeDown()
                return .withdraw
            }
            return .none
        }
        guard let left,
              now - left.at >= Self.releaseGrace,
              recording.quietFor >= Self.quietPeriod else { return .none }
        shown = left.app
        shownAt = now
        return .show(left.app)
    }

    enum Timeout: Equatable, Sendable {
        /// The room stayed quiet: end the recording.
        case stop
        /// Someone spoke while the card was up: close it unanswered.
        case withdraw
    }

    /// The question on screen ran out its time unanswered. It ends the
    /// recording only if `recording` carried no sound since the question went
    /// up. Sound since then means people are talking again, so the question
    /// closes unanswered instead, and `update` asks again after the next
    /// quiet stretch.
    mutating func timeOut(recording: Recording?, now: TimeInterval) -> Timeout {
        guard let shownAt, shown != nil,
              let recording, recording.quietFor >= now - shownAt else {
            takeDown()
            return .withdraw
        }
        settle()
        return .stop
    }

    /// The person answered the question on screen, or it timed out. Every
    /// answer settles it: Keep Recording holds for the rest of this
    /// recording; Stop and the timeout end it, and the next recording starts
    /// afresh.
    mutating func settle() {
        guard shown != nil else { return }
        takeDown()
        isSettled = true
    }

    private mutating func takeDown() {
        shown = nil
        shownAt = nil
    }

    // MARK: Following

    /// An app in the last snapshot was on the microphone until this one
    /// arrived — during the recording, which had begun by then — so a call
    /// that leaves in the first snapshot since the recording started still
    /// counts as having been in it.
    private mutating func follow(onMic: [CallApp], trigger: CallApp?, now: TimeInterval) {
        // The trigger is known only once the start has returned; anything
        // followed before then, by hand's rules, is let go.
        if let trigger {
            followed = followed.filter { $0.key == trigger.id }
        }
        for app in lastOnMic + onMic where followed[app.id] == nil {
            guard trigger == nil || app == trigger else { continue }
            followed[app.id] = Followed(app: app, offMicSince: nil)
        }
        let onMicIDs = Set(onMic.map(\.id))
        for (id, entry) in followed {
            if onMicIDs.contains(id) {
                followed[id]?.offMicSince = nil
            } else if entry.offMicSince == nil {
                followed[id]?.offMicSince = now
            }
        }
    }

    /// The followed app that left the microphone last, and when — once every
    /// followed app has left it; nil while any is still on, or none was seen.
    private var lastToLeave: (app: CallApp, at: TimeInterval)? {
        guard !followed.isEmpty else { return nil }
        var latest: (app: CallApp, at: TimeInterval)?
        for entry in followed.values {
            guard let off = entry.offMicSince else { return nil }
            // Ties (two apps gone in one snapshot) by id, so the name the
            // card shows never depends on dictionary order.
            if let current = latest, off < current.at || (off == current.at && entry.app.id > current.app.id) {
                continue
            }
            latest = (entry.app, off)
        }
        return latest
    }

    private mutating func forgetRecording() {
        recordingStartedAt = nil
        followed = [:]
        isSettled = false
        takeDown()
    }
}

/// The end prompt's sentence, counting down with the ring in its button. In
/// three parts, so the card can set the time apart from the rest.
nonisolated struct CallEndCaption: Equatable, Sendable {
    let lead = "The call seems to be over. The recording stops and is transcribed in "
    /// "9 seconds", in whole seconds still to go, as the ring steps them.
    let timeLeft: String
    let tail = " unless you keep it going."

    init(secondsLeft: TimeInterval) {
        // Never "0 seconds": at zero the card is gone.
        let seconds = max(1, Int(secondsLeft.rounded(.up)))
        timeLeft = seconds == 1 ? "1 second" : "\(seconds) seconds"
    }

    var text: String { lead + timeLeft + tail }
}
