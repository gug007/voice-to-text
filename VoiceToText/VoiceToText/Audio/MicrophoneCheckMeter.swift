import Foundation

/// What Settings → General → Microphone's Test makes of the levels it hears:
/// the strip the meter draws, and a plain verdict — "Level good", "Too loud"
/// or "No signal".
///
/// It reads the numbers the dictation HUD reads, on the HUD's scale:
/// `AudioRecorder.onLevel` hands over `AudioLevel.perceptual` values, they are
/// smoothed by the HUD's own `AudioLevel.smoothed` into a strip as long as
/// its, and "Too loud" is the HUD's own `ClippingDetector` over the meter's
/// overload threshold. So a check that says "Too loud" is the card that would say it
/// mid-take, and a strip that sits flat here sits flat on the HUD.
///
/// Pure, so every verdict is a harness case (`Tests/MicrophoneCheckHarness.swift`)
/// rather than something to reproduce with a muted microphone.
nonisolated struct MicrophoneCheckMeter: Sendable {
    enum Verdict: Equatable, Sendable {
        /// Nothing heard yet, and not for long enough to call it silence.
        case listening
        case good
        case tooLoud
        case noSignal

        var title: String {
            switch self {
            case .listening: return "Listening…"
            case .good: return "Level good"
            case .tooLoud: return "Too loud"
            case .noSignal: return "No signal"
            }
        }

        /// What to do about it; nil when there is nothing to do.
        var advice: String? {
            switch self {
            case .listening, .good: return nil
            case .tooLoud: return "move back a little, or turn its input level down"
            case .noSignal: return "nothing heard — check it isn't muted, or choose another microphone"
            }
        }
    }

    /// How long a check runs before it stops itself.
    static let duration: TimeInterval = 10
    /// Near-silence this long, with nothing heard before it, is "No signal".
    static let silenceWindow: TimeInterval = 3
    /// The smoothed level a sound must reach to count as signal at all.
    /// `AudioLevel` gates everything under -50 dBFS to zero and its curve is
    /// steep just above that, so this sits at about -49 dBFS: "the meter
    /// moved", not "loud enough to transcribe". A muted input, or a device
    /// with nothing plugged into it, never gets here; a voice always does.
    static let signalFloor = 0.1

    /// Smoothed level above which a sample counts as clipping —
    /// `LevelBars.overloadThreshold`, passed in so this stays free of SwiftUI.
    let overloadThreshold: Double
    /// Smoothed levels, oldest → newest, for `LevelBars`.
    private(set) var history: [Double]
    /// The newest smoothed level.
    private(set) var level: Double = 0
    private(set) var verdict: Verdict = .listening

    private let startedAt: TimeInterval
    private var clipping = ClippingDetector()
    /// Once a voice has been heard the device is known to work; a pause after
    /// it is the user stopping, not the microphone failing, so it never turns
    /// the verdict back to "No signal".
    private var heardSignal = false

    /// `startedAt` is when capture came up, on the same monotonic clock as
    /// every later `update` and `advance`.
    init(overloadThreshold: Double, startedAt: TimeInterval) {
        self.overloadThreshold = overloadThreshold
        self.startedAt = startedAt
        history = Array(repeating: 0, count: AudioLevel.historyCount)
    }

    /// Feeds one level from `AudioRecorder.onLevel`. Returns the verdict
    /// afterwards.
    @discardableResult
    mutating func update(level raw: Double, at time: TimeInterval) -> Verdict {
        let smoothed = AudioLevel.smoothed(previous: level, raw: raw)
        level = smoothed
        history.removeFirst()
        history.append(smoothed)
        if smoothed >= Self.signalFloor { heardSignal = true }
        clipping.update(isClipping: smoothed > overloadThreshold, at: time)
        return advance(to: time)
    }

    /// Re-judges without a new level. Called on a clock as well as per level:
    /// an input that delivers no buffers at all never calls `update`, and is
    /// exactly the one that has to end up saying "No signal".
    @discardableResult
    mutating func advance(to time: TimeInterval) -> Verdict {
        if clipping.isSustained {
            verdict = .tooLoud
        } else if heardSignal {
            verdict = .good
        } else if time - startedAt >= Self.silenceWindow {
            verdict = .noSignal
        } else {
            verdict = .listening
        }
        return verdict
    }

    // MARK: - Presentation

    /// The microphone a check records from, named for the line under the
    /// meter: the pinned device while it is connected, otherwise the system
    /// default — which is where `AudioRecorder` goes for a pin that is
    /// unplugged, too. Nil before the first enumeration, or with no input.
    static func deviceName(
        storedUID: String?,
        lastKnownName: String?,
        snapshot: InputDeviceSnapshot?
    ) -> String? {
        guard let snapshot else { return nil }
        let resolved = MicrophoneSelection<InputDevice>.resolve(
            storedUID: storedUID,
            lastKnownName: lastKnownName
        ) { uid in snapshot.devices.first { $0.uid == uid } }
        if let pinned = resolved.pinned {
            return MicrophonePreference.normalized(pinned.device.name) ?? MicrophoneMenu.unnamedDeviceTitle
        }
        return MicrophonePreference.normalized(snapshot.defaultInputName)
    }

    /// The line under the meter: which microphone, then what to do about a bad
    /// verdict, or — while a fine one runs — when it ends.
    /// "MacBook Pro Microphone · stops after 10 seconds".
    static func caption(deviceName: String?, verdict: Verdict, isRunning: Bool) -> String? {
        let note = verdict.advice ?? (isRunning ? "stops after \(Int(duration)) seconds" : nil)
        let line = [deviceName, note].compactMap { $0 }.joined(separator: " · ")
        guard let first = line.first else { return nil }
        return first.uppercased() + line.dropFirst()
    }
}

/// Whether a dictation take has heard nothing at all since it began: a muted
/// microphone, or a headset still in its case. A pause looks the same on the
/// meter, so only a take's silent start counts, never one after a sound.
///
/// Pure, and on the check's own idea of a sound, so a take the card says is
/// silent is one that a check would call "No signal".
nonisolated struct SilentStartDetector: Sendable {
    /// Longer than the check's: someone may think before the first word.
    static let window: TimeInterval = 5

    private(set) var isSilent = false
    /// When the take began, until its first sound. Nil from then on, which is
    /// what keeps the warning from coming back.
    private var listeningSince: TimeInterval?

    mutating func begin(at time: TimeInterval) {
        isSilent = false
        listeningSince = time
    }

    /// Feeds one smoothed level. Returns whether the take is silent.
    mutating func update(level: Double, at time: TimeInterval) -> Bool {
        guard level < MicrophoneCheckMeter.signalFloor else {
            isSilent = false
            listeningSince = nil
            return false
        }
        return advance(to: time)
    }

    /// Re-judges without a new level, for an input that delivers none.
    mutating func advance(to time: TimeInterval) -> Bool {
        if let listeningSince, time - listeningSince >= Self.window { isSilent = true }
        return isSilent
    }
}
