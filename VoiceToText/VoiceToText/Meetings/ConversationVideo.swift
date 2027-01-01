import CoreGraphics
import Foundation

/// The Conversations pane's "Audio Only / Screen + Audio" choice, and the menu
/// bar's "Record Screen Video". Off by default: a conversation records only
/// audio until the user asks for more. Read once, as a recording starts; a
/// change applies from the next one.
nonisolated enum ConversationVideoSetting {
    static let defaultsKey = "conversation.recordVideo"
    static let defaultValue = false

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? defaultValue
    }

    static func set(_ isOn: Bool) {
        UserDefaults.standard.set(isOn, forKey: defaultsKey)
    }
}

/// What a conversation is recording. One value for every place that says so —
/// the pane, the floating card, the menu bar, the status chip — so none of them
/// can claim something another doesn't.
nonisolated enum ConversationCapture: Equatable, Sendable {
    case audioOnly
    case screenAndAudio
    /// Screen video was asked for and isn't being recorded: it couldn't start,
    /// stopped partway, or has no picture yet. The audio carries on. The reason is a lowercase
    /// clause ("your Mac is low on disk space").
    case screenFailed(reason: String)

    /// What the next recording is set to capture.
    static var upcoming: ConversationCapture {
        ConversationVideoSetting.isOn ? .screenAndAudio : .audioOnly
    }

    var recordsScreen: Bool { self == .screenAndAudio }

    /// The choice as a label: "Audio Only" or "Screen + Audio".
    var title: String { recordsScreen ? "Screen + Audio" : "Audio Only" }

    /// The same within a sentence: "Recording audio only".
    var phrase: String { recordsScreen ? "screen + audio" : "audio only" }

    var symbolName: String {
        switch self {
        case .audioOnly: return "mic.fill"
        case .screenAndAudio: return "display"
        case .screenFailed: return "exclamationmark.triangle.fill"
        }
    }

    /// Said while the recording goes on without the video it was meant to have.
    var warning: String? {
        guard case .screenFailed(let reason) = self else { return nil }
        return "Screen video isn't recording: \(reason). The audio still is."
    }

    /// The failed video in two words, as `MicrophoneLoss.title` puts a lost
    /// microphone, for where `warning` has no room. Nil when nothing failed.
    var failureTitle: String? { warning == nil ? nil : "No video" }
}

/// What a saved conversation's confirmation adds about its screen video.
nonisolated enum ScreenVideoOutcome: Equatable, Sendable {
    /// Audio only: nothing was asked for, nothing is said.
    case notRequested
    case saved
    /// Saved, but it ends before the conversation does.
    case cutShort(reason: String)
    /// Asked for, and there is none.
    case missing(reason: String?)

    init(capture: ConversationCapture, hasVideo: Bool) {
        switch capture {
        case .audioOnly: self = .notRequested
        case .screenAndAudio: self = hasVideo ? .saved : .missing(reason: nil)
        case .screenFailed(let reason): self = hasVideo ? .cutShort(reason: reason) : .missing(reason: reason)
        }
    }

    /// A sentence to follow the confirmation, or nil.
    var note: String? {
        switch self {
        case .notRequested: return nil
        case .saved: return "Screen video included."
        case .cutShort(let reason): return "Its screen video ends early: \(reason)."
        case .missing(let reason?): return "There is no screen video: \(reason)."
        case .missing(nil): return "Its screen video couldn't be saved."
        }
    }
}

