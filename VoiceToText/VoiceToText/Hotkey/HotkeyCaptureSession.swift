import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

enum HotkeyCaptureOutcome: Equatable {
    case ignored
    case pendingStandaloneModifier
    case captured(HotkeyBinding)
    case cancelled
    case rejected(String)
}

/// What the capture field shows: the keys down right now.
struct HotkeyCapturePreview: Equatable {
    static let empty = HotkeyCapturePreview(keys: [], isWholeChord: false)

    let keys: [String]
    /// False while only modifiers are held: a key is still to come.
    let isWholeChord: Bool

    /// The keys down once `event` has happened. A key's release leaves the
    /// modifiers still held; theirs leaves nothing.
    static func after(_ event: NSEvent) -> HotkeyCapturePreview {
        if event.type == .keyDown {
            return HotkeyCapturePreview(keys: HotkeyBinding.fromEvent(event).displayKeys, isWholeChord: true)
        }
        let held = HotkeyBinding.carbonModifiers(event.modifierFlags)
        return HotkeyCapturePreview(keys: HotkeyBinding.modifierSymbols(for: held), isWholeChord: false)
    }
}

/// A finished combination that macOS keeps for itself, so it isn't saved.
struct SystemShortcutRefusal: Equatable {
    /// "⌘Space".
    let taken: [String]
    /// What macOS does with it, when that is known.
    let owner: String?
    /// The same key with modifiers nothing else uses, if there is one.
    let suggestion: HotkeyBinding?

    /// Nil when `candidate` is free. `isFree` rules out this app's own
    /// shortcuts, the one being replaced included.
    init?(candidate: HotkeyBinding, system: SystemShortcuts, isFree: (ShortcutKey) -> Bool) {
        guard case .taken(let owner) = system.verdict(for: candidate.shortcutKey) else { return nil }
        // Named from the key alone: the event's own label carries Shift's
        // character, and ⇧⌘3 would read as "⇧⌘#".
        let label = KeyCodeLabel.label(for: candidate.keyCode)
        self.owner = owner
        taken = candidate.modifierSymbols + [label]
        suggestion = system.suggestion(insteadOf: candidate.shortcutKey, isFree: isFree).map {
            HotkeyBinding(keyCode: $0.keyCode, modifiers: $0.modifiers, keyLabel: label)
        }
    }

    /// "macOS uses ⌘Space for Spotlight. Try ⌥Space instead." `name` spells
    /// a combination, for the screen or for VoiceOver.
    func message(name: ([String]) -> String = { $0.joined() }) -> String {
        let taken = name(taken)
        let reason = owner.map { "macOS uses \(taken) for \($0)." } ?? "macOS already uses \(taken)."
        guard let suggestion else { return "\(reason) Press another combination." }
        return "\(reason) Try \(name(suggestion.displayKeys)) instead."
    }
}

struct HotkeyCaptureSession {
    /// False for the conversation shortcut: standalone Right Control needs the
    /// single CGEvent tap, which dictation owns.
    private let allowsStandaloneModifier: Bool
    private var pendingStandaloneModifier: HotkeyBinding?
    private var suppressStandaloneModifierUntilRelease = false
    private var captureIsComplete = false

    init(allowsStandaloneModifier: Bool = true) {
        self.allowsStandaloneModifier = allowsStandaloneModifier
    }

    /// Clears the in-flight capture only; the configuration is fixed for the
    /// session's lifetime.
    mutating func reset() {
        pendingStandaloneModifier = nil
        suppressStandaloneModifierUntilRelease = false
        captureIsComplete = false
    }

    mutating func handle(event: NSEvent) -> HotkeyCaptureOutcome {
        guard !captureIsComplete else { return .ignored }

        switch event.type {
        case .flagsChanged:
            return handleModifierEvent(event)
        case .keyDown:
            return handleKeyDown(event)
        default:
            return .ignored
        }
    }

    private mutating func handleKeyDown(_ event: NSEvent) -> HotkeyCaptureOutcome {
        pendingStandaloneModifier = nil
        suppressStandaloneModifierUntilRelease = false

        let pureModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == UInt16(kVK_Escape) && pureModifiers.isEmpty {
            captureIsComplete = true
            return .cancelled
        }

        let candidate = HotkeyBinding.fromEvent(event)
        guard candidate.modifiers != 0 || candidate.isFunctionKey || candidate.isStandaloneModifier else {
            return .rejected(missingModifierMessage)
        }

        captureIsComplete = true
        return .captured(candidate)
    }

    private mutating func handleModifierEvent(_ event: NSEvent) -> HotkeyCaptureOutcome {
        if suppressStandaloneModifierUntilRelease {
            if event.keyCode == UInt16(kVK_RightControl) {
                suppressStandaloneModifierUntilRelease = false
            }
            return .ignored
        }

        let nonControlModifiers = event.modifierFlags.intersection([.command, .option, .shift])
        let leftControlIsDown = event.modifierFlags.rawValue & UInt(NX_DEVICELCTLKEYMASK) != 0
        let rightControlIsDown = event.modifierFlags.rawValue & UInt(NX_DEVICERCTLKEYMASK) != 0
        if event.keyCode == UInt16(kVK_RightControl),
           rightControlIsDown,
           (!nonControlModifiers.isEmpty || leftControlIsDown) {
            pendingStandaloneModifier = nil
            suppressStandaloneModifierUntilRelease = true
            return .ignored
        }

        if pendingStandaloneModifier != nil,
           event.keyCode != UInt16(kVK_RightControl) {
            pendingStandaloneModifier = nil
            suppressStandaloneModifierUntilRelease = true
            return .ignored
        }

        guard let candidate = HotkeyBinding.fromModifierEvent(event) else { return .ignored }

        // Say no on the press, not on the release: a capture that can't take
        // Right Control shouldn't leave the user holding a key that never
        // resolves. The matching release is then swallowed by the suppression.
        guard allowsStandaloneModifier else {
            pendingStandaloneModifier = nil
            suppressStandaloneModifierUntilRelease = true
            return .rejected(Self.standaloneModifierReservedMessage)
        }

        if pendingStandaloneModifier == nil {
            pendingStandaloneModifier = candidate
            return .pendingStandaloneModifier
        }

        guard pendingStandaloneModifier == candidate else { return .ignored }
        pendingStandaloneModifier = nil
        captureIsComplete = true
        return .captured(candidate)
    }

    private var missingModifierMessage: String {
        allowsStandaloneModifier
            ? "Add at least one modifier (⌘ ⌥ ⌃ ⇧), pick a function key, or press Right Control."
            : "Add at least one modifier (⌘ ⌥ ⌃ ⇧) or pick a function key."
    }

    static let standaloneModifierReservedMessage =
        "Right Control is reserved for dictation. Use a key with a modifier (⌘ ⌥ ⌃ ⇧) or a function key."
}
