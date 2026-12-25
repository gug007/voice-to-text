import AppKit
import AVFoundation
import Observation
import OSLog

/// Plays back saved recordings for History and Conversations: one at a time,
/// with pause, seeking, ±15-second skips and one speed for every recording.
/// The row's play button and the open row's player strip drive this one
/// shared instance, so loading a clip anywhere replaces whatever was loaded.
///
/// A clip stays loaded when it pauses or finishes — so the strip keeps its
/// place, and Play after the end starts over — until another one loads, its
/// row is deleted, or the pane goes away (`stop()`). Closing a row doesn't
/// stop it: its play button still shows it playing, as before.
///
/// A long recording's place outlives all of that: it is saved whenever
/// playback pauses or the clip is unloaded, quitting included, and the next
/// load starts from it (`PlaybackMemory`).
@Observable
@MainActor
final class HistoryAudioPlayer {
    static let shared = HistoryAudioPlayer()

    /// What is loaded: the row, and which of its files — "Play Original"
    /// loads the kept original under the row's own id.
    struct Source: Equatable {
        let id: UUID
        let url: URL
        /// The kept original, whose times aren't the row's: it has no
        /// remembered place, and always plays from the start.
        var isOriginal = false
    }

    private(set) var source: Source?
    private(set) var isPlaying = false
    /// Seconds into `source`. Read only by the player strip: the rows watch
    /// `currentID` and `isPlaying`, so a tick redraws one strip, not the list.
    private(set) var position: Double = 0
    /// The file's length once read; until then the row's stored duration.
    private(set) var duration: Double = 0
    private(set) var rate: Double

    /// The recording loaded — playing, paused or finished — or nil.
    var currentID: UUID? { source?.id }

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var scrubbing = false
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var queuedSeek: (seconds: Double, exact: Bool)?
    /// Bumped on every load and teardown, so a late callback from a replaced
    /// clip is dropped.
    @ObservationIgnored private var generation = 0

