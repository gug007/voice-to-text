import SwiftUI

/// The open row's player: −15 · play/pause · +15, the elapsed clock, a
/// waveform to click or drag, the time left at this speed, and the speed.
///
/// There is one player (`HistoryAudioPlayer`). The strip of the row it has
/// loaded follows it; any other row's strip rests where its recording was left
/// (the start, unless it is a long one), and loads that recording the moment
/// one of its controls is used — replacing whatever was loaded, as the row's
/// play button always has.
struct HistoryPlayerStrip: View {
    let entry: RecordingHistoryEntry
    /// The row's recording (not a kept original).
    let audioURL: URL
    /// Puts History's keys on this row, so Space pauses what was just clicked.
    var onInteract: () -> Void = {}

    @Environment(\.increaseContrast) private var increaseContrast
    @State private var peaks: [Float]?

    private var player: HistoryAudioPlayer { .shared }

    private var isLoaded: Bool { player.currentID == entry.id }

    /// What the strip shows: the file loaded for this row — "Play Original"
    /// loads the kept original — else the row's recording.
    private var shownURL: URL { isLoaded ? (player.source?.url ?? audioURL) : audioURL }

    private var faintInk: Color { Palette.inkFaint(increaseContrast: increaseContrast) }

    var body: some View {
        // `position` is read only by the clocks and the scrubber's progress
        // below, so a 30 Hz tick redraws those, not the whole strip.
        let isLoaded = isLoaded
        let duration = isLoaded && player.duration > 0 ? player.duration : entry.durationSeconds
        let isPlaying = isLoaded && player.isPlaying
        let rate = player.rate
        let savedPlace = isLoaded ? nil : player.savedPlace(for: entry)
        let restingPlace: Double? = isLoaded ? nil : savedPlace ?? 0
        ConcentricRectangle(inset: Space.s3) { shape in
            HStack(spacing: Space.s2) {
                HStack(spacing: 0) {
                    IconButton("gobackward.15", label: "Back 15 seconds") {
                        skip(by: -HistoryPlayback.skipInterval)
                    }
                    IconButton(
                        isPlaying ? "pause.fill" : "play.fill",
                        label: isPlaying ? "Pause" : savedPlace.map(HistoryPlayback.resumeLabel) ?? "Play",
                        tint: Palette.ink,
                        action: playPause
                    )
                    IconButton("goforward.15", label: "Forward 15 seconds") {
                        skip(by: HistoryPlayback.skipInterval)
                    }
                }

                PlaybackClock(reading: .elapsed, restingPlace: restingPlace, duration: duration, rate: rate, color: faintInk)

                HistoryWaveformScrubber(
                    peaks: peaks,
                    restingPlace: restingPlace,
                    duration: duration,
                    unplayed: faintInk.opacity(increaseContrast ? 0.6 : 0.45),
                    onScrub: scrub,
                    onSkip: skip(by:)
                )
                .frame(maxWidth: .infinity)

                PlaybackClock(reading: .remaining, restingPlace: restingPlace, duration: duration, rate: rate, color: faintInk)

                speedMenu(rate: rate)
            }
            .padding(.horizontal, Space.s2)
            .padding(.vertical, Space.s1)
            .background(shape.fill(Palette.wellFill))
        }
        .task(id: shownURL) { await loadPeaks(for: shownURL) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Player")
    }

    /// 0.75× – 3×, one setting for every recording. Ink while it isn't 1×, so
    /// a sped-up row says so before it is heard.
    private func speedMenu(rate: Double) -> some View {
        Menu {
            Picker("Playback Speed", selection: Binding(get: { rate }, set: { player.setRate($0) })) {
                ForEach(HistoryPlayback.rates, id: \.self) { option in
                    Text(HistoryPlayback.rateLabel(option)).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Text(HistoryPlayback.rateLabel(rate))
                .typo(.captionMedium)
                .monospacedDigit()
                .padding(.horizontal, Space.s2)
        }
        .menuStyle(.button)
        .buttonStyle(IconButtonStyle(tint: rate == HistoryPlayback.defaultRate ? nil : Palette.ink))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Playback speed, for every recording")
        .accessibilityLabel("Playback speed")
        .accessibilityValue(HistoryPlayback.rateLabel(rate))
    }

    // MARK: - Actions

    private func playPause() {
        onInteract()
        if isLoaded {
            player.togglePlayPause()
        } else {
            player.play(.init(id: entry.id, url: audioURL), expectedDuration: entry.durationSeconds)
        }
    }

    private func skip(by delta: Double) {
        onInteract()
        cue()
        player.skip(by: delta)
    }

    private func scrub(_ phase: HistoryWaveformScrubber.Phase, to seconds: Double) {
        switch phase {
        case .began:
            onInteract()
            cue()
            player.beginScrub()
            player.scrub(to: seconds)
        case .moved:
            player.scrub(to: seconds)
        case .ended:
            player.endScrub(at: seconds)
        }
    }

    /// Loads this row's recording, paused, when another one (or none) is.
    private func cue() {
        guard !isLoaded else { return }
        player.cue(.init(id: entry.id, url: audioURL), expectedDuration: entry.durationSeconds)
    }

    private func loadPeaks(for url: URL) async {
        if let cached = HistoryWaveformStore.cached(url) {
            peaks = cached
            return
        }
        peaks = nil
        let loaded = await HistoryWaveformStore.peaks(for: url)
        guard !Task.isCancelled else { return }
        peaks = loaded
    }
}

// MARK: - Clocks

/// Seconds into the strip's recording: `restingPlace` on a strip that isn't
/// loaded, else (nil) the player's own. Read only by the small views below,
/// which are all a tick redraws.
@MainActor
private func stripPosition(restingPlace: Double?) -> Double {
    restingPlace ?? HistoryAudioPlayer.shared.position
}

/// The elapsed clock or the time left at this speed. Keeps the width of its
/// widest reading, so the waveform beside it holds still as the digits change.
private struct PlaybackClock: View {
    enum Reading { case elapsed, remaining }

    let reading: Reading
    let restingPlace: Double?
    let duration: Double
    let rate: Double
    let color: Color

    var body: some View {
        let position = stripPosition(restingPlace: restingPlace)
        ZStack(alignment: reading == .elapsed ? .trailing : .leading) {
            Text(widest).hidden()
            Text(text(position))
        }
        .typo(.mono)
        .foregroundStyle(color)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading == .elapsed ? "Elapsed" : "Time left at this speed")
        .accessibilityValue(HistoryPlayback.clock(seconds(position)))
    }

    private var widest: String {
        switch reading {
        case .elapsed: HistoryPlayback.clockTemplate(duration)
        case .remaining: "\u{2212}" + HistoryPlayback.clockTemplate(duration / min(rate, 1))
        }
    }

    private func text(_ position: Double) -> String {
        switch reading {
        case .elapsed: HistoryPlayback.clock(position)
        case .remaining: HistoryPlayback.remainingLabel(position: position, duration: duration, rate: rate)
        }
    }

    private func seconds(_ position: Double) -> Double {
        switch reading {
        case .elapsed: position
        case .remaining: HistoryPlayback.remaining(position: position, duration: duration, rate: rate)
        }
    }
}

// MARK: - Waveform scrubber

/// The recording's loudness as bars, ink up to the playhead and faint after
/// it. A click seeks; a drag scrubs. To VoiceOver it is one adjustable
/// element whose value is the time, stepping by the skip interval.
struct HistoryWaveformScrubber: View {
    enum Phase { case began, moved, ended }

    let peaks: [Float]?
    /// Where a strip that isn't loaded rests; nil while it is. The playhead is
    /// drawn on a loaded strip, and on one resting part way through.
    let restingPlace: Double?
    let duration: Double
    let unplayed: Color
    let onScrub: (Phase, Double) -> Void
    let onSkip: (Double) -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            WaveformBars(peaks: peaks, color: unplayed)
                .overlay(alignment: .leading) {
                    WaveformProgress(peaks: peaks, restingPlace: restingPlace, duration: duration, width: width)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let seconds = HistoryPlayback.time(atX: value.location.x, width: width, duration: duration)
                            if isDragging {
                                onScrub(.moved, seconds)
                            } else {
                                isDragging = true
                                onScrub(.began, seconds)
                            }
                        }
                        .onEnded { value in
                            isDragging = false
                            onScrub(.ended, HistoryPlayback.time(atX: value.location.x, width: width, duration: duration))
                        }
                )
        }
        .frame(height: FormMetrics.iconButton)
        .help("Click or drag to play from there")
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .modifier(PositionValue(restingPlace: restingPlace, duration: duration))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSkip(HistoryPlayback.skipInterval)
            case .decrement: onSkip(-HistoryPlayback.skipInterval)
            @unknown default: break
            }
        }
    }
}

