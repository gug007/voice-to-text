import Foundation
import Observation
import OSLog

/// Runs Settings → General → Microphone's Test: up to ten seconds of capture
/// from the microphone dictation would use, metered and judged by
/// `MicrophoneCheckMeter`, then thrown away. Nothing is written to disk, kept
/// in History or transcribed.
///
/// The microphone opens on `start(deviceName:)` and nowhere else — never
/// because the pane is on screen — and closes on `stop()`, which the row calls
/// for its Stop button, for the pane going away and for a dictation or
/// conversation starting. The check also stops itself after
/// `MicrophoneCheckMeter.duration`.
@Observable
@MainActor
final class MicrophoneCheck {
    static let shared = MicrophoneCheck()

    enum Phase: Equatable {
        /// Nothing to show.
        case idle
        /// Waiting for capture to come up; a Bluetooth input can take seconds.
        case starting
        case running
        /// Stopped with a verdict worth leaving on screen, over a frozen meter.
        case finished
        /// Capture could not start.
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var meter = MicrophoneCheck.freshMeter()
    /// The microphone being checked, as named when the check started.
    private(set) var deviceName: String?

    var isRunning: Bool { phase == .starting || phase == .running }

    /// Its own recorder, not dictation's, so a check can never touch a take's
    /// capture — and one that holds no hardware between checks
    /// (`AudioRecorder(warmsAhead:)`). Created on the first check, so a pane
    /// nobody tests builds nothing at all.
    @ObservationIgnored private lazy var recorder = AudioRecorder(warmsAhead: false)
    /// Bumped by every start and stop. A level, a failure or a finished start
    /// that belongs to an older run is dropped.
    @ObservationIgnored private var run: UInt64 = 0
    /// The recorder's starts and stops, one after another. A start that comes
    /// back after its check was stopped has to stop its own capture, and must
    /// do so before the next check's start — never after, where it would stop
    /// that one instead.
    @ObservationIgnored private var lastStep: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?

    private init() {}

    func start(deviceName: String?) {
        guard !isRunning else { return }
        run &+= 1
        let id = run
        self.deviceName = deviceName
        meter = Self.freshMeter()
        phase = .starting
        let recorder = recorder
        enqueue { [weak self] in
            // Stopped before its turn came: the microphone never opens.
            guard let self, self.run == id else { return }
            // Armed here rather than at the click, so a stop still queued
            // ahead of this start cannot disarm them as it finishes.
            recorder.onLevel = { [weak self] level in self?.note(level, run: id) }
            // Only fires once capture could not be brought back after a
            // device change, by which point it has already stopped.
            recorder.onConfigurationChange = { [weak self] _ in self?.end(run: id) }
            do {
                try await recorder.start()
            } catch {
                AppLog.audio.error("Microphone check could not start: \(error.localizedDescription, privacy: .public)")
                // Nothing is recording, but a graph the failed start built
                // is still held; stopping is what releases it.
                _ = await recorder.stop()
                guard self.run == id else { return }
                self.phase = .failed("Couldn't open the microphone: \(error.localizedDescription)")
                return
            }
            guard self.run == id else {
                _ = await recorder.stop()
                return
            }
            // Timed from when capture came up, not from the click: the
            // seconds a Bluetooth input takes to answer are not silence.
            self.meter = Self.freshMeter()
            self.phase = .running
            self.runClock(run: id)
        }
    }

    /// Ends a check that is starting or running. A verdict it reached stays
    /// on screen until `reset()`; one stopped before it could say anything
    /// leaves nothing.
    func stop() {
        guard isRunning else { return }
        run &+= 1
        clock?.cancel()
        clock = nil
        phase = meter.verdict == .listening ? .idle : .finished
        let recorder = recorder
        enqueue { _ = await recorder.stop() }
    }

    /// Stops, and forgets the last result: the pane went away, or a different
    /// microphone was chosen and the result no longer describes it.
    func reset() {
        stop()
        phase = .idle
    }

    private func note(_ level: Double, run id: UInt64) {
        guard run == id, phase == .running else { return }
        meter.update(level: level, at: Self.now())
    }

    private func end(run id: UInt64) {
        guard run == id else { return }
        stop()
    }

    /// Re-judges a few times a second whether or not levels arrive — an input
    /// that delivers nothing is the "No signal" case — and stops the check
    /// when its time is up.
    private func runClock(run id: UInt64) {
        clock?.cancel()
        let started = Self.now()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.run == id, !Task.isCancelled else { return }
                let now = Self.now()
                if now - started >= MicrophoneCheckMeter.duration {
                    self.stop()
                    return
                }
                self.meter.advance(to: now)
            }
        }
    }

    private func enqueue(_ step: @escaping @MainActor () async -> Void) {
        let previous = lastStep
        lastStep = Task {
            await previous?.value
            await step()
        }
    }

    private static func freshMeter() -> MicrophoneCheckMeter {
        MicrophoneCheckMeter(overloadThreshold: LevelBars.overloadThreshold, startedAt: now())
    }

    /// The monotonic clock the HUD's clipping detector runs on.
    private static func now() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }
}
