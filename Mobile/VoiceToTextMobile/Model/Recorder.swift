import AVFoundation
import CallKit
import Foundation
import Observation
import OSLog

nonisolated final class CaptureSink: @unchecked Sendable {
    private let lock = NSLock()
    private let writer: StreamingWAVWriter
    private let target = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: AudioConfig.targetSampleRate,
        channels: 1,
        interleaved: false
    )!
    private var converter: AVAudioConverter?
    private var converterInput: AVAudioFormat?
    private var currentLevel: Float = 0

    init(writer: StreamingWAVWriter) {
        self.writer = writer
    }

    var level: Float { lock.withLock { currentLevel } }
    var durationSeconds: Double { lock.withLock { writer.durationSeconds } }
    var didFail: Bool { lock.withLock { writer.didFail } }

    func process(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return }
        lock.lock()
        defer { lock.unlock() }

        if converter == nil || converterInput != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converterInput = buffer.format
        }
        guard let converter else { return }

        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }

        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, output.frameLength > 0, let channel = output.floatChannelData?[0] else { return }

        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        writer.append(samples)

        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        let rms = (sum / Float(samples.count)).squareRoot()
        let db = 20 * log10(max(rms, 1e-6))
        currentLevel = min(max((db + 55) / 45, 0), 1)
    }

    func finish() -> (url: URL, duration: Double)? {
        lock.lock()
        defer { lock.unlock() }
        let duration = writer.durationSeconds
        guard let url = writer.finalize() else { return nil }
        return (url, duration)
    }

    func discard() {
        lock.withLock { writer.discard() }
    }
}

enum RecorderError: LocalizedError {
    case microphoneDenied
    case noInput
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return "Voice to Text can't use the microphone. Allow it in Settings → Privacy & Security → Microphone."
        case .noInput:
            return "No microphone is available right now."
        case .failed(let reason):
            return reason
        }
    }
}

@Observable
final class Recorder {
    static let shared = Recorder()

    typealias Phase = RecordingPhase

    /// The "Resume after interruptions" switch in Settings, on by default.
    static let resumeAfterInterruptionsKey = "recording.resumeAfterInterruptions"
    /// The "Microphone" choice in Settings, a `MicrophonePreference`.
    static let microphoneKey = "recording.microphone"

    static var resumesAfterInterruptions: Bool {
        UserDefaults.standard.object(forKey: resumeAfterInterruptionsKey) as? Bool ?? true
    }

    static var microphonePreference: MicrophonePreference {
        UserDefaults.standard.string(forKey: microphoneKey).flatMap(MicrophonePreference.init(rawValue:)) ?? .automatic
    }

    private(set) var phase: Phase = .idle
    private(set) var elapsed: Double = 0
    private(set) var levels: [Float] = Array(repeating: 0, count: Recorder.levelCount)
    /// Moments marked in this take, in seconds into its audio, oldest first.
    /// Paused time is not in the file, so these line up with playback.
    private(set) var markers: [Double] = []
    /// The microphone recording now, and the ones that could.
    private(set) var input: MicrophoneInput?
    private(set) var inputs: [MicrophoneInput] = []
    static let levelCount = 28
    /// Marks closer together than this are one mark: a double tap, or taps
    /// while paused, when the clock stands still.
    static let markerSpacing: Double = 1

    var isActive: Bool { phase != .idle }

    private var engine: AVAudioEngine?
    private var sink: CaptureSink?
    private var recordingID: UUID?
    private var ticker: Timer?
    private var observers: [NSObjectProtocol] = []
    private var calls: CallWatch?
    /// The microphone picked on the recording screen, for this take only.
    private var chosenInputID: String?

    private init() {}

