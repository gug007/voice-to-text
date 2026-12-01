import Foundation

struct FirstRunSetupHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw FirstRunSetupHarnessFailure(description: message)
    }
}

private typealias Setup = FirstRunSetup

@main
struct FirstRunSetupHarness {
    static func main() throws {
        try anExistingInstallNeverSeesTheNewSteps()
        try aFirstRunIsPendingAndCountsAccessibilityAsItIsNow()
        try aStoredRecordStandsWhateverThePermissionsSayNow()
        try unreadableStoredValuesCountAsNone()
        try stepsAreNumberedFromThePlan()
        try theGateCountsLikeTheStepsAfterIt()
        try theGateSaysWhatComesNext()
        try setupOpensOnTheFirstStepStillToDo()
        try theInstructionFollowsTheShortcutAndReviewSettings()
        try voiceOverHearsTheShortcutSpelledOut()
        try doneNeedsWordsInTheField()
        print("First-run setup harness passed")
    }

    private static func anExistingInstallNeverSeesTheNewSteps() throws {
        for accessibility in [true, false] {
            let record = Setup.resolve(stored: nil, microphoneAllowed: true, accessibilityAllowed: accessibility)
            try expect(record.stage == .done, "a microphone already allowed means the gate was passed before")
            try expect(Setup.plan(for: record) == nil, "so there is nothing left to show")
        }
    }

    private static func aFirstRunIsPendingAndCountsAccessibilityAsItIsNow() throws {
        let fresh = Setup.resolve(stored: nil, microphoneAllowed: false, accessibilityAllowed: false)
        try expect(fresh == .init(stage: .pending, countsAccessibilityStep: true), "a first run counts Accessibility as a step")
        let reinstalled = Setup.resolve(stored: nil, microphoneAllowed: false, accessibilityAllowed: true)
        try expect(reinstalled == .init(stage: .pending, countsAccessibilityStep: false), "Accessibility already allowed is not a step")
    }

    private static func aStoredRecordStandsWhateverThePermissionsSayNow() throws {
        let pending = Setup.Record(stage: .pending, countsAccessibilityStep: true)
        // The relaunch after allowing the microphone: allowed now, still mid-setup.
        try expect(
            Setup.resolve(stored: pending, microphoneAllowed: true, accessibilityAllowed: true) == pending,
            "a first run that relaunches keeps its steps and their count"
        )
        let done = Setup.Record(stage: .done, countsAccessibilityStep: false)
        try expect(
            Setup.resolve(stored: done, microphoneAllowed: false, accessibilityAllowed: false) == done,
            "finished stays finished, even if the microphone is turned off later"
        )
    }

    private static func unreadableStoredValuesCountAsNone() throws {
        try expect(Setup.record(stage: nil, countsAccessibilityStep: true) == nil, "nothing stored")
        try expect(Setup.record(stage: "later", countsAccessibilityStep: nil) == nil, "an unknown stage")
        try expect(
            Setup.record(stage: "pending", countsAccessibilityStep: nil) == .init(stage: .pending, countsAccessibilityStep: false),
            "a missing count counts no Accessibility step"
        )
        try expect(
            Setup.record(stage: "done", countsAccessibilityStep: true) == .init(stage: .done, countsAccessibilityStep: true),
            "both read back"
        )
    }

    private static func stepsAreNumberedFromThePlan() throws {
        let withAccessibility = Setup.Plan(countsAccessibilityStep: true)
        try expect(withAccessibility.stepCount == 3, "microphone, Accessibility, first dictation")
        try expect(withAccessibility.accessibilityStep == 2, "Accessibility is step 2")
        try expect(withAccessibility.firstDictationStep == 3, "the test take is step 3 of 3")
        let without = Setup.Plan(countsAccessibilityStep: false)
        try expect(without.stepCount == 2 && without.accessibilityStep == nil, "microphone, first dictation")
        try expect(without.firstDictationStep == 2, "the test take is step 2 of 2")
        try expect(Setup.stepLabel(3, of: 3) == "Step 3 of 3", "label")
    }

