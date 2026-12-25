import Carbon.HIToolbox
import Foundation

/// The keyboard shortcuts macOS keeps for itself, as they are set right now:
/// which combinations are taken, whose they are, and which one is free
/// instead. A global hotkey on one of them never fires — the system acts on
/// the keys first.
///
/// Two sources, because neither does it alone. `CopySymbolicHotKeys` says
/// which combinations are switched on but not what for; the
/// `AppleSymbolicHotKeys` preference says what each id was changed to, but
/// leaves out ids still on their default. The first decides whether a
/// combination is taken; the second, over `owners`, names who has it. (The
/// arrow keys need both; see `verdict(for:)`.)
///
/// Built from plain values, so the harness can test any setup.
nonisolated struct SystemShortcuts {
    /// One combination as macOS stores it, in Carbon modifiers plus
    /// `globeFlag`.
    struct Combination: Hashable, Sendable {
        let keyCode: UInt32
        let modifiers: UInt32

        init(keyCode: Int, modifiers: Int) {
            self.keyCode = UInt32(keyCode)
            self.modifiers = UInt32(modifiers)
        }
    }

    /// What the preference holds for one id.
    struct Setting: Equatable, Sendable {
        let isEnabled: Bool
        /// Nil when only the switch was touched: the default combination.
        let combination: Combination?
    }

    /// Switched on, by `CopySymbolicHotKeys`.
    let enabled: Set<Combination>
    /// The preference, by symbolic hotkey id.
    let settings: [Int: Setting]

    init(enabled: [Combination] = [], settings: [Int: Setting] = [:]) {
        self.enabled = Set(enabled)
        self.settings = settings
    }

    // MARK: - Asking

    enum Verdict: Equatable, Sendable {
        case free
        /// `owner` completes "macOS uses ⌘Space for …"; nil when nothing
        /// says what the combination does.
        case taken(owner: String?)
    }

    func verdict(for key: ShortcutKey) -> Verdict {
        let owner = owner(of: key)
        let isEnabled = enabled.contains { $0.keyCode == key.keyCode && plain($0.modifiers) == key.modifiers && isTyped($0) }
        // The arrows can't be judged by the list: macOS lists ⌃← (move left
        // a Space) and 🌐⌃← (tile left) as the same combination, and has
        // unnamed 🌐 entries on ⌥← besides. Only an owner known to mean the
        // key without 🌐 takes one.
        if Self.arrowKeys.contains(Int(key.keyCode)) {
            guard let owner, isEnabled else { return .free }
            return .taken(owner: owner)
        }
        return isEnabled ? .taken(owner: owner) : .free
    }

    /// Whether a combination can be pressed without 🌐. The F-keys and the
    /// navigation keys carry the flag by themselves; on any other key it
    /// means 🌐 is held, which a shortcut here never records.
    private func isTyped(_ combination: Combination) -> Bool {
        combination.modifiers & Self.globeFlag == 0 || Self.keysCarryingGlobeFlag.contains(Int(combination.keyCode))
    }

    private func plain(_ modifiers: UInt32) -> UInt32 { modifiers & Self.modifierMask }

    /// Whose combination this is: the ids changed in System Settings by what
    /// they were changed to, the others by their default.
    private func owner(of key: ShortcutKey) -> String? {
        for candidate in Self.owners {
            let setting = settings[candidate.id]
            guard setting?.isEnabled ?? candidate.isOnByDefault else { continue }
            guard let combination = setting?.combination ?? candidate.combination else { continue }
            // Still on 🌐⌃←, however it is stored.
            if candidate.needsGlobe, combination == candidate.combination { continue }
            if combination.keyCode == key.keyCode, plain(combination.modifiers) == key.modifiers {
                return candidate.name
            }
        }
        return nil
    }

    // MARK: - Suggesting

    /// The same key with modifiers macOS leaves alone, or nil when every
    /// candidate is refused. `isFree` rules out the app's own shortcuts.
    func suggestion(insteadOf key: ShortcutKey, isFree: (ShortcutKey) -> Bool) -> ShortcutKey? {
        Self.candidateModifiers(forKeyCode: Int(key.keyCode))
            .map { ShortcutKey(keyCode: key.keyCode, modifiers: UInt32($0)) }
            .first { $0 != key && verdict(for: $0) == .free && isFree($0) }
    }

    /// Easiest to press first. Option alone, or with Shift, writes characters
    /// ("#", "ß") on a letter or digit and moves by words on an arrow, so a
    /// global shortcut there would take something from every text field: those
    /// two are only offered on the keys that lose nothing by it.
    private static func candidateModifiers(forKeyCode keyCode: Int) -> [Int] {
        let quiet = [controlKey | optionKey, controlKey | shiftKey, controlKey | optionKey | shiftKey, controlKey | optionKey | cmdKey]
        guard keysFreeWithOption.contains(keyCode) else { return quiet }
        return [optionKey, controlKey | optionKey, optionKey | shiftKey] + quiet.dropFirst()
    }

    // MARK: - Keys

    /// 🌐, as `CopySymbolicHotKeys` reports it (`kEventKeyModifierFnMask`).
    static let globeFlag: UInt32 = 1 << 17
    static let modifierMask = UInt32(cmdKey | optionKey | controlKey | shiftKey)

    private static let arrowKeys: Set<Int> = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow]
    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    private static let keysCarryingGlobeFlag = functionKeys
        .union(arrowKeys)
        .union([kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Help])
    private static let keysFreeWithOption = functionKeys.union([kVK_Space, kVK_Return, kVK_Tab, kVK_Escape])

    // MARK: - Owners

    private struct Owner {
        let id: Int
        let name: String
        /// The default; nil for one that ships without keys.
        let combination: Combination?
        /// Its default is the key with 🌐 held.
        var needsGlobe = false
        var isOnByDefault = true

        init(_ id: Int, _ name: String, _ key: Int? = nil, _ modifiers: Int = 0, needsGlobe: Bool = false, isOnByDefault: Bool = true) {
            self.id = id
            self.name = name
            self.needsGlobe = needsGlobe
            self.isOnByDefault = isOnByDefault
            combination = key.map {
                Combination(keyCode: $0, modifiers: modifiers | (needsGlobe ? Int(SystemShortcuts.globeFlag) : 0))
            }
        }
    }

    /// The symbolic hotkey ids and what they do. Ids, names and defaults are
    /// those of macOS 27's Keyboard settings (its `DefaultShortcutsTable`);
    /// the first group isn't in that list, and is what its keys do. An id
    /// missing here still counts as taken, without a name.
    private static let owners: [Owner] = [
        Owner(0, "Force Quit", kVK_Escape, cmdKey | optionKey),
        Owner(1, "switching apps", kVK_Tab, cmdKey),
        Owner(2, "switching apps", kVK_Tab, cmdKey | shiftKey),
        Owner(50, "emoji and symbols", kVK_Space, cmdKey | controlKey),
        Owner(70, "Look Up", kVK_ANSI_D, cmdKey | controlKey),
        Owner(164, "its own Dictation"),
        Owner(176, "Siri"),

        Owner(64, "Spotlight", kVK_Space, cmdKey),
        Owner(65, "the Finder search window", kVK_Space, cmdKey | optionKey),
        Owner(160, "showing apps"),
        Owner(60, "the previous input source", kVK_Space, controlKey),
        Owner(61, "the next input source", kVK_Space, controlKey | optionKey),

        Owner(28, "screenshots", kVK_ANSI_3, cmdKey | shiftKey),
        Owner(29, "screenshots", kVK_ANSI_3, cmdKey | shiftKey | controlKey),
        Owner(30, "screenshots", kVK_ANSI_4, cmdKey | shiftKey),
        Owner(31, "screenshots", kVK_ANSI_4, cmdKey | shiftKey | controlKey),
        Owner(184, "screenshots and screen recording", kVK_ANSI_5, cmdKey | shiftKey),
        // ⇧⌘6 is left unnamed: Siri's in macOS 27, the Touch Bar's before it.
        Owner(181, "Touch Bar screenshots", kVK_ANSI_7, cmdKey | shiftKey),
        Owner(182, "Touch Bar screenshots", kVK_ANSI_7, cmdKey | shiftKey | controlKey),
        Owner(263, "asking Siri about the active window", kVK_Space, cmdKey | shiftKey),

        Owner(32, "Mission Control", kVK_UpArrow, controlKey),
        Owner(34, "Mission Control", kVK_UpArrow, controlKey | shiftKey),
        Owner(33, "showing an app’s windows", kVK_DownArrow, controlKey),
        Owner(35, "showing an app’s windows", kVK_DownArrow, controlKey | shiftKey),
        Owner(36, "Show Desktop", kVK_F11),
        Owner(37, "Show Desktop", kVK_F11, shiftKey),
        Owner(79, "moving left a Space", kVK_LeftArrow, controlKey),
        Owner(80, "moving left a Space", kVK_LeftArrow, controlKey | shiftKey),
        Owner(81, "moving right a Space", kVK_RightArrow, controlKey),
        Owner(82, "moving right a Space", kVK_RightArrow, controlKey | shiftKey),
        Owner(163, "Notification Center"),
        Owner(175, "Do Not Disturb"),
        Owner(222, "Stage Manager"),
        Owner(190, "Quick Note", kVK_ANSI_Q, needsGlobe: true),
        Owner(260, "Game Overlay", kVK_Escape, cmdKey),

        Owner(52, "hiding the Dock", kVK_ANSI_D, cmdKey | optionKey),
        Owner(53, "display brightness", kVK_F14),
        Owner(54, "display brightness", kVK_F15),
        Owner(55, "display brightness", kVK_F14, optionKey),
        Owner(56, "display brightness", kVK_F15, optionKey),

        Owner(233, "minimizing windows", kVK_ANSI_M, cmdKey),
        Owner(235, "zooming windows"),
        Owner(237, "filling the screen with a window", kVK_ANSI_F, controlKey, needsGlobe: true),
        Owner(238, "centering windows", kVK_ANSI_C, controlKey, needsGlobe: true),
        Owner(239, "restoring window size", kVK_ANSI_R, controlKey, needsGlobe: true),
        Owner(240, "tiling windows", kVK_LeftArrow, controlKey, needsGlobe: true),
        Owner(241, "tiling windows", kVK_RightArrow, controlKey, needsGlobe: true),
        Owner(242, "tiling windows", kVK_UpArrow, controlKey, needsGlobe: true),
        Owner(243, "tiling windows", kVK_DownArrow, controlKey, needsGlobe: true),
        Owner(244, "tiling windows"),
        Owner(245, "tiling windows"),
        Owner(246, "tiling windows"),
        Owner(247, "tiling windows"),
        Owner(248, "arranging windows", kVK_LeftArrow, controlKey | shiftKey, needsGlobe: true),
        Owner(249, "arranging windows", kVK_RightArrow, controlKey | shiftKey, needsGlobe: true),
        Owner(250, "arranging windows", kVK_UpArrow, controlKey | shiftKey, needsGlobe: true),
        Owner(251, "arranging windows", kVK_DownArrow, controlKey | shiftKey, needsGlobe: true),
        Owner(256, "arranging windows"),
        Owner(257, "tiling windows"),
        Owner(258, "tiling windows"),

        Owner(7, "the menu bar", kVK_F2, controlKey),
        Owner(8, "the Dock", kVK_F3, controlKey),
        Owner(9, "moving between windows", kVK_F4, controlKey),
        Owner(10, "the window toolbar", kVK_F5, controlKey),
        Owner(11, "the floating window", kVK_F6, controlKey),
        Owner(12, "keyboard access", kVK_F1, controlKey),
        Owner(13, "changing how Tab moves", kVK_F7, controlKey),
        Owner(27, "switching between an app’s windows", kVK_ANSI_Grave, cmdKey),
        Owner(57, "the status menus", kVK_F8, controlKey),
        Owner(98, "the Help menu", kVK_ANSI_Slash, cmdKey | shiftKey),
        Owner(159, "the contextual menu", kVK_Return, controlKey),
        Owner(156, "Trackpad Handwriting", kVK_Space, controlKey | shiftKey, isOnByDefault: false),

        Owner(59, "VoiceOver", kVK_F5, cmdKey),
        Owner(162, "Accessibility controls", kVK_F5, cmdKey | optionKey),
        Owner(15, "zooming the screen", kVK_ANSI_8, cmdKey | optionKey, isOnByDefault: false),
        Owner(17, "zooming the screen", kVK_ANSI_Equal, cmdKey | optionKey, isOnByDefault: false),
        Owner(19, "zooming the screen", kVK_ANSI_Minus, cmdKey | optionKey, isOnByDefault: false),
        Owner(23, "image smoothing", kVK_ANSI_Backslash, cmdKey | optionKey, isOnByDefault: false),
        Owner(21, "inverting colors", kVK_ANSI_8, cmdKey | optionKey | controlKey, isOnByDefault: false),
        Owner(25, "display contrast", kVK_ANSI_Period, cmdKey | optionKey | controlKey, isOnByDefault: false),
        Owner(26, "display contrast", kVK_ANSI_Comma, cmdKey | optionKey | controlKey, isOnByDefault: false),
        Owner(179, "zooming the screen"),
        Owner(215, "Live Captions"),
        Owner(216, "Live Captions"),
        Owner(217, "Live Captions"),
        Owner(218, "Live Captions"),
        Owner(219, "Live Captions"),
        Owner(223, "Presenter Overlay"),
        Owner(224, "Presenter Overlay"),
        Owner(225, "Live Speech"),
        Owner(226, "Live Speech"),
        Owner(227, "Live Speech"),
        Owner(228, "Live Speech"),
        Owner(229, "Live Speech"),
        Owner(230, "speaking the selection"),
        Owner(231, "speaking the item under the pointer"),
        Owner(232, "typing feedback"),
    ] + desktops

    /// Switch to Desktop 1–10 on ⌃1–⌃0 and 11–16 on ⌃⌥1–⌃⌥6, off until the
    /// Mac has that many desktops or the user turns them on.
    private static let desktops: [Owner] = {
        let digits = [
            kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
            kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0,
        ]
        return (1...16).map { number in
            Owner(
                117 + number, "switching to Desktop \(number)",
                digits[(number - 1) % 10],
                number <= 10 ? controlKey : controlKey | optionKey,
                isOnByDefault: false
            )
        }
    }()
}

