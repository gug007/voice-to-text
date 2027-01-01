import Foundation

/// The decisions behind first-run setup, kept apart from its views so a
/// harness can walk every path (`Tests/FirstRunSetupHarness.swift`): who sees
/// setup at all, how its steps are numbered, what the test take tells the
/// user to press, and when it may be called done.
///
/// Setup is the microphone (`PermissionGateView`), then Accessibility when it
/// was still off as setup began, then a first dictation into a field in the
/// window (`FirstRunSetupView`). The steps are counted once, when setup is
/// first recorded, and the count is kept: a "Step 1 of 3" must not be followed
/// by "Step 2 of 2" because Accessibility got allowed somewhere in between.
nonisolated enum FirstRunSetup {
    static let stageKey = "setup.stage"
    static let countsAccessibilityStepKey = "setup.countsAccessibilityStep"

    enum Stage: String, Sendable {
        /// The steps past the microphone are still to come.
        case pending
        /// Finished or skipped — or finished before those steps existed.
        case done
    }

    /// What is kept in UserDefaults.
    struct Record: Equatable, Sendable {
        var stage: Stage
        /// Whether Accessibility is one of the numbered steps. Only read while
        /// `stage` is pending.
        var countsAccessibilityStep: Bool
    }

    /// The stored record, or nil when there is none worth reading — never
    /// written, or a stage this build does not know.
    static func record(stage: String?, countsAccessibilityStep: Bool?) -> Record? {
        guard let stage = stage.flatMap(Stage.init(rawValue:)) else { return nil }
        return Record(stage: stage, countsAccessibilityStep: countsAccessibilityStep ?? false)
    }

    /// The record to keep. A stored one stands. With none, this is the first
    /// launch that knows about these steps, and the microphone tells the two
    /// kinds of user apart: allowed means the gate was passed before — an
    /// existing install, which never sees them — while anything else is a
    /// first run, whose steps are counted against Accessibility as it is now.
    static func resolve(stored: Record?, microphoneAllowed: Bool, accessibilityAllowed: Bool) -> Record {
        if let stored { return stored }
        if microphoneAllowed { return Record(stage: .done, countsAccessibilityStep: false) }
        return Record(stage: .pending, countsAccessibilityStep: !accessibilityAllowed)
    }

    /// The steps still to show past the microphone, numbered.
    struct Plan: Equatable, Sendable {
        let countsAccessibilityStep: Bool

        var stepCount: Int { countsAccessibilityStep ? 3 : 2 }
        var accessibilityStep: Int? { countsAccessibilityStep ? 2 : nil }
        /// Always the last.
        var firstDictationStep: Int { stepCount }
    }

    /// Nil once setup is done.
    static func plan(for record: Record) -> Plan? {
        guard record.stage == .pending else { return nil }
        return Plan(countsAccessibilityStep: record.countsAccessibilityStep)
    }

    /// "Step 2 of 3".
    static func stepLabel(_ step: Int, of count: Int) -> String {
        "Step \(step) of \(count)"
    }

    // MARK: - The microphone gate

    /// How many steps the gate counts itself the first of, or nil for none.
    /// With setup done the gate is only back because the microphone was
    /// turned off, and counts as it always did: itself, then Accessibility if
    /// that is off too.
    static func gateStepCount(plan: Plan?, accessibilityAllowed: Bool) -> Int? {
        if let plan { return plan.stepCount }
        return accessibilityAllowed ? nil : 2
    }

    /// The gate's "Next: …" line, or nil when nothing follows it.
    static func gateNextStep(plan: Plan?, accessibilityAllowed: Bool) -> String? {
        if !accessibilityAllowed, plan?.countsAccessibilityStep ?? true {
            return "Next: allow Accessibility, so text can be pasted."
        }
        return plan == nil ? nil : "Next: try your first dictation."
    }

    // MARK: - After the gate

    enum Phase: Equatable, Sendable {
        case accessibility
        case firstDictation
    }

    /// Where setup opens once the microphone is allowed. Accessibility allowed
    /// by then — in System Settings, or from the shortcut's own prompt — is a
    /// step already done, so it is passed over, number and all.
    static func openingPhase(plan: Plan, accessibilityAllowed: Bool) -> Phase {
        plan.countsAccessibilityStep && !accessibilityAllowed ? .accessibility : .firstDictation
    }

    // MARK: - The test take

    /// How far the last step is.
    enum TakeStage: Equatable, Sendable {
        /// The dictation model is still downloading, or loading for the first
        /// time, so a take would only bring up a waiting card.
        case gettingModel
        case trying
        /// Words landed in the field: setup has nothing left to ask.
        case finished
    }

    static func takeStage(fieldText: String, modelIsOnItsWay: Bool) -> TakeStage {
        if canFinish(fieldText: fieldText) { return .finished }
        return modelIsOnItsWay ? .gettingModel : .trying
    }

    static func takeTitle(_ stage: TakeStage) -> String {
        stage == .finished ? "You're set up" : "Try your first dictation"
    }

    static let gettingModelInstruction = "Getting the speech model first. You can try it in a moment."

    /// What the take depends on, one line of the list each.
    enum Check: CaseIterable, Sendable {
        case microphone
        case accessibility
        case shortcut
        case model
    }

    /// The lines to list, in order. What everything waits for leads; once the
    /// take has landed only what still isn't right is worth a line.
    static func checks(_ stage: TakeStage, unresolved: Set<Check>) -> [Check] {
        switch stage {
        case .gettingModel: return [.model] + Check.allCases.filter { $0 != .model }
        case .trying: return Check.allCases
        case .finished: return Check.allCases.filter(unresolved.contains)
        }
    }

    /// What happens from now on, said once the take has landed.
    enum ClosingLine: Hashable, Sendable {
        /// After the shortcut's key cap.
        case shortcut
        case menuBar
        case login

        var text: String {
            switch self {
            case .shortcut: return "works in every app"
            case .menuBar: return "VoiceToText stays in the menu bar when you close this window"
            case .login: return "It opens when you log in. Change that in General."
            }
        }
    }

    /// Only the ones that are true: a shortcut that isn't working is in the
    /// list above them instead.
    static func closingLines(shortcutWorks: Bool, showsMenuBarIcon: Bool, opensAtLogin: Bool) -> [ClosingLine] {
        var lines: [ClosingLine] = []
        if shortcutWorks { lines.append(.shortcut) }
        if showsMenuBarIcon { lines.append(.menuBar) }
        if opensAtLogin { lines.append(.login) }
        return lines
    }

    /// A run of words, or the dictation shortcut drawn as a key cap.
    enum InstructionPart: Equatable, Sendable {
        case text(String)
        case shortcut
    }

    /// The test take's instruction, one sentence over two lines. It follows the
    /// settings it is about to exercise: hold or toggle, and whether the take
    /// stops at the review card first — where the shortcut pastes it — or
    /// pastes straight away. "Long takes" pastes a sentence straight away: one
    /// is far shorter than `ReviewPolicy.defaultLongTakeSeconds`.
    static func instruction(mode: RecordingShortcutMode, review: ReviewMode) -> [[InstructionPart]] {
        let reviews = review == .always
        switch mode {
        case .toggle:
            let first: [InstructionPart] = [.text("Click in the box, press"), .shortcut, .text("and say a sentence,")]
            let second: [InstructionPart] = reviews
                ? [.text("press"), .shortcut, .text("to stop, then"), .shortcut, .text("again to paste.")]
                : [.text("then press"), .shortcut, .text("again.")]
            return [first, second]
        case .hold:
            let first: [InstructionPart] = [.text("Click in the box, hold"), .shortcut, .text("and say a sentence,")]
            let second: [InstructionPart] = reviews
                ? [.text("let go, then press"), .shortcut, .text("to paste.")]
                : [.text("then let go.")]
            return [first, second]
        }
    }

    /// The instruction as VoiceOver reads it, the shortcut spelled out
    /// ("Option-Space").
    static func spokenInstruction(_ lines: [[InstructionPart]], shortcutName: String) -> String {
        lines.flatMap { $0 }.map { part in
            switch part {
            case .text(let words): return words
            case .shortcut: return shortcutName
            }
        }
        .joined(separator: " ")
    }

    /// Done needs words in the field — a take that landed there, which only
    /// happens when the shortcut, the microphone, the model and the paste all
    /// worked. The checklist going green proves less (a muted input passes
    /// every line), and "Skip for now" is always there for anyone not trying.
    static func canFinish(fieldText: String) -> Bool {
        !fieldText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