    private init() {
        rate = HistoryPlayback.rate(
            stored: UserDefaults.standard.object(forKey: HistoryPlayback.rateDefaultsKey) as? Double
        )
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rememberPlace() }
        }
    }

    /// Where `entry` was left, for a row that isn't loaded; nil when it plays
    /// from the start.
    func savedPlace(for entry: RecordingHistoryEntry) -> Double? {
        savedPlace(id: entry.id, duration: entry.durationSeconds)
    }

    private func savedPlace(id: UUID, duration: Double) -> Double? {
        guard HistoryPlayback.remembersPlace(duration: duration) else { return nil }
        return PlaybackMemory.resumePosition(for: id, duration: duration)
    }

    /// The row's play button and Space: pauses or resumes the row when it is
    /// the one loaded (whichever of its files), otherwise plays `url` from
    /// where it was left.
    func toggle(url: URL, id: UUID, expectedDuration: Double) {
        if currentID == id {
            togglePlayPause()
        } else {
            play(Source(id: id, url: url), expectedDuration: expectedDuration)
        }
    }

    /// Plays `source`, replacing whatever is loaded: a row's own recording from
    /// where it was left, its kept original (which `toggle` would pause) from
    /// the start.
    func play(_ source: Source, expectedDuration: Double) {
        load(source, expectedDuration: expectedDuration)
        guard player != nil else { return }
        if source.isOriginal { seek(to: 0, exact: true) }
        startPlayback()
    }

    /// Loads `source` paused where it was left, unless it is already loaded — the
    /// strip of a row that isn't loaded calls this before a seek or a skip.
    func cue(_ source: Source, expectedDuration: Double) {
        load(source, expectedDuration: expectedDuration)
    }

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    /// Plays on from where it is; from the start when it had finished.
    private func resume() {
        guard player != nil else { return }
        if HistoryPlayback.isAtEnd(position: position, duration: duration) {
            seek(to: 0, exact: true)
        }
        startPlayback()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        rememberPlace()
    }

    func stop() {
        rememberPlace()
        teardown()
        source = nil
        isPlaying = false
        position = 0
        duration = 0
    }

    func skip(by delta: Double) {
        guard player != nil else { return }
        seek(to: HistoryPlayback.skipping(from: position, by: delta, duration: duration), exact: true)
    }

    /// A drag on the waveform: loose seeks while it moves, an exact one where
    /// it lets go. Ticks don't move the playhead under the pointer meanwhile.
    func beginScrub() {
        guard player != nil else { return }
        scrubbing = true
    }

    func scrub(to seconds: Double) {
        guard scrubbing else { return }
        seek(to: seconds, exact: false)
    }

    func endScrub(at seconds: Double) {
        scrubbing = false
        seek(to: seconds, exact: true)
    }

    /// Sets the speed for this clip and every later one, and remembers it.
    func setRate(_ value: Double) {
        let snapped = HistoryPlayback.rate(stored: value)
        UserDefaults.standard.set(snapped, forKey: HistoryPlayback.rateDefaultsKey)
        guard snapped != rate else { return }
        rate = snapped
        player?.defaultRate = Float(snapped)
        if isPlaying { player?.rate = Float(snapped) }
    }

    /// Saves how far the loaded recording has been heard, or forgets it at the
    /// end. Before the reset in `stop()`, while there is still a position.
    private func rememberPlace() {
        guard let source, !source.isOriginal, HistoryPlayback.remembersPlace(duration: duration) else { return }
        PlaybackMemory.record(position, for: source.id, duration: duration)
    }

    // MARK: - Loading

    private func load(_ new: Source, expectedDuration: Double) {
        if source == new, player != nil { return }
        stop()
        guard FileManager.default.fileExists(atPath: new.url.path) else {
            AppLog.audio.error("History playback failed to open \(new.url.lastPathComponent, privacy: .public)")
            return
        }
        generation += 1
        source = new
        duration = max(expectedDuration, 0)

        let asset = AVURLAsset(url: new.url)
        let item = AVPlayerItem(asset: asset)
        // Speech-tuned time stretch: the voice keeps its pitch at 3×.
        item.audioTimePitchAlgorithm = .timeDomain
        let player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
        player.defaultRate = Float(rate)
        self.player = player
        if !new.isOriginal, let place = savedPlace(id: new.id, duration: duration) {
            seek(to: place, exact: true)
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30),
            queue: .main
        ) { @Sendable [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { @Sendable [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        }

        let current = generation
        Task { [weak self] in
            guard let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0 else { return }
            guard let self, self.generation == current else { return }
            self.duration = seconds
            self.position = min(self.position, seconds)
        }
    }

    private func startPlayback() {
        guard let player else { return }
        player.defaultRate = Float(rate)
        player.play()
        isPlaying = true
    }

    private func tick(_ time: CMTime) {
        guard let player else { return }
        if player.currentItem?.status == .failed {
            AppLog.audio.error("History playback failed: \(String(describing: player.currentItem?.error), privacy: .public)")
            stop()
            return
        }
        if !scrubbing, !seeking, time.seconds.isFinite {
            position = HistoryPlayback.clamped(time.seconds, duration: duration)
        }
        // Stopped by something other than Pause (the output device went away).
        if isPlaying, !seeking, player.rate == 0 {
            isPlaying = false
            rememberPlace()
        }
    }

    private func finished() {
        isPlaying = false
        if duration > 0 { position = duration }
        rememberPlace()
    }

    private func seek(to seconds: Double, exact: Bool) {
        let target = HistoryPlayback.clamped(seconds, duration: duration)
        position = target
        guard let player else { return }
        if seeking {
            queuedSeek = (target, exact)
            return
        }
        seeking = true
        let tolerance = exact ? CMTime.zero : CMTime(value: 1, timescale: 4)
        let current = generation
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in self?.seekFinished(current) }
        }
    }

    private func seekFinished(_ current: Int) {
        guard current == generation else { return }
        seeking = false
        if let next = queuedSeek {
            queuedSeek = nil
            seek(to: next.seconds, exact: next.exact)
        }
    }

    private func teardown() {
        generation += 1
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        seeking = false
        queuedSeek = nil
        scrubbing = false
    }
}
