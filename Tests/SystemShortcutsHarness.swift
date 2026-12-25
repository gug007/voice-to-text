import AppKit
import Carbon.HIToolbox
import Foundation

struct SystemShortcutsHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw SystemShortcutsHarnessFailure(description: message)
    }
}

private typealias Combination = SystemShortcuts.Combination
private typealias Setting = SystemShortcuts.Setting

private let globe = Int(SystemShortcuts.globeFlag)

private func key(_ keyCode: Int, _ modifiers: Int = 0) -> ShortcutKey {
    ShortcutKey(keyCode: UInt32(keyCode), modifiers: UInt32(modifiers))
}

private func binding(_ keyCode: Int, _ modifiers: Int, _ label: String) -> HotkeyBinding {
    HotkeyBinding(keyCode: UInt32(keyCode), modifiers: UInt32(modifiers), keyLabel: label)
}

/// What `CopySymbolicHotKeys` lists as switched on for a Mac on macOS 27 with
/// two input sources: the entries these tests touch.
private let stock: [Combination] = [
    Combination(keyCode: kVK_Space, modifiers: cmdKey),
    Combination(keyCode: kVK_Space, modifiers: cmdKey | optionKey),
    Combination(keyCode: kVK_Space, modifiers: controlKey),
    Combination(keyCode: kVK_Space, modifiers: controlKey | optionKey),
    Combination(keyCode: kVK_Space, modifiers: controlKey | cmdKey),
    Combination(keyCode: kVK_ANSI_3, modifiers: cmdKey | shiftKey),
    Combination(keyCode: kVK_ANSI_4, modifiers: cmdKey | shiftKey),
    Combination(keyCode: kVK_ANSI_M, modifiers: cmdKey),
    Combination(keyCode: kVK_F11, modifiers: globe),
    Combination(keyCode: kVK_F2, modifiers: controlKey | globe),
    // Move left a Space and tile left, alike; then ones that need 🌐.
    Combination(keyCode: kVK_LeftArrow, modifiers: controlKey | globe),
    Combination(keyCode: kVK_LeftArrow, modifiers: optionKey | globe),
    Combination(keyCode: kVK_UpArrow, modifiers: controlKey | globe),
    Combination(keyCode: kVK_ANSI_Q, modifiers: globe),
    Combination(keyCode: kVK_ANSI_C, modifiers: controlKey | globe),
    // Listed, and nothing says what it does.
    Combination(keyCode: kVK_ANSI_S, modifiers: controlKey | cmdKey),
]

@main
struct SystemShortcutsHarness {
    static func main() throws {
        try defaultsAreNamed()
        try onlySwitchedOnOnesAreTaken()
        try changedOnesFollowTheirNewKeys()
        try arrowsAndTheGlobeKey()
        try suggestionsAreFree()
        try refusalReads()
        try thePreferenceParses()
        try previewFollowsTheKeys()
        print("System shortcuts harness passed")
    }

    private static func defaultsAreNamed() throws {
        let system = SystemShortcuts(enabled: stock)
        try expect(system.verdict(for: key(kVK_Space, cmdKey)) == .taken(owner: "Spotlight"), "⌘Space is Spotlight's")
        try expect(system.verdict(for: key(kVK_Space, cmdKey | optionKey)) == .taken(owner: "the Finder search window"), "⌥⌘Space")
        try expect(system.verdict(for: key(kVK_Space, controlKey)) == .taken(owner: "the previous input source"), "⌃Space")
        try expect(system.verdict(for: key(kVK_ANSI_4, cmdKey | shiftKey)) == .taken(owner: "screenshots"), "⇧⌘4")
        try expect(system.verdict(for: key(kVK_F11)) == .taken(owner: "Show Desktop"), "F11, whose entry carries the 🌐 flag")
        try expect(system.verdict(for: key(kVK_F2, controlKey)) == .taken(owner: "the menu bar"), "⌃F2")
        try expect(system.verdict(for: key(kVK_ANSI_S, controlKey | cmdKey)) == .taken(owner: nil), "an entry nothing names is still taken")
        try expect(system.verdict(for: key(kVK_Space, optionKey)) == .free, "⌥Space is free")
        try expect(system.verdict(for: key(kVK_ANSI_M, controlKey)) == .free, "⌃M is free")
        try expect(system.verdict(for: key(kVK_RightControl)) == .free, "Right Control alone is free")
        try expect(SystemShortcuts().verdict(for: key(kVK_Space, cmdKey)) == .free, "nothing is refused when the list can't be read")
    }

