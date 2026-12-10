import Foundation

/// A search hit in context: about `length` characters of the text around the
/// first match, the match in the middle, "…" where the text was cut, runs of
/// whitespace and line breaks folded to one space so it reads as a row.
///
/// Foundation-only and pure: the Mac builds one per conversation it finds for
/// the phone, the phone bolds it, and `Tests/SearchSnippetHarness.swift`
/// covers both. Matching is case- and diacritic-insensitive, and
/// `HistorySearch.options` is this one, so "munchen" finds "München" and the snippet
/// shows the text as written. Offsets are UTF-16 code units (`NSRange`
/// counts): the one unit both ends of the wire index a string by the same way,
/// whatever its emoji or combining marks.
nonisolated struct SearchSnippet: Equatable, Sendable {
    /// The excerpt, "…" at an end that was cut.
    let text: String
    /// Where the match sits in `text`, in UTF-16 code units.
    let matchLocation: Int
    let matchLength: Int

    /// About two lines of a phone row at the body size.
    static let length = 120
    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    static let ellipsis = "\u{2026}"
    /// How far a cut may move to land between words rather than in one. Text
    /// without spaces (Chinese, Japanese) is cut where the budget ends.
    static let wordSlack = 16

    /// The snippet around the earliest place any of `terms` occurs in
    /// `source`, or nil when none does.
    static func make(in source: String, terms: [String], length: Int = length) -> SearchSnippet? {
        guard let match = firstMatch(of: terms, in: source) else { return nil }
        let budget = max(0, length - source[match].count)
        let roomBefore = steps(in: source, from: match.lowerBound, backTo: source.startIndex, cap: budget)
        let roomAfter = steps(in: source, from: match.upperBound, forwardTo: source.endIndex, cap: budget)
        var takeBefore = min(roomBefore, budget / 2)
        let takeAfter = min(roomAfter, budget - takeBefore)
        takeBefore = min(roomBefore, budget - takeAfter)

        var start = source.index(match.lowerBound, offsetBy: -takeBefore)
        var end = source.index(match.upperBound, offsetBy: takeAfter)
        start = snappedStart(start, in: source, limit: match.lowerBound)
        end = snappedEnd(end, in: source, limit: match.upperBound)

        let cutBefore = !source[source.startIndex..<start].allSatisfy(\.isWhitespace)
        let cutAfter = !source[end...].allSatisfy(\.isWhitespace)
        var before = collapsed(source[start..<match.lowerBound])
        if before.first == " " { before.removeFirst() }
        var after = collapsed(source[match.upperBound..<end])
        if after.last == " " { after.removeLast() }
        let matched = String(source[match])

        let lead = (cutBefore ? ellipsis : "") + before
        let text = lead + matched + after + (cutAfter ? ellipsis : "")
        return SearchSnippet(text: text, matchLocation: lead.utf16.count, matchLength: matched.utf16.count)
    }

    /// The earliest occurrence of any term, widened to whole characters; on a
    /// tie, the longer one, so "budget budgets" marks all of "budgets" for a
    /// query of both.
    static func firstMatch(of terms: [String], in source: String) -> Range<String.Index>? {
        var best: Range<String.Index>?
        for term in terms where !term.isEmpty {
            guard let found = source.range(of: term, options: options) else { continue }
            let whole = source.rangeOfComposedCharacterSequences(for: found)
            guard let current = best else {
                best = whole
                continue
            }
            if whole.lowerBound < current.lowerBound
                || (whole.lowerBound == current.lowerBound && whole.upperBound > current.upperBound) {
                best = whole
            }
        }
        return best
    }

    /// `text` in bold where the Mac said the match is and wherever any term
    /// occurs, for a result row. A location that doesn't fit `text` (a reply
    /// this build misreads) marks nothing rather than the wrong letters.
    static func emphasized(_ text: String, match: NSRange?, terms: [String]) -> AttributedString {
        var attributed = AttributedString(text)
        var marks: [NSRange] = []
        if let match, match.length > 0, NSMaxRange(match) <= text.utf16.count { marks.append(match) }
        for term in terms {
            marks += ranges(of: term, in: text).map { NSRange($0, in: text) }
        }
        for range in marks {
            guard let marked = Range(range, in: attributed) else { continue }
            attributed[marked].inlinePresentationIntent = .stronglyEmphasized
        }
        return attributed
    }

    /// Every occurrence of `term` in `text`, left to right, matched as
    /// `options` says. Overlapping matches are impossible here because the
    /// search resumes past each hit. History's highlighting uses it too.
    static func ranges(of term: String, in text: String) -> [Range<String.Index>] {
        guard !term.isEmpty else { return [] }
        var found: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(of: term, options: options, range: searchStart..<text.endIndex) {
            found.append(range)
            // A diacritic-insensitive match can be shorter than the term but
            // never empty; the `index(after:)` arm is a non-termination guard,
            // not an expected path.
            searchStart = range.upperBound > range.lowerBound
                ? range.upperBound
                : text.index(after: range.lowerBound)
        }
        return found
    }

    /// Whitespace runs, line breaks included, as one space each.
    static func collapsed(_ text: Substring) -> String {
        var out = ""
        var pendingSpace = false
        for character in text {
            if character.isWhitespace {
                pendingSpace = true
                continue
            }
            if pendingSpace { out.append(" ") }
            pendingSpace = false
            out.append(character)
        }
        if pendingSpace { out.append(" ") }
        return out
    }

    private static func steps(in source: String, from index: String.Index, backTo bound: String.Index, cap: Int) -> Int {
        source.index(index, offsetBy: -cap, limitedBy: bound) != nil ? cap : source.distance(from: bound, to: index)
    }

    private static func steps(in source: String, from index: String.Index, forwardTo bound: String.Index, cap: Int) -> Int {
        source.index(index, offsetBy: cap, limitedBy: bound) != nil ? cap : source.distance(from: index, to: bound)
    }

    /// A start inside a word moves forward past the next space, if one is
    /// near enough and before the match.
    private static func snappedStart(_ start: String.Index, in source: String, limit: String.Index) -> String.Index {
        guard start > source.startIndex, start < limit,
              !source[source.index(before: start)].isWhitespace, !source[start].isWhitespace else { return start }
        var index = start
        var moved = 0
        while index < limit, moved < wordSlack {
            if source[index].isWhitespace { return index }
            index = source.index(after: index)
            moved += 1
        }
        return start
    }

    /// An end inside a word moves back to the space before it, if one is
    /// near enough and after the match.
    private static func snappedEnd(_ end: String.Index, in source: String, limit: String.Index) -> String.Index {
        guard end < source.endIndex, end > limit,
              !source[source.index(before: end)].isWhitespace, !source[end].isWhitespace else { return end }
        var index = end
        var moved = 0
        while index > limit, moved < wordSlack {
            let previous = source.index(before: index)
            if source[previous].isWhitespace { return previous }
            index = previous
            moved += 1
        }
        return end
    }
}
