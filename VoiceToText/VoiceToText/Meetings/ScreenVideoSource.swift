import CoreGraphics
import Foundation

/// What Screen + Audio films, as chosen on the Conversations card.
///
/// Foundation-only and pure, with the rules for turning the choice into a
/// picture; `Tests/ScreenVideoSourceHarness.swift` covers it.
nonisolated enum ScreenVideoChoice: Equatable, Sendable {
    /// The display the conversation is started on. The default.
    case whereYouStart
    /// One display, by the UUID it keeps across reconnects and relaunches. Its
    /// name is kept to speak of it while it isn't connected.
    case display(uuid: String, name: String)
    /// One window. Which one can't be kept: macOS hands out a window for as
    /// long as the app runs, so after a relaunch it has to be chosen again.
    case window

    static let defaultsKey = "conversation.videoSource"
    static let displayNameKey = "conversation.videoDisplayName"
    private static let windowValue = "window"
    private static let displayPrefix = "display:"

    static func stored(in defaults: UserDefaults) -> ScreenVideoChoice {
        guard let value = defaults.string(forKey: defaultsKey) else { return .whereYouStart }
        if value == windowValue { return .window }
        guard value.hasPrefix(displayPrefix), value.count > displayPrefix.count else { return .whereYouStart }
        return .display(
            uuid: String(value.dropFirst(displayPrefix.count)),
            name: defaults.string(forKey: displayNameKey) ?? "The display you chose"
        )
    }

    func store(in defaults: UserDefaults) {
        switch self {
        case .whereYouStart:
            defaults.removeObject(forKey: Self.defaultsKey)
            defaults.removeObject(forKey: Self.displayNameKey)
        case .display(let uuid, let name):
            defaults.set(Self.displayPrefix + uuid, forKey: Self.defaultsKey)
            defaults.set(name, forKey: Self.displayNameKey)
        case .window:
            defaults.set(Self.windowValue, forKey: Self.defaultsKey)
            defaults.removeObject(forKey: Self.displayNameKey)
        }
    }
}

/// A display that is connected now.
nonisolated struct ConnectedDisplay: Equatable, Sendable, Identifiable {
    let id: CGDirectDisplayID
    let uuid: String
    let name: String
}

/// The window behind `ScreenVideoChoice.window`.
nonisolated enum ScreenVideoWindow: Equatable, Sendable {
    /// None chosen since the app opened.
    case none
    case open(name: String)
    /// Chosen, and closed since.
    case closed
}

nonisolated struct ScreenVideoSource: Equatable, Sendable {
    let choice: ScreenVideoChoice
    let displays: [ConnectedDisplay]
    let window: ScreenVideoWindow

    /// What a recording films. Someone who chose one window gets that window
    /// or no picture: never the whole screen in its place.
    enum Target: Equatable, Sendable {
        /// Nil: whichever display there is.
        case display(CGDirectDisplayID?)
        case window
        case nothing(ScreenVideoError)
    }

    func target(startedOn: CGDirectDisplayID?) -> Target {
        switch choice {
        case .whereYouStart:
            return .display(startedOn)
        case .display:
            return .display(chosenDisplay?.id ?? startedOn)
        case .window:
            switch window {
            case .open: return .window
            case .none: return .nothing(.noWindowChosen)
            case .closed: return .nothing(.windowClosed)
            }
        }
    }

    /// Start, pressed where the picker can be answered, asks for a window
    /// first; the shortcut, the menu bar, the call card and the iPhone can't.
    var needsWindow: Bool {
        guard choice == .window else { return false }
        if case .open = window { return false }
        return true
    }

    private var chosenDisplay: ConnectedDisplay? {
        guard case .display(let uuid, _) = choice else { return nil }
        return displays.first { $0.uuid == uuid }
    }

    // MARK: The card's tiles

    enum Tile: Hashable, Sendable {
        case whereYouStart
        case display(uuid: String)
        case window
    }

    /// With one display, that display is where you start, so it stands for both.
    var tiles: [Tile] {
        let each = displays.map { Tile.display(uuid: $0.uuid) }
        return (displays.count == 1 ? [] : [.whereYouStart]) + each + [.window]
    }

    /// The tile of what would be filmed.
    var selectedTile: Tile {
        if choice == .window { return .window }
        if let chosenDisplay { return .display(uuid: chosenDisplay.uuid) }
        return displays.count == 1 ? .display(uuid: displays[0].uuid) : .whereYouStart
    }

    /// The choice a click on a display's tile makes.
    func choice(for display: ConnectedDisplay) -> ScreenVideoChoice {
        displays.count == 1 ? .whereYouStart : .display(uuid: display.uuid, name: display.name)
    }

    /// Said under the tiles when what was chosen can't be filmed.
    var note: String? {
        switch choice {
        case .whereYouStart:
            return nil
        case .display(_, let name):
            guard chosenDisplay == nil else { return nil }
            return displays.count > 1
                ? "\(name) isn't connected. Until it is, the display you start on is recorded."
                : "\(name) isn't connected. Until it is, this display is recorded."
        case .window:
            let audioOnly = "Started from the shortcut or the menu bar, a conversation records only audio until you do."
            switch window {
            case .open: return nil
            case .none: return "Choose the window to record. \(audioOnly)"
            case .closed: return "The window you chose was closed. Choose another. \(audioOnly)"
            }
        }
    }

    /// Whether an open window is chosen, whose tile alone doesn't look like
    /// something to click again. Without one, the tile asks for a window.
    var canChooseAnotherWindow: Bool {
        if case .open = window { return choice == .window }
        return false
    }

    // MARK: In a sentence

    /// "Records …, your microphone and everything playing on this Mac." Nil
    /// when there is no window to record.
    var phrase: String? {
        switch choice {
        case .window:
            guard case .open(let name) = window else { return nil }
            return name.isEmpty ? "the window you chose" : "one \(name) window"
        case .whereYouStart, .display:
            guard displays.count > 1 else { return "your screen" }
            return chosenDisplay?.name ?? "the display you start on"
        }
    }

    /// The same in two words: "your screen", or "one window".
    var shortPhrase: String? {
        phrase.map { _ in choice == .window ? "one window" : "your screen" }
    }
}