    private static func onlySwitchedOnOnesAreTaken() throws {
        // Spotlight's switched off in System Settings: gone from the list.
        let off = SystemShortcuts(
            enabled: stock.filter { $0 != Combination(keyCode: kVK_Space, modifiers: cmdKey) },
            settings: [64: Setting(isEnabled: false, combination: Combination(keyCode: kVK_Space, modifiers: cmdKey))]
        )
        try expect(off.verdict(for: key(kVK_Space, cmdKey)) == .free, "a shortcut switched off is free")
        try expect(off.verdict(for: key(kVK_ANSI_1, controlKey)) == .free, "Switch to Desktop 1, off by default")
        let desktops = SystemShortcuts(
            enabled: [Combination(keyCode: kVK_ANSI_1, modifiers: controlKey)],
            settings: [118: Setting(isEnabled: true, combination: nil)]
        )
        try expect(desktops.verdict(for: key(kVK_ANSI_1, controlKey)) == .taken(owner: "switching to Desktop 1"), "switched on, it is named")
    }

    private static func changedOnesFollowTheirNewKeys() throws {
        // Spotlight moved to ⌥Space, the input sources to ⌘Space.
        let system = SystemShortcuts(
            enabled: [Combination(keyCode: kVK_Space, modifiers: optionKey), Combination(keyCode: kVK_Space, modifiers: cmdKey)],
            settings: [
                64: Setting(isEnabled: true, combination: Combination(keyCode: kVK_Space, modifiers: optionKey)),
                60: Setting(isEnabled: true, combination: Combination(keyCode: kVK_Space, modifiers: cmdKey)),
            ]
        )
        try expect(system.verdict(for: key(kVK_Space, optionKey)) == .taken(owner: "Spotlight"), "Spotlight on its new keys")
        try expect(system.verdict(for: key(kVK_Space, cmdKey)) == .taken(owner: "the previous input source"), "and the new owner of its old ones")
        // One that ships without keys, given some.
        let dnd = SystemShortcuts(
            enabled: [Combination(keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey)],
            settings: [175: Setting(isEnabled: true, combination: Combination(keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey))]
        )
        try expect(dnd.verdict(for: key(kVK_ANSI_D, controlKey | optionKey)) == .taken(owner: "Do Not Disturb"), "Do Not Disturb, given keys")
    }

    private static func arrowsAndTheGlobeKey() throws {
        let system = SystemShortcuts(enabled: stock)
        try expect(system.verdict(for: key(kVK_LeftArrow, controlKey)) == .taken(owner: "moving left a Space"), "⌃← moves left a Space")
        try expect(system.verdict(for: key(kVK_UpArrow, controlKey)) == .taken(owner: "Mission Control"), "⌃↑ is Mission Control")
        try expect(system.verdict(for: key(kVK_LeftArrow, optionKey)) == .free, "⌥← is listed only for 🌐⌥←")
        try expect(system.verdict(for: key(kVK_ANSI_Q)) == .free, "🌐Q says nothing about Q")
        try expect(system.verdict(for: key(kVK_ANSI_C, controlKey)) == .free, "🌐⌃C says nothing about ⌃C")
        // Moving between Spaces off: only 🌐⌃← still lists the combination.
        let spacesOff = SystemShortcuts(enabled: stock, settings: [79: Setting(isEnabled: false, combination: nil)])
        try expect(spacesOff.verdict(for: key(kVK_LeftArrow, controlKey)) == .free, "⌃← is free once moving left a Space is off")
        // Tiling moved onto an arrow without 🌐.
        let tiling = SystemShortcuts(
            enabled: [Combination(keyCode: kVK_LeftArrow, modifiers: controlKey | optionKey | globe)],
            settings: [240: Setting(isEnabled: true, combination: Combination(keyCode: kVK_LeftArrow, modifiers: controlKey | optionKey | globe))]
        )
        try expect(tiling.verdict(for: key(kVK_LeftArrow, controlKey | optionKey)) == .taken(owner: "tiling windows"), "tiling, moved to ⌃⌥←")
    }

