import Foundation
import OSLog

nonisolated enum AppLog {
    /// Also what "Report a Problem…" reads the app's own log lines by.
    static let subsystem = "voice-to-text-ai.VoiceToText"

    static let app = Logger(subsystem: subsystem, category: "App")
    static let dictation = Logger(subsystem: subsystem, category: "Dictation")
    static let engine = Logger(subsystem: subsystem, category: "Engine")
    static let hud = Logger(subsystem: subsystem, category: "HUD")
    static let audio = Logger(subsystem: subsystem, category: "Audio")
    static let history = Logger(subsystem: subsystem, category: "History")
    static let remote = Logger(subsystem: subsystem, category: "Remote")
}
