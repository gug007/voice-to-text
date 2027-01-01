import Foundation

/// The review text as Resume found it, and where the next take goes in it: at
/// the caret, or in place of the selected words.
///
/// Foundation-only and `nonisolated`, so a harness can splice every case.
nonisolated struct ResumeContext: Equatable, Sendable {
    let fullText: String
    /// The editor's selection, which comes back with the text when the take
    /// comes to nothing.
    let selection: NSRange
    /// Everything before the take.
    let prefix: String
    /// The selected words the take replaces, or empty for a take that goes in
    /// at the caret. White space at either end of the selection isn't part of
    /// them: it stays in the text, so the new words keep the space or the line
    /// break that set the old ones apart.
    let replaced: String
    /// Everything after the take.
    let suffix: String

    init(fullText: String, selection: NSRange) {
        let text = fullText as NSString
        let selection = Self.clamped(selection, to: text)
        let words = Self.words(in: text, selection: selection)
        let gap = words ?? NSRange(location: selection.location, length: 0)
        self.fullText = fullText
        self.selection = selection
        prefix = text.substring(to: gap.location)
        replaced = text.substring(with: gap)
        suffix = text.substring(from: NSMaxRange(gap))
    }

    /// Whether a take started on `selection` would replace words. A selection
    /// of nothing but white space is a caret.
    static func replacesWords(in text: String, selection: NSRange) -> Bool {
        guard selection.length > 0 else { return false }
        let text = text as NSString
        return words(in: text, selection: clamped(selection, to: text)) != nil
    }

    struct Splice: Equatable, Sendable {
        let text: String
        let caret: Int
    }

    /// Puts `transcript` in place of the replaced words, exactly where they
    /// stood, or at the caret, adding a single space on each side only when
    /// neither neighbour already provides whitespace. Returns the caret
    /// position right after the new words.
    func splicing(_ transcript: String) -> Splice {
        let isInsertion = replaced.isEmpty
        let leading = isInsertion && Self.needsSpace(after: prefix, before: transcript) ? " " : ""
        let trailing = isInsertion && Self.needsSpace(after: transcript, before: suffix) ? " " : ""
        let combined = prefix + leading + transcript + trailing + suffix
        let caret = (prefix as NSString).length
            + (leading as NSString).length
            + (transcript as NSString).length
        return Splice(text: combined, caret: caret)
    }

    private static func needsSpace(after left: String, before right: String) -> Bool {
        guard !left.isEmpty, !right.isEmpty else { return false }
        let leftEndsWhitespace = left.last?.isWhitespace ?? false
        let rightStartsWhitespace = right.first?.isWhitespace ?? false
        return !leftEndsWhitespace && !rightStartsWhitespace
    }

    private static func clamped(_ range: NSRange, to text: NSString) -> NSRange {
        let location = max(0, min(range.location, text.length))
        return NSRange(location: location, length: max(0, min(range.length, text.length - location)))
    }

    /// `selection` without the white space at its ends, or nil when that is
    /// all it holds.
    private static func words(in text: NSString, selection: NSRange) -> NSRange? {
        let visible = CharacterSet.whitespacesAndNewlines.inverted
        let first = text.rangeOfCharacter(from: visible, range: selection)
        guard first.location != NSNotFound else { return nil }
        let last = text.rangeOfCharacter(from: visible, options: .backwards, range: selection)
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }
}