    private static func suggestionsAreFree() throws {
        let system = SystemShortcuts(enabled: stock)
        let anything: (ShortcutKey) -> Bool = { _ in true }
        try expect(system.suggestion(insteadOf: key(kVK_Space, cmdKey), isFree: anything) == key(kVK_Space, optionKey), "⌘Space → ⌥Space")
        try expect(
            system.suggestion(insteadOf: key(kVK_Space, cmdKey)) { $0 != key(kVK_Space, optionKey) } == key(kVK_Space, optionKey | shiftKey),
            "past ⌥Space (in use here) and ⌃⌥Space (macOS's) to ⌥⇧Space"
        )
        try expect(
            system.suggestion(insteadOf: key(kVK_ANSI_4, cmdKey | shiftKey), isFree: anything) == key(kVK_ANSI_4, controlKey | optionKey),
            "a character key never loses its ⌥ character"
        )
        try expect(
            system.suggestion(insteadOf: key(kVK_LeftArrow, controlKey), isFree: anything) == key(kVK_LeftArrow, controlKey | optionKey),
            "nor an arrow its ⌥ step"
        )
        try expect(system.suggestion(insteadOf: key(kVK_F11), isFree: anything) == key(kVK_F11, optionKey), "F11 → ⌥F11")
        try expect(system.suggestion(insteadOf: key(kVK_Space, cmdKey)) { _ in false } == nil, "none free, no suggestion")
        for keyCode in [kVK_Space, kVK_ANSI_4, kVK_LeftArrow, kVK_F11, kVK_Tab] {
            let suggested = system.suggestion(insteadOf: key(keyCode, cmdKey), isFree: anything)
            try expect(suggested.map { system.verdict(for: $0) } == .free, "what is offered for key \(keyCode) is free")
            try expect(suggested?.modifiers != 0, "and has a modifier")
        }
    }

    private static func refusalReads() throws {
        let system = SystemShortcuts(enabled: stock)
        let spotlight = SystemShortcutRefusal(candidate: binding(kVK_Space, cmdKey, "Space"), system: system) { _ in true }
        try expect(spotlight?.message() == "macOS uses ⌘Space for Spotlight. Try ⌥Space instead.", "named: \(spotlight?.message() ?? "nil")")
        try expect(spotlight?.suggestion == .defaultBinding, "the suggestion is the binding that gets set")
        try expect(
            spotlight?.message { $0.joined(separator: "-") } == "macOS uses ⌘-Space for Spotlight. Try ⌥-Space instead.",
            "spelled another way for VoiceOver"
        )
        let unnamed = SystemShortcutRefusal(candidate: binding(kVK_ANSI_S, controlKey | cmdKey, "S"), system: system) { _ in true }
        try expect(unnamed?.message().hasPrefix("macOS already uses ⌃⌘") == true, "unnamed: \(unnamed?.message() ?? "nil")")
        let alone = SystemShortcutRefusal(candidate: binding(kVK_Space, cmdKey, "Space"), system: system) { _ in false }
        try expect(alone?.message() == "macOS uses ⌘Space for Spotlight. Press another combination.", "nothing to offer")
        // Shift's character is what the event calls the key.
        let screenshot = SystemShortcutRefusal(candidate: binding(kVK_ANSI_3, cmdKey | shiftKey, "#"), system: system) { _ in true }
        try expect(screenshot?.message().contains("#") == false, "the key is named without Shift: \(screenshot?.message() ?? "nil")")
        try expect(SystemShortcutRefusal(candidate: .defaultBinding, system: system) { _ in true } == nil, "a free one isn't refused")
        try expect(SystemShortcutRefusal(candidate: .rightControlBinding, system: system) { _ in true } == nil, "nor is Right Control")
    }

