import Foundation

struct HistoryKeyboardSelectionHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw HistoryKeyboardSelectionHarnessFailure(description: "\(message): expected \(expected), got \(actual)")
    }
}

@main
struct HistoryKeyboardSelectionHarness {
    static let ids = (0..<6).map { _ in UUID() }

    static func main() throws {
        try arrowsStepAndStopAtTheEnds()
        try arrowsStartFromAnEdge()
        try emptyListHasNoSelection()
        try aVisibleRowKeepsTheSelection()
        try aDeletedRowHandsOnToTheRowBelow()
        try theLastRowHandsBackUp()
        try aSearchThatKeepsNoNeighbourClears()
        try nothingSelectedStaysNothing()
        print("HistoryKeyboardSelectionHarness: all checks passed")
    }

    private static func arrowsStepAndStopAtTheEnds() throws {
        try expect(HistoryKeyboardSelection.moving(ids[2], by: 1, in: ids), ids[3], "↓ moves one row down")
        try expect(HistoryKeyboardSelection.moving(ids[2], by: -1, in: ids), ids[1], "↑ moves one row up")
        try expect(HistoryKeyboardSelection.moving(ids[5], by: 1, in: ids), ids[5], "↓ on the last row stays")
        try expect(HistoryKeyboardSelection.moving(ids[0], by: -1, in: ids), ids[0], "↑ on the first row stays")
    }

    private static func arrowsStartFromAnEdge() throws {
        try expect(HistoryKeyboardSelection.moving(nil, by: 1, in: ids), ids[0], "↓ with nothing selected takes the top")
        try expect(HistoryKeyboardSelection.moving(nil, by: -1, in: ids), ids[5], "↑ with nothing selected takes the bottom")
        try expect(
            HistoryKeyboardSelection.moving(UUID(), by: 1, in: ids),
            ids[0],
            "a selection that is no longer shown starts over"
        )
    }

    private static func emptyListHasNoSelection() throws {
        try expect(HistoryKeyboardSelection.moving(ids[0], by: 1, in: []), nil, "no rows, no selection")
    }

    private static func aVisibleRowKeepsTheSelection() throws {
        let narrowed = [ids[1], ids[3]]
        try expect(
            HistoryKeyboardSelection.reconciling(ids[3], from: ids, to: narrowed),
            ids[3],
            "a filter that keeps the row keeps the selection"
        )
        let withNewRecording = [UUID()] + ids
        try expect(
            HistoryKeyboardSelection.reconciling(ids[2], from: ids, to: withNewRecording),
            ids[2],
            "a recording arriving on top doesn't move it"
        )
    }

    private static func aDeletedRowHandsOnToTheRowBelow() throws {
        let afterDelete = ids.filter { $0 != ids[2] }
        try expect(
            HistoryKeyboardSelection.reconciling(ids[2], from: ids, to: afterDelete),
            ids[3],
            "⌫ leaves the selection on the row that slides up"
        )
        try expect(
            HistoryKeyboardSelection.reconciling(ids[1], from: ids, to: [ids[0], ids[4]]),
            ids[4],
            "a filter that hides it and its neighbour skips to the next row still shown"
        )
    }

    private static func theLastRowHandsBackUp() throws {
        try expect(
            HistoryKeyboardSelection.reconciling(ids[5], from: ids, to: Array(ids[0..<5])),
            ids[4],
            "deleting the last row selects the one above"
        )
    }

    private static func aSearchThatKeepsNoNeighbourClears() throws {
        try expect(
            HistoryKeyboardSelection.reconciling(ids[2], from: ids, to: [UUID()]),
            nil,
            "nothing from the old list is left"
        )
        try expect(
            HistoryKeyboardSelection.reconciling(ids[2], from: ids, to: []),
            nil,
            "an empty list clears it"
        )
    }

    private static func nothingSelectedStaysNothing() throws {
        try expect(
            HistoryKeyboardSelection.reconciling(nil, from: ids, to: Array(ids.dropFirst())),
            nil,
            "the list changing never invents a selection"
        )
    }
}
