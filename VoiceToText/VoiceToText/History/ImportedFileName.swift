import Foundation

/// How the name of an imported file is used to name other things: a document's
/// heading and the file it is saved as, on the Mac and the iPhone.
nonisolated enum ImportedFileName {
    /// Leaves room under a file name's 255-byte limit for an extension and the
    /// number that tells two apart.
    static let maxBytes = 200

    /// `name` as one file name: no separators or line breaks, not hidden, not
    /// too long. Nil when nothing is left of it.
    static func sanitized(_ name: String) -> String? {
        let unsafe = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        var safe = name.components(separatedBy: unsafe).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        while safe.hasPrefix(".") { safe.removeFirst() }
        while safe.utf8.count > maxBytes { safe.removeLast() }
        safe = safe.trimmingCharacters(in: .whitespaces)
        return safe.isEmpty ? nil : safe
    }
}

extension RecordingHistoryEntry {
    /// The imported file's name without its extension ("Interview 3"), safe to
    /// name a document with. Nil for a recording made here.
    nonisolated var sourceTitle: String? {
        sourceFileName.flatMap { ImportedFileName.sanitized(($0 as NSString).deletingPathExtension) }
    }
}
