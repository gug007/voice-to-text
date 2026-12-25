import Foundation

/// The matches of a search in one transcript, and which of them is current.
/// Offsets are UTF-16 code units, the unit text layout counts characters in.
///
/// Foundation-only and pure; `Tests/TranscriptMatchesHarness.swift` covers it.
nonisolated struct TranscriptMatches: Equatable, Sendable {
    /// In reading order, never overlapping (`HistorySearch.matchRanges`).
    let ranges: [Range<Int>]
    private(set) var index = 0

    init(ranges: [Range<Int>]) {
        self.ranges = ranges
    }

    /// `index` is the match to be on, or the last one when there are fewer.
    init(_ found: [Range<String.Index>], in text: String, index: Int = 0) {
        ranges = found.map { range in
            let bounds = NSRange(range, in: text)
            return bounds.location..<NSMaxRange(bounds)
        }
        self.index = max(0, min(index, ranges.count - 1))
    }

    var isEmpty: Bool { ranges.isEmpty }
    var current: Range<Int>? { ranges.isEmpty ? nil : ranges[index] }

    /// Moves `delta` matches on, around either end.
    mutating func step(by delta: Int) {
        guard !ranges.isEmpty else { return }
        index = ((index + delta) % ranges.count + ranges.count) % ranges.count
    }

    /// "2 of 7 matches", or "1 match".
    var label: String {
        ranges.count == 1 ? "1 match" : "\(index + 1) of \(ranges.count) matches"
    }

    /// The same, as VoiceOver announces a step.
    var announcement: String { "Match \(index + 1) of \(ranges.count)" }
}

/// Which character each laid-out line of a text starts at.
///
/// SwiftUI numbers a line's characters from the start of its paragraph, and
/// leaves an empty paragraph as a line without characters. That is how it
/// behaves, not something it promises, so numbering that runs through the
/// whole text is understood too, and anything else yields nil rather than a
/// wrong place.
nonisolated enum TranscriptLineStarts {
    /// `lines` holds each line's lowest character number, nil for a line
    /// without characters. It may stop short of the end of the text (a clamped
    /// transcript). The result is, for each line, what to add to its numbers
    /// to get offsets into the text.
    static func offsets(lines: [Int?], paragraphs: [Range<Int>]) -> [Int]? {
        let numbers = lines.compactMap(\.self)
        guard let first = numbers.first, let last = numbers.last,
              let opening = paragraphs.first(where: { !$0.isEmpty }) else { return nil }
        let rises = zip(numbers, numbers.dropFirst()).allSatisfy { $0 < $1 }
        if rises, last - first >= opening.count {
            guard last - first + opening.lowerBound < (paragraphs.last?.upperBound ?? 0) else { return nil }
            return lines.map { _ in opening.lowerBound - first }
        }
        var paragraph = -1
        var offsets: [Int] = []
        offsets.reserveCapacity(lines.count)
        for line in lines {
            if line == nil || line == 0 { paragraph += 1 }
            guard paragraphs.indices.contains(paragraph) else { return nil }
            let range = paragraphs[paragraph]
            if let line, line >= max(range.count, 1) { return nil }
            offsets.append(range.lowerBound)
        }
        return offsets
    }

    /// Each paragraph of `text`, without its line break; a text that ends in a
    /// line break has an empty one after it.
    static func paragraphs(of text: String) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var start = 0
        var offset = 0
        var afterReturn = false
        for unit in text.utf16 {
            switch unit {
            case 0x0A where afterReturn:
                start = offset + 1
            case 0x0A, 0x0D, 0x2029:
                ranges.append(start..<offset)
                start = offset + 1
            default:
                break
            }
            afterReturn = unit == 0x0D
            offset += 1
        }
        ranges.append(start..<offset)
        return ranges
    }
}