    /// The shapes `AppleSymbolicHotKeys` really holds.
    private static func thePreferenceParses() throws {
        let stored: [String: Any] = [
            "60": ["enabled": true, "value": ["parameters": [32, 49, 262_144], "type": "standard"]] as [String: Any],
            "79": ["enabled": true],
            "64": ["enabled": false, "value": ["parameters": [32, 49, 1_048_576], "type": "standard"]] as [String: Any],
            "164": ["enabled": false, "value": ["parameters": [65535, 65535, 0], "type": "standard"]] as [String: Any],
            "176": ["enabled": false, "value": ["type": "SAE1.0"]] as [String: Any],
            "36": ["enabled": 1, "value": ["parameters": [65535, 111, 8_388_608], "type": "standard"]] as [String: Any],
            "bogus": ["enabled": true],
            "61": "bogus",
        ]
        let settings = SystemShortcuts.settings(fromPreference: stored)
        try expect(settings[60] == Setting(isEnabled: true, combination: Combination(keyCode: kVK_Space, modifiers: controlKey)), "⌃Space")
        try expect(settings[79] == Setting(isEnabled: true, combination: nil), "a switch without keys")
        try expect(settings[64]?.isEnabled == false, "switched off")
        try expect(settings[164] == Setting(isEnabled: false, combination: nil), "65535 is no key")
        try expect(settings[176] == Setting(isEnabled: false, combination: nil), "no parameters")
        try expect(settings[36] == Setting(isEnabled: true, combination: Combination(keyCode: kVK_F12, modifiers: globe)), "a number for a switch, and the 🌐 flag")
        try expect(settings.count == 6, "what can't be read is left out")
    }

    // MARK: - The field

    private static func event(_ type: NSEvent.EventType, _ keyCode: Int, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        guard let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: type == .flagsChanged ? "" : " ", charactersIgnoringModifiers: type == .flagsChanged ? "" : " ",
            isARepeat: false, keyCode: UInt16(keyCode)
        ) else { throw SystemShortcutsHarnessFailure(description: "could not create synthetic event") }
        return event
    }

    private static func previewFollowsTheKeys() throws {
        let control = try HotkeyCapturePreview.after(event(.flagsChanged, kVK_Control, .control))
        try expect(control == HotkeyCapturePreview(keys: ["⌃"], isWholeChord: false), "Control goes down")
        let both = try HotkeyCapturePreview.after(event(.flagsChanged, kVK_Option, [.control, .option]))
        try expect(both == HotkeyCapturePreview(keys: ["⌃", "⌥"], isWholeChord: false), "then Option, in the usual order")
        let whole = try HotkeyCapturePreview.after(event(.keyDown, kVK_Space, .command))
        try expect(whole == HotkeyCapturePreview(keys: ["⌘", "Space"], isWholeChord: true), "a key finishes the chord")
        let keyUp = try HotkeyCapturePreview.after(event(.keyUp, kVK_Space, .command))
        try expect(keyUp == HotkeyCapturePreview(keys: ["⌘"], isWholeChord: false), "its release leaves the modifier")
        try expect(try HotkeyCapturePreview.after(event(.flagsChanged, kVK_Command, [])) == .empty, "and the last release leaves nothing")
        try expect(try HotkeyCapturePreview.after(event(.flagsChanged, kVK_CapsLock, .capsLock)) == .empty, "Caps Lock isn't a modifier here")
    }
}