/// Why screen video couldn't start or had to stop. The descriptions are
/// clauses, for `ConversationCapture.screenFailed`.
nonisolated enum ScreenVideoError: LocalizedError, Equatable {
    case lowDiskSpace
    case writeFailed(String?)
    /// macOS ended the capture: the display was unplugged, or the user stopped
    /// it from the menu bar's screen-recording control.
    case captureStopped
    /// The capture never started.
    case captureUnavailable
    /// One window was to be recorded, and none is chosen: macOS hands one out
    /// only while the app runs.
    case noWindowChosen
    /// The chosen window was closed, before the recording or during it.
    case windowClosed
    /// The chosen window has been minimized or hidden from the start, so there
    /// is no picture of it. Filming goes on, and has one once it is back.
    case windowHidden

    var errorDescription: String? {
        switch self {
        case .lowDiskSpace: return "your Mac is low on disk space"
        case .writeFailed: return "the video couldn't be written to disk"
        case .captureStopped: return "macOS stopped the screen capture"
        case .captureUnavailable: return "macOS couldn't start the screen capture"
        case .noWindowChosen: return "no window has been chosen since VoiceToText opened"
        case .windowClosed: return "the window you chose was closed"
        case .windowHidden: return "the window you chose is minimized or hidden"
        }
    }

    /// Any error as the clause `ConversationCapture.screenFailed` carries.
    static func reason(for error: Error) -> String {
        (error as? ScreenVideoError)?.errorDescription ?? ScreenVideoError.writeFailed(nil).errorDescription ?? ""
    }
}

/// How screen video is encoded: sharp enough to read a shared document, small
/// enough (about 1 GB an hour) to leave on for a whole meeting.
nonisolated struct ScreenVideoFormat: Equatable, Sendable {
    let width: Int
    let height: Int

    /// Plenty for slides, scrolling and faces, at half the encoding work of 60.
    static let framesPerSecond: Int32 = 24
    /// The longest side of a display recorded at its full point size; larger
    /// ones are scaled down to it.
    static let longSideCeiling: CGFloat = 2560
    /// A Retina laptop is recorded at least this sharp: its point size (1512)
    /// would blur small text when played back on a bigger screen.
    static let longSideFloor: CGFloat = 1920

    /// The least either side is. A window can be a sliver, which the encoder
    /// doesn't take; it gets room around it instead.
    static let sideFloor = 128

    /// Bits per pixel per frame. Low because a screen barely changes between
    /// frames; the encoder spends it on the ones that do.
    private static let bitsPerPixel = 0.03

    /// The size to record a display or window of `pointSize` at, `scale` pixels
    /// to a point: its own shape, never upscaled past `sideFloor`, both sides
    /// even (H.264 codes 2 × 2 blocks of colour).
    init(pointSize: CGSize, scale: CGFloat) {
        let pixelLongSide = max(pointSize.width, pointSize.height) * max(scale, 1)
        let pointLongSide = max(pointSize.width, pointSize.height)
        guard pointLongSide > 0 else {
            width = 1920
            height = 1080
            return
        }
        let target = min(pixelLongSide, max(Self.longSideFloor, pointLongSide), Self.longSideCeiling)
        let factor = target / pointLongSide
        width = Self.even(pointSize.width * factor)
        height = Self.even(pointSize.height * factor)
    }

    var averageBitRate: Int {
        Int(Double(width * height) * Double(Self.framesPerSecond) * Self.bitsPerPixel)
    }

    private static func even(_ value: CGFloat) -> Int {
        max(sideFloor, Int((value / 2).rounded()) * 2)
    }
}

/// Keeps screen video from costing the conversation its audio: an hour of it is
/// ten hours of WAV, so it gives up its space long before the disk is full.
nonisolated enum ScreenVideoSpace {
    /// Below this a recording starts without its video.
    static let startFloorBytes: Int64 = 3_000_000_000
    /// Below this a video already recording is closed, and the audio goes on.
    static let runFloorBytes: Int64 = 1_000_000_000

    /// What is free on the volume holding `url`, or nil when it can't be told —
    /// which stops nothing.
    static func freeBytes(at url: URL) -> Int64? {
        // A fresh URL: resource values are cached on the instance.
        let folder = URL(fileURLWithPath: url.deletingLastPathComponent().path, isDirectory: true)
        return (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }
}
