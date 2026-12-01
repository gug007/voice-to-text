import CoreAudio
import Darwin
import Foundation

/// Which processes are capturing from a microphone right now, among the ones
/// the caller cares about — for the call prompt, call apps' processes. Read
/// from the HAL's process objects (macOS 14+), which say per process whether
/// it is running input; no microphone access is needed to ask.
///
/// Polled every `interval`, and only between `start` and `stop` — which is
/// only while the call prompt's setting is on. Listeners were the first
/// choice and do not work here. On macOS 27.2, listeners on a process
/// object's `kAudioProcessPropertyIsRunningOutput` and `…IsRunning` stayed
/// silent while that process started and stopped playing, though reading
/// the same properties showed them change; `…IsRunningInput` is the same
/// kind of property, and nothing suggests it notifies where its siblings
/// don't. The process list's own listener does fire, but a process joins the
/// list when it first talks to the HAL, not when it opens the microphone.
/// The device-level `kAudioDevicePropertyDeviceIsRunningSomewhere` fires
/// too, but only when a device's first client starts and its last one stops
/// — so a call joining a microphone something else already holds (a second
/// call app, a microphone utility, our own conversation recording) would
/// never be seen, and nor would a call still going when that recording ends.
///
/// A tick is cheap by construction: one read of the process list, then one
/// read of "is running input" per process `isRelevant` kept — a handful,
/// since only call apps' processes pass. Who a process is gets read once,
/// when it first appears. VoiceToText's own process is never read at all:
/// our own takes are nobody's call, and a tick must not add HAL traffic to
/// the start of one (see `InputDeviceMonitor` for why that matters).
///
/// Everything below runs on `queue`; that confinement is what the
/// `@unchecked Sendable` stands for.
nonisolated final class MicrophoneClientWatcher: @unchecked Sendable {
    /// One process capturing from a microphone.
    struct Client: Equatable, Sendable {
        let pid: pid_t
        /// The process's own bundle ID — for a browser or an Electron app,
        /// one of its helpers'.
        let bundleID: String?
        /// The app the executable ships inside, or nil outside any app (see
        /// `CallApp.hostAppPath(forExecutable:)`).
        let hostBundleID: String?
    }

    private let queue = DispatchQueue(label: "MicrophoneClientWatcher", qos: .utility)
    /// How long a call can be on the microphone before the prompt hears of
    /// it, at most.
    private static let interval: DispatchTimeInterval = .seconds(2)
    /// Lets the system fold the tick into other wake-ups.
    private static let leeway: DispatchTimeInterval = .milliseconds(500)

    private var timer: DispatchSourceTimer?
    private var isRelevant: (@Sendable (Client) -> Bool)?
    private var onChange: (@Sendable ([Client]) -> Void)?
    /// The process objects `isRelevant` kept, and who each one is.
    private var watched: [AudioObjectID: Client] = [:]
    /// Every other process object seen, ours included: never read again.
    private var ignored: Set<AudioObjectID> = []
    private var lastReported: [Client]?
    private let ownPID = getpid()

    /// Polls until `stop()`. `onChange` hears the first snapshot, then each
    /// one that differs from the last, on `queue`.
    func start(
        keeping isRelevant: @escaping @Sendable (Client) -> Bool,
        onChange: @escaping @Sendable ([Client]) -> Void
    ) {
        queue.async {
            guard self.timer == nil else { return }
            self.isRelevant = isRelevant
            self.onChange = onChange
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: Self.interval, leeway: Self.leeway)
            // Strong on purpose: `stop()` cancels the timer, which releases
            // the handler, and this object lives as long as the controller.
            timer.setEventHandler { self.poll() }
            self.timer = timer
            timer.resume()
        }
    }

    func stop() {
        queue.async {
            self.timer?.cancel()
            self.timer = nil
            self.isRelevant = nil
            self.onChange = nil
            self.watched = [:]
            self.ignored = []
            self.lastReported = nil
        }
    }

    private func poll() {
        // Re-checked so a tick already queued when `stop()` ran reads nothing.
        guard let onChange else { return }
        followProcessList()
        let capturing = watched
            .filter { object, _ in Self.isRunningInput(object) }
            .map(\.value)
            .sorted { $0.pid < $1.pid }
        guard capturing != lastReported else { return }
        lastReported = capturing
        onChange(capturing)
    }

    /// Learns who the processes that joined the HAL since the last tick are,
    /// and forgets the ones that left.
    private func followProcessList() {
        guard let isRelevant else { return }
        let current = Set(InputDeviceCatalog.systemObjectList(kAudioHardwarePropertyProcessObjectList))
        watched = watched.filter { current.contains($0.key) }
        ignored.formIntersection(current)

        for object in current where watched[object] == nil && !ignored.contains(object) {
            // A process exiting between the list read and this one: skipped,
            // and gone from the list by the next tick.
            guard let pid = InputDeviceCatalog.scalar(object, kAudioProcessPropertyPID, as: pid_t.self) else { continue }
            guard pid != ownPID else {
                ignored.insert(object)
                continue
            }
            let bundleID = InputDeviceCatalog.stringProperty(object, kAudioProcessPropertyBundleID)
            let client = Client(
                pid: pid,
                bundleID: bundleID?.isEmpty == false ? bundleID : nil,
                hostBundleID: Self.hostBundleID(pid: pid)
            )
            if isRelevant(client) {
                watched[object] = client
            } else {
                ignored.insert(object)
            }
        }
    }

    private static func isRunningInput(_ object: AudioObjectID) -> Bool {
        InputDeviceCatalog.scalar(object, kAudioProcessPropertyIsRunningInput, as: UInt32.self).map { $0 != 0 } ?? false
    }

    /// The bundle ID of the app `pid`'s executable lives in. Read from the
    /// bundle's Info.plist directly rather than through `Bundle`, which would
    /// keep every helper's bundle cached for the life of the app.
    private static func hostBundleID(pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE, which Swift does not import.
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
              let app = CallApp.hostAppPath(forExecutable: String(cString: path)),
              let info = CFBundleCopyInfoDictionaryInDirectory(URL(fileURLWithPath: app) as CFURL) as? [String: Any]
        else { return nil }
        return info[kCFBundleIdentifierKey as String] as? String
    }
}