    func start() async throws {
        guard phase == .idle else { return }
        guard await AVAudioApplication.requestRecordPermission() else {
            throw RecorderError.microphoneDenied
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default, options: [.allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            throw RecorderError.failed(error.localizedDescription)
        }

        let id = UUID()
        let sink: CaptureSink
        do {
            try FileManager.default.createDirectory(at: Library.directory, withIntermediateDirectories: true)
            let writer = try StreamingWAVWriter(
                url: Library.newAudioURL(id: id),
                sampleRate: Int(AudioConfig.targetSampleRate)
            )
            sink = CaptureSink(writer: writer)
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw RecorderError.failed(error.localizedDescription)
        }

        self.sink = sink
        self.recordingID = id
        chosenInputID = nil
        let ports = availablePorts
        applyInputPreference(among: ports)
        do {
            try startEngine()
        } catch {
            sink.discard()
            self.sink = nil
            self.recordingID = nil
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }

        elapsed = 0
        levels = Array(repeating: 0, count: Self.levelCount)
        markers = []
        phase = .recording
        refreshInputs(among: ports)
        observe()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() -> (id: UUID, duration: Double, markers: [Double])? {
        guard phase != .idle, let sink, let id = recordingID else { return nil }
        let marked = markers
        teardown()
        guard let finished = sink.finish(), finished.duration >= 0.3 else {
            sink.discard()
            return nil
        }
        return (id, finished.duration, marked.filter { $0 <= finished.duration })
    }

    /// Stops capturing without ending the take. The session is released so
    /// other audio can play during the break; `resume()` takes it back.
    /// Pausing an interrupted take keeps it from carrying on by itself.
    func pause() {
        guard phase == .recording || phase.isInterrupted else { return }
        stopEngine()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if let sink { elapsed = sink.durationSeconds }
        phase = .paused
    }

    /// Picks the take up again after Pause or an interruption. If the
    /// microphone is still taken, the take stays stopped as `.interrupted`.
    func resume() {
        guard phase == .paused || phase.isInterrupted else { return }
        resumeCapture()
    }

    /// Marks this moment of the take. Returns the time marked, or nil when it
    /// falls on the previous mark.
    @discardableResult
    func mark() -> Double? {
        guard phase != .idle, let sink else { return nil }
        return addMarker(at: sink.durationSeconds)
    }

    /// Records from `id`, one of `inputs`, for the rest of this take. While
    /// stopped, the session is inactive, so the switch waits for the resume.
    func chooseInput(_ id: String) {
        guard phase != .idle, id != input?.id else { return }
        chosenInputID = id
        guard phase == .recording else {
            input = inputs.first { $0.id == id } ?? input
            return
        }
        let ports = availablePorts
        applyInputPreference(among: ports)
        refreshInputs(among: ports)
    }

    func cancel() {
        guard phase != .idle else { return }
        let sink = self.sink
        teardown()
        sink?.discard()
    }

    private func startEngine() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noInput }
        guard let sink else { throw RecorderError.noInput }
        input.installTap(onBus: 0, bufferSize: 4_096, format: format) { buffer, _ in
            sink.process(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw RecorderError.failed(error.localizedDescription)
        }
        self.engine = engine
    }

    private func stopEngine() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    /// Starts capturing again. Coming back from an interruption marks the
    /// gap: the audio there is missing and the clock skipped it.
    private func resumeCapture() {
        guard phase != .idle else { return }
        let gap = phase.isInterrupted ? sink?.durationSeconds : nil
        stopEngine()
        // The inputs are read once the session is active again. If activating
        // it fails, they are read afterwards, for the menu.
        var ports: [AVAudioSessionPortDescription]?
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            let active = availablePorts
            ports = active
            applyInputPreference(among: active)
            try startEngine()
            phase = .recording
            if let gap { addMarker(at: gap) }
        } catch {
            AppLog.audio.error("Recording couldn't resume: \(String(describing: error), privacy: .public)")
            phase = InterruptionPolicy.afterFailedResume(phase, hasActiveCall: calls?.hasActiveCall ?? false)
        }
        refreshInputs(among: ports ?? availablePorts)
    }

    @discardableResult
    private func addMarker(at seconds: Double) -> Double? {
        if let last = markers.last, seconds - last < Self.markerSpacing { return nil }
        markers.append(seconds)
        return seconds
    }

    private func interruption(_ event: InterruptionPolicy.Event) {
        switch InterruptionPolicy.decide(event, phase: phase, resumesAutomatically: Self.resumesAfterInterruptions) {
        case .ignore:
            break
        case .interrupt(let cause, let awaitingEnd):
            stopEngine()
            if let sink { elapsed = sink.durationSeconds }
            phase = .interrupted(cause, awaitingEnd: awaitingEnd)
        case .resume:
            if case .interrupted(let cause, _) = phase { phase = .interrupted(cause, awaitingEnd: false) }
            resumeCapture()
        }
    }

    /// The inputs iOS offers now. Each read is a round trip to the audio
    /// server, so an event reads them once and hands them to both
    /// `applyInputPreference` and `refreshInputs`.
    private var availablePorts: [AVAudioSessionPortDescription] {
        AVAudioSession.sharedInstance().availableInputs ?? []
    }

