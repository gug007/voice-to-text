import Foundation

/// When an update the user asked for during a conversation ("Install When It
/// Ends") may go ahead. The app quits and reopens by itself then, so the
/// conversation has to be over for good, nothing else may be in the way, and
/// both have to hold for a few seconds: long enough to see the conversation
/// land, and to start something else.
///
/// Lives in memory only, for one wish at a time. A newer release found
/// meanwhile takes the wish over: the user asked to be updated, and the older
/// one is no longer on offer.
///
/// Foundation-only and `nonisolated` so the harness compiles it standalone;
/// `AppUpdater` feeds it the app's state and the clock.
nonisolated struct ScheduledInstallPolicy: Equatable {
    /// How long everything has to stay quiet first.
    static let settleTime: TimeInterval = 5

    /// Whether nothing has been in the way for `settleTime`, asked about once
    /// a second. A look that finds something starts the count over.
    struct Quiet: Equatable {
        private var since: TimeInterval?

        mutating func hasSettled(isClear: Bool, now: TimeInterval) -> Bool {
            guard isClear else {
                since = nil
                return false
            }
            guard let since else {
                since = now
                return false
            }
            return now - since >= settleTime
        }
    }

    /// The update as the updater has it now.
    enum Offer: Equatable, Sendable {
        case available(version: String)
        /// A check is running and will say.
        case checking
        /// Withdrawn, failed, or installed already.
        case gone
    }

    enum Conversation: Equatable, Sendable {
        /// Recording, being transcribed or saved, or about to be.
        case inProgress
        /// It ended in an error the user has yet to see. Quitting would take
        /// the explanation, and its way out, off the screen.
        case failed
        /// Saved and transcribed, saved for later, or thrown away.
        case over
    }

    enum Decision: Equatable, Sendable {
        case wait
        case install
        /// The wish is off; the plain Install button is back.
        case drop
    }

    /// The release that will be installed.
    private(set) var version: String
    private var quiet = Quiet()

    init(version: String) {
        self.version = version
    }

    /// Asked about once a second. `isClear` is whether nothing but a
    /// conversation is in the way: no dictation, no other transcription, no
    /// card or dialog waiting for an answer.
    mutating func update(
        offer: Offer,
        conversation: Conversation,
        isClear: Bool,
        now: TimeInterval
    ) -> Decision {
        switch offer {
        case .gone: return .drop
        case .checking: return hold()
        case .available(let version): self.version = version
        }
        switch conversation {
        case .failed: return .drop
        case .inProgress: return hold()
        case .over: break
        }
        return quiet.hasSettled(isClear: isClear, now: now) ? .install : .wait
    }

    private mutating func hold() -> Decision {
        quiet = Quiet()
        return .wait
    }
}