    private static func theGateCountsLikeTheStepsAfterIt() throws {
        let three = Setup.Plan(countsAccessibilityStep: true)
        let two = Setup.Plan(countsAccessibilityStep: false)
        try expect(Setup.gateStepCount(plan: three, accessibilityAllowed: false) == 3, "1 of 3")
        // Allowed between launch and the gate: the count already shown must not change.
        try expect(Setup.gateStepCount(plan: three, accessibilityAllowed: true) == 3, "still 1 of 3")
        try expect(Setup.gateStepCount(plan: two, accessibilityAllowed: true) == 2, "1 of 2 — no longer hidden")
        try expect(Setup.gateStepCount(plan: two, accessibilityAllowed: false) == 2, "a revoked grant does not add a step")
        // Setup done: the gate is back only because the microphone was turned off.
        try expect(Setup.gateStepCount(plan: nil, accessibilityAllowed: false) == 2, "as before: microphone, Accessibility")
        try expect(Setup.gateStepCount(plan: nil, accessibilityAllowed: true) == nil, "as before: nothing to count")
    }

    private static func theGateSaysWhatComesNext() throws {
        let accessibility = "Next: allow Accessibility, so text can be pasted."
        let dictation = "Next: try your first dictation."
        let three = Setup.Plan(countsAccessibilityStep: true)
        let two = Setup.Plan(countsAccessibilityStep: false)
        try expect(Setup.gateNextStep(plan: three, accessibilityAllowed: false) == accessibility, "Accessibility next")
        try expect(Setup.gateNextStep(plan: three, accessibilityAllowed: true) == dictation, "allowed meanwhile: straight to the take")
        try expect(Setup.gateNextStep(plan: two, accessibilityAllowed: true) == dictation, "the take next")
        try expect(Setup.gateNextStep(plan: two, accessibilityAllowed: false) == dictation, "an uncounted Accessibility is the checklist's")
        try expect(Setup.gateNextStep(plan: nil, accessibilityAllowed: false) == accessibility, "done: as before")
        try expect(Setup.gateNextStep(plan: nil, accessibilityAllowed: true) == nil, "done and allowed: nothing next")
    }

    private static func setupOpensOnTheFirstStepStillToDo() throws {
        let three = Setup.Plan(countsAccessibilityStep: true)
        let two = Setup.Plan(countsAccessibilityStep: false)
        try expect(Setup.openingPhase(plan: three, accessibilityAllowed: false) == .accessibility, "Accessibility first")
        try expect(Setup.openingPhase(plan: three, accessibilityAllowed: true) == .firstDictation, "allowed already: step 2 is done")
        try expect(Setup.openingPhase(plan: two, accessibilityAllowed: false) == .firstDictation, "not a step: straight to the take")
    }

    private static func theInstructionFollowsTheShortcutAndReviewSettings() throws {
        let toggle = Setup.instruction(mode: .toggle, review: .never)
        try expect(toggle == [
            [.text("Click in the box, press"), .shortcut, .text("and say a sentence,")],
            [.text("then press"), .shortcut, .text("again.")],
        ], "toggle, pasted straight away")
        try expect(Setup.instruction(mode: .toggle, review: .longTakes) == toggle, "a sentence is not a long take")
        let toggleReview = Setup.instruction(mode: .toggle, review: .always)
        try expect(toggleReview[1] == [.text("press"), .shortcut, .text("to stop, then"), .shortcut, .text("again to paste.")],
                   "the review card is pasted from with the shortcut")
        let hold = Setup.instruction(mode: .hold, review: .never)
        try expect(hold == [
            [.text("Click in the box, hold"), .shortcut, .text("and say a sentence,")],
            [.text("then let go.")],
        ], "hold, pasted on release")
        let holdReview = Setup.instruction(mode: .hold, review: .always)
        try expect(holdReview[1] == [.text("let go, then press"), .shortcut, .text("to paste.")], "hold, then the card")
        for lines in [toggle, toggleReview, hold, holdReview] {
            try expect(lines.count == 2 && lines[0].contains(.shortcut), "two lines, the first naming the shortcut")
        }
    }

    private static func voiceOverHearsTheShortcutSpelledOut() throws {
        let spoken = Setup.spokenInstruction(Setup.instruction(mode: .toggle, review: .never), shortcutName: "Option-Space")
        try expect(
            spoken == "Click in the box, press Option-Space and say a sentence, then press Option-Space again.",
            "one sentence: \(spoken)"
        )
    }

    private static func doneNeedsWordsInTheField() throws {
        try expect(!Setup.canFinish(fieldText: ""), "an empty field")
        try expect(!Setup.canFinish(fieldText: " \n\t"), "whitespace is not a take")
        try expect(Setup.canFinish(fieldText: "Testing, one two three."), "a take landed")
    }
}
