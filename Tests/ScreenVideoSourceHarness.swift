import CoreGraphics
import Foundation

struct ScreenVideoSourceHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw ScreenVideoSourceHarnessFailure(description: message) }
}

@main
struct ScreenVideoSourceHarness {
    private static let builtIn = ConnectedDisplay(id: 1, uuid: "A", name: "Built-in Display")
    private static let studio = ConnectedDisplay(id: 7, uuid: "B", name: "Studio Display")
    private static let chosenStudio = ScreenVideoChoice.display(uuid: "B", name: "Studio Display")

    static func main() throws {
        try nothingChosenFilmsWhereYouStart()
        try aChosenDisplayIsFilmed()
        try aMissingDisplaySaysSo()
        try oneWindowIsNeverAScreen()
        try tilesShowEachChoiceOnce()
        try sentencesNameWhatIsFilmed()
        try onlyAChosenWindowCanBeSwapped()
        try choicesSurviveARelaunch()
        print("Screen video source harness: PASS")
    }

    private static func source(
        _ choice: ScreenVideoChoice,
        _ displays: [ConnectedDisplay],
        window: ScreenVideoWindow = .none
    ) -> ScreenVideoSource {
        ScreenVideoSource(choice: choice, displays: displays, window: window)
    }

    private static func nothingChosenFilmsWhereYouStart() throws {
        let both = source(.whereYouStart, [builtIn, studio])
        try expect(both.target(startedOn: 7) == .display(7), "the display it is started on")
        try expect(both.target(startedOn: nil) == .display(nil), "or whichever there is")
        try expect(both.note == nil && !both.needsWindow, "with nothing to say")
    }

    private static func aChosenDisplayIsFilmed() throws {
        let both = source(chosenStudio, [builtIn, studio])
        try expect(both.target(startedOn: 1) == .display(7), "wherever it is started")
        try expect(both.note == nil, "with nothing to say")
    }

    private static func aMissingDisplaySaysSo() throws {
        let gone = source(chosenStudio, [builtIn])
        try expect(gone.target(startedOn: 1) == .display(1), "the display it is started on stands in")
        try expect(gone.note?.contains("Studio Display isn't connected") == true, "and the card says so")
        try expect(gone.selectedTile == .display(uuid: "A"), "ringing what would be filmed")
        try expect(gone.phrase == "your screen", "and naming it")
        let third = ConnectedDisplay(id: 9, uuid: "C", name: "TV")
        let two = source(chosenStudio, [builtIn, third])
        try expect(two.selectedTile == .whereYouStart, "with two others, where you start")
        try expect(two.phrase == "the display you start on", two.phrase ?? "nil")
    }

    /// Whoever chose one window must never have their screen filmed instead.
    private static func oneWindowIsNeverAScreen() throws {
        for displays in [[], [builtIn], [builtIn, studio]] {
            for start in [nil, CGDirectDisplayID(1), 7] {
                for window in [ScreenVideoWindow.none, .open(name: "Safari"), .open(name: ""), .closed] {
                    let target = source(.window, displays, window: window).target(startedOn: start)
                    if case .display = target {
                        throw ScreenVideoSourceHarnessFailure(description: "\(window) filmed a display")
                    }
                }
            }
        }
        let open = source(.window, [builtIn], window: .open(name: "Safari"))
        try expect(open.target(startedOn: 1) == .window && !open.needsWindow, "an open window is filmed")
        let none = source(.window, [builtIn])
        try expect(none.target(startedOn: 1) == .nothing(.noWindowChosen) && none.needsWindow, "none chosen: no picture")
        let closed = source(.window, [builtIn], window: .closed)
        try expect(closed.target(startedOn: 1) == .nothing(.windowClosed) && closed.needsWindow, "closed: no picture")
        try expect(none.note != nil && closed.note != nil && open.note == nil, "and the card asks for one")
        try expect(!source(.whereYouStart, [builtIn], window: .closed).needsWindow, "a display needs no window")
    }

    private static func tilesShowEachChoiceOnce() throws {
        let one = source(.whereYouStart, [builtIn])
        try expect(one.tiles == [.display(uuid: "A"), .window], "one display is where you start")
        try expect(one.selectedTile == .display(uuid: "A"), "and is ringed")
        try expect(one.choice(for: builtIn) == .whereYouStart, "choosing it pins nothing")
        let two = source(.whereYouStart, [builtIn, studio])
        try expect(two.tiles == [.whereYouStart, .display(uuid: "A"), .display(uuid: "B"), .window], "\(two.tiles)")
        try expect(two.selectedTile == .whereYouStart, "until one is chosen")
        try expect(two.choice(for: studio) == chosenStudio, "which is remembered by UUID")
        for choice in [ScreenVideoChoice.whereYouStart, chosenStudio, .window] {
            for displays in [[], [builtIn], [builtIn, studio]] {
                let source = source(choice, displays)
                try expect(source.tiles.contains(source.selectedTile), "the ringed tile is there")
            }
        }
    }

    private static func sentencesNameWhatIsFilmed() throws {
        try expect(source(.whereYouStart, [builtIn]).phrase == "your screen", "one display")
        try expect(source(.whereYouStart, [builtIn, studio]).phrase == "the display you start on", "two")
        try expect(source(chosenStudio, [builtIn, studio]).phrase == "Studio Display", "a chosen one")
        try expect(source(.window, [builtIn], window: .open(name: "Safari")).phrase == "one Safari window", "a window")
        try expect(source(.window, [builtIn], window: .open(name: "")).phrase == "the window you chose", "a nameless one")
        try expect(source(.window, [builtIn]).phrase == nil, "and nothing without one")
        try expect(source(.window, [builtIn]).shortPhrase == nil, "in few words too")
        try expect(source(chosenStudio, [builtIn, studio]).shortPhrase == "your screen", "a display is your screen")
    }

    private static func onlyAChosenWindowCanBeSwapped() throws {
        try expect(source(.window, [builtIn], window: .open(name: "Safari")).canChooseAnotherWindow, "an open one")
        try expect(!source(.window, [builtIn], window: .closed).canChooseAnotherWindow, "one closed since: the tile asks for another")
        try expect(!source(.window, [builtIn]).canChooseAnotherWindow, "none chosen: the tile asks for one")
        try expect(!source(.whereYouStart, [builtIn], window: .open(name: "Safari")).canChooseAnotherWindow, "a display instead")
        try expect(!source(chosenStudio, [builtIn, studio], window: .open(name: "Safari")).canChooseAnotherWindow, "a chosen display instead")
    }

    private static func choicesSurviveARelaunch() throws {
        let name = "screen-video-source-harness"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.removePersistentDomain(forName: name)
        try expect(ScreenVideoChoice.stored(in: defaults) == .whereYouStart, "the default")
        for choice in [chosenStudio, .window, .whereYouStart] {
            choice.store(in: defaults)
            try expect(ScreenVideoChoice.stored(in: defaults) == choice, "\(choice)")
        }
        defaults.set("display:", forKey: ScreenVideoChoice.defaultsKey)
        try expect(ScreenVideoChoice.stored(in: defaults) == .whereYouStart, "a value it can't read is the default")
    }
}