// MARK: - This Mac

extension SystemShortcuts {
    /// The shortcuts as they are set now. Read before the system's shortcuts
    /// are paused (`ShortcutCapturePause`), while the list still says which
    /// are on.
    @MainActor
    static func current() -> SystemShortcuts {
        SystemShortcuts(enabled: readEnabled(), settings: readSettings())
    }

    @MainActor
    private static func readEnabled() -> [Combination] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let keyCode = entry[kHISymbolicHotKeyCode as String] as? Int, keyCode != noKeyCode,
                  let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            return Combination(keyCode: keyCode, modifiers: modifiers)
        }
    }

    private static func readSettings() -> [Int: Setting] {
        let domain = "com.apple.symbolichotkeys" as CFString
        // Changed in System Settings since this process last read it.
        CFPreferencesAppSynchronize(domain)
        let stored = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any]
        return settings(fromPreference: stored ?? [:])
    }

    private nonisolated static var noKeyCode: Int { 65535 }

    /// `AppleSymbolicHotKeys` as stored: per id an `enabled` flag and, once
    /// the keys were changed, `parameters` of [character, key code, Cocoa
    /// modifier flags].
    nonisolated static func settings(fromPreference stored: [String: Any]) -> [Int: Setting] {
        var settings: [Int: Setting] = [:]
        for (key, value) in stored {
            guard let id = Int(key), let entry = value as? [String: Any],
                  let isEnabled = (entry["enabled"] as? NSNumber)?.boolValue else { continue }
            var combination: Combination?
            if let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [Int],
               parameters.count >= 3, parameters[1] != noKeyCode {
                combination = Combination(keyCode: parameters[1], modifiers: carbonModifiers(fromCocoa: parameters[2]))
            }
            settings[id] = Setting(isEnabled: isEnabled, combination: combination)
        }
        return settings
    }

    /// `NSEvent.ModifierFlags`' raw bits in Carbon's.
    nonisolated static func carbonModifiers(fromCocoa flags: Int) -> Int {
        var modifiers = 0
        if flags & (1 << 17) != 0 { modifiers |= shiftKey }
        if flags & (1 << 18) != 0 { modifiers |= controlKey }
        if flags & (1 << 19) != 0 { modifiers |= optionKey }
        if flags & (1 << 20) != 0 { modifiers |= cmdKey }
        if flags & (1 << 23) != 0 { modifiers |= Int(globeFlag) }
        return modifiers
    }
}