    /// Asks iOS for the microphone that Settings, or a pick made during this
    /// take, calls for. Nil hands the choice back to iOS.
    private func applyInputPreference(among ports: [AVAudioSessionPortDescription]) {
        let session = AVAudioSession.sharedInstance()
        let wanted = MicrophoneRouting.preferredInput(
            for: Self.microphonePreference,
            chosen: chosenInputID,
            among: ports.map(Self.microphoneInput)
        )
        let port = wanted.flatMap { wanted in ports.first { $0.uid == wanted.id } }
        guard session.preferredInput?.uid != port?.uid else { return }
        do {
            try session.setPreferredInput(port)
        } catch {
            AppLog.audio.error("Couldn't switch microphone: \(String(describing: error), privacy: .public)")
        }
    }

    private func refreshInputs(among ports: [AVAudioSessionPortDescription]) {
        let available = ports.map(Self.microphoneInput)
        if let live = AVAudioSession.sharedInstance().currentRoute.inputs.first.map(Self.microphoneInput) {
            input = live
        } else if let input, !available.contains(where: { $0.id == input.id }) {
            self.input = nil
        }
        inputs = MicrophoneRouting.menu(current: input, available: available)
    }

    nonisolated private static func microphoneInput(_ port: AVAudioSessionPortDescription) -> MicrophoneInput {
        let kind: MicrophoneInput.Kind
        switch port.portType {
        case .builtInMic: kind = .builtInMic
        case .bluetoothHFP: kind = .bluetoothHFP
        case .bluetoothLE: kind = .bluetoothLE
        case .headsetMic: kind = .headsetMic
        case .usbAudio: kind = .usbAudio
        case .carAudio: kind = .carAudio
        case .lineIn: kind = .lineIn
        default: kind = .other
        }
        return MicrophoneInput(id: port.uid, kind: kind, portName: port.portName)
    }

    private func teardown() {
        ticker?.invalidate()
        ticker = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        calls = nil
        stopEngine()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        sink = nil
        recordingID = nil
        markers = []
        chosenInputID = nil
        input = nil
        inputs = []
        phase = .idle
    }

    private func tick() {
        guard let sink else { return }
        let seconds = sink.durationSeconds
        if phase != .recording, seconds == elapsed, levels.allSatisfy({ $0 == 0 }) { return }
        elapsed = seconds
        levels.removeFirst()
        levels.append(phase == .recording ? sink.level : 0)
    }

    private func observe() {
        calls = CallWatch { [weak self] in
            guard let self, let calls = self.calls else { return }
            let refined = InterruptionPolicy.refined(self.phase, hasActiveCall: calls.hasActiveCall)
            if refined != self.phase { self.phase = refined }
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { @Sendable [weak self] note in
            let info = note.userInfo
            let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = AVAudioSession.InterruptionOptions(rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            let reason = info?[AVAudioSessionInterruptionReasonKey] as? UInt
            MainActor.assumeIsolated {
                guard let self, let type else { return }
                switch type {
                case .began:
                    let cause = InterruptionPolicy.cause(hasActiveCall: self.calls?.hasActiveCall ?? false, reason: reason)
                    self.interruption(.began(cause))
                case .ended:
                    self.interruption(.ended(shouldResume: options.contains(.shouldResume)))
                @unknown default:
                    break
                }
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { @Sendable [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            MainActor.assumeIsolated {
                guard let self, self.phase != .idle else { return }
                let ports = self.availablePorts
                if reason == .newDeviceAvailable, self.phase == .recording { self.applyInputPreference(among: ports) }
                self.refreshInputs(among: ports)
            }
        })
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let changed = note.object as AnyObject?
            Task { @MainActor in
                guard let self, self.phase == .recording, changed === self.engine else { return }
                self.resumeCapture()
            }
        })
    }

}

/// Tells whether a phone or FaceTime call is under way, so an interruption
/// can say it's a call.
private final class CallWatch: NSObject, CXCallObserverDelegate {
    private let observer = CXCallObserver()
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init()
        observer.setDelegate(self, queue: .main)
    }

    var hasActiveCall: Bool {
        observer.calls.contains { !$0.hasEnded }
    }

    nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        MainActor.assumeIsolated { onChange() }
    }
}