/// "0:42 of 12:50" on the scrubber's one accessibility element; a modifier, so
/// a tick re-reads only this and not the bars under it.
private struct PositionValue: ViewModifier {
    let restingPlace: Double?
    let duration: Double

    func body(content: Content) -> some View {
        let position = stripPosition(restingPlace: restingPlace)
        content.accessibilityValue("\(HistoryPlayback.clock(position)) of \(HistoryPlayback.clock(duration))")
    }
}

/// The played part: an ink copy of the bars masked to the progress, and the
/// playhead moved along by an offset. Neither set of bars is redrawn.
private struct WaveformProgress: View {
    let peaks: [Float]?
    let restingPlace: Double?
    let duration: Double
    let width: CGFloat

    private static let playheadWidth: CGFloat = 2

    var body: some View {
        let progress = HistoryPlayback.progress(position: stripPosition(restingPlace: restingPlace), duration: duration)
        ZStack(alignment: .leading) {
            WaveformBars(peaks: peaks, color: Palette.ink)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: width * progress)
                }
            if restingPlace != 0 {
                RoundedRectangle(cornerRadius: Self.playheadWidth / 2)
                    .fill(Palette.ink)
                    .frame(width: Self.playheadWidth)
                    .offset(x: min(max(width * progress - Self.playheadWidth / 2, 0), width - Self.playheadWidth))
            }
        }
    }
}

/// One rounded bar per level, centred vertically, spread edge to edge, in one
/// colour. Its only inputs are the peaks and the colour, so the playhead
/// moving never redraws it.
private struct WaveformBars: View {
    let peaks: [Float]?
    let color: Color

    private static let barWidth: CGFloat = 2
    private static let barSpacing: CGFloat = 2

    var body: some View {
        Canvas { context, size in
            let count = WaveformLevels.barCount(width: size.width, barWidth: Self.barWidth, spacing: Self.barSpacing)
            context.fill(Self.path(WaveformLevels.bars(peaks, count: count), size: size), with: .color(color))
        }
    }

    private static func path(_ levels: [Float], size: CGSize) -> Path {
        var path = Path()
        let step = levels.count > 1 ? (size.width - barWidth) / CGFloat(levels.count - 1) : 0
        for (index, level) in levels.enumerated() {
            let height = max(barWidth, CGFloat(level) * size.height)
            let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: barWidth, height: height)
            path.addRoundedRect(in: rect, cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
        }
        return path
    }
}
