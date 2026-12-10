import Foundation

/// A release's notes as the Updates pane shows them: the Markdown body of a
/// GitHub release, read into headings, list items and paragraphs, each block's
/// text left as inline Markdown for `inline(_:)` to style.
///
/// `AttributedString(markdown:)` handles emphasis, code and links but not
/// block structure, so this reads the blocks itself. It covers what release
/// bodies contain: CHANGELOG sections ("### New", "- …") and the notes GitHub
/// generated for older releases ("## What's Changed", "* … by @x in <PR URL>",
/// "**Full Changelog**: <compare URL>"). The Full Changelog line is dropped,
/// bare GitHub URLs become short links ("#37", "v0.3.18…v0.3.19") and a
/// heading left with nothing under it goes too, so no raw Markdown or URL
/// reaches the pane.
///
/// Foundation-only and `nonisolated` so the pane, the update prompt and the
/// harness share one definition.
nonisolated enum ReleaseNotes {
    enum Block: Equatable, Sendable {
        /// `level` is the number of `#`s, 1–6.
        case heading(level: Int, text: String)
        /// `depth` 0 is a top-level item. `number` is set for an ordered item.
        case listItem(depth: Int, number: Int?, text: String)
        case paragraph(String)
    }

    /// Deepest list nesting kept apart; anything deeper renders at this depth.
    static let maxListDepth = 2

    /// The notes' blocks, cleaned (see the type's comment). Empty when nothing
    /// worth showing is left, as for a release whose generated notes were only
    /// the Full Changelog line.
    static func blocks(from markdown: String) -> [Block] {
        dropEmptySections(parse(clean(markdown)))
    }

    /// The notes as plain text, for places that can't style it (the update
    /// alert): headings and paragraphs as lines, items as "• …", groups apart.
    static func plainText(from markdown: String) -> String {
        var lines: [String] = []
        var previous: Block?
        for block in blocks(from: markdown) {
            if let previous, startsGroup(block, after: previous) { lines.append("") }
            switch block {
            case .heading(_, let text):
                lines.append(plain(text))
            case .listItem(let depth, let number, let text):
                let indent = String(repeating: "  ", count: depth)
                lines.append("\(indent)\(number.map { "\($0)." } ?? "•") \(plain(text))")
            case .paragraph(let text):
                lines.append(plain(text))
            }
            previous = block
        }
        return lines.joined(separator: "\n")
    }

    /// Whether a blank line (plain text) or a wider gap (the pane) belongs
    /// before `block`: everywhere except between a heading and what it heads
    /// and between items of one list.
    static func startsGroup(_ block: Block, after previous: Block) -> Bool {
        switch (previous, block) {
        case (.heading, .listItem), (.heading, .paragraph), (.listItem, .listItem):
            return false
        default:
            return true
        }
    }

    // MARK: - Inline

    /// A block's inline Markdown (emphasis, code, links) as an attributed
    /// string. Only http(s) links stay links; anything else keeps its text and
    /// loses the link, so a note can't hand the app a `file:` or custom-scheme
    /// URL to open.
    static func inline(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard var text = try? AttributedString(markdown: source, options: options) else {
            return AttributedString(source)
        }
        for run in text.runs {
            guard let link = run.link else { continue }
            if !isWebURL(link) { text[run.range].link = nil }
        }
        return text
    }

    /// A block's text with the Markdown taken out: link labels without their
    /// URLs, no asterisks or backticks.
    static func plain(_ source: String) -> String {
        String(inline(source).characters)
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http"
    }

    // MARK: - Cleaning

    /// Drops what has no place in the pane and turns bare URLs into short
    /// links, line by line, before the blocks are read.
    static func clean(_ markdown: String) -> String {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let withoutComments = replacing(htmlComment, in: normalized, with: "")
        return withoutComments
            .components(separatedBy: "\n")
            .filter { !isFullChangelogLine($0) && !isLoneHTMLTag($0) }
            .map { linkify(shortenAttribution($0)) }
            .joined(separator: "\n")
    }

    /// GitHub's "**Full Changelog**: https://github.com/o/r/compare/a...b".
    private static func isFullChangelogLine(_ line: String) -> Bool {
        matches(fullChangelog, line)
    }

    /// A line that is only an HTML tag (`<details>`, `</summary>`, `<br>`).
    private static func isLoneHTMLTag(_ line: String) -> Bool {
        matches(loneHTMLTag, line)
    }

    /// "Add X by @user in https://github.com/o/r/pull/37" → "Add X (#37)",
    /// the shape of every item in GitHub's generated notes.
    private static func shortenAttribution(_ line: String) -> String {
        replacing(attribution, in: line, with: " (https://github.com/$1/pull/$2)")
    }

    /// Turns bare and `<…>` URLs into Markdown links with a short label, and
    /// leaves existing links and code spans alone.
    static func linkify(_ line: String) -> String {
        let ns = line as NSString
        var result = ""
        var cursor = 0
        for match in linkCandidates.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            cursor = match.range.location + match.range.length
            let whole = ns.substring(with: match.range)

            let autolink = match.range(at: 1)
            let bare = match.range(at: 2)
            if autolink.location != NSNotFound {
                result += markdownLink(for: ns.substring(with: autolink))
            } else if bare.location != NSNotFound {
                // Punctuation that ends the sentence isn't part of the URL.
                var url = ns.substring(with: bare)
                var trailing = ""
                while let last = url.last, ".,:;!?'\"*_".contains(last) {
                    trailing.insert(last, at: trailing.startIndex)
                    url.removeLast()
                }
                result += markdownLink(for: url) + trailing
            } else {
                // A Markdown link or a code span: kept as written.
                result += whole
            }
        }
        result += ns.substring(from: cursor)
        return result
    }

    private static func markdownLink(for url: String) -> String {
        "[\(label(for: url))](\(url))"
    }

    /// "#37" for a pull request or issue, "v0.3.18…v0.3.19" for a compare,
    /// the tag for a release, a short hash for a commit, and host + path for
    /// anything else.
    static func label(for urlString: String) -> String {
        guard let url = URL(string: urlString), let host = url.host?.lowercased() else {
            return urlString
        }
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "github.com" || host == "www.github.com", parts.count >= 4 {
            let kind = parts[2]
            let rest = parts[3...].joined(separator: "/")
            switch kind {
            case "pull", "issues":
                if Int(parts[3]) != nil { return "#\(parts[3])" }
            case "compare":
                return rest.replacingOccurrences(of: "...", with: "…")
            case "releases" where parts.count >= 5 && parts[3] == "tag":
                return parts[4]
            case "commit":
                return String(parts[3].prefix(7))
            default:
                break
            }
        }
        let bareHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = parts.isEmpty ? "" : "/" + parts.joined(separator: "/")
        let label = bareHost + path
        return label.count > maxLabelLength ? String(label.prefix(maxLabelLength - 1)) + "…" : label
    }

    private static let maxLabelLength = 48

    // MARK: - Blocks

    /// Reads the cleaned Markdown into blocks. A blank line ends a paragraph
    /// or an item; a non-blank line that isn't a heading or an item continues
    /// the open item or paragraph (a soft line break, read as a space).
    static func parse(_ markdown: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var item: (depth: Int, number: Int?, lines: [String])?
        // The indent of each open list level, outermost first.
        var listIndents: [Int] = []

        func flush() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
            if let open = item {
                let text = open.lines.joined(separator: " ")
                if !text.isEmpty {
                    blocks.append(.listItem(depth: open.depth, number: open.number, text: text))
                }
                item = nil
            }
        }

        for rawLine in markdown.components(separatedBy: "\n") {
            let line = rawLine.replacingOccurrences(of: "\t", with: "    ")
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix { $0 == " " }.count

            if trimmed.isEmpty {
                flush()
                continue
            }
            if matches(thematicBreak, trimmed) || matches(setextUnderline, trimmed) {
                flush()
                listIndents = []
                continue
            }
            if indent < 4, let heading = heading(in: trimmed) {
                flush()
                listIndents = []
                if !heading.text.isEmpty {
                    blocks.append(.heading(level: heading.level, text: heading.text))
                }
                continue
            }
            if let marker = listMarker(in: line) {
                flush()
                while let last = listIndents.last, last > marker.indent { listIndents.removeLast() }
                if listIndents.last != marker.indent { listIndents.append(marker.indent) }
                let depth = min(listIndents.count - 1, maxListDepth)
                item = (depth, marker.number, [marker.text])
                continue
            }

            let text = quoteStripped(trimmed)
            if item != nil {
                item?.lines.append(text)
            } else {
                if paragraph.isEmpty { listIndents = [] }
                paragraph.append(text)
            }
        }
        flush()
        return blocks
    }

    /// Removes headings that head nothing: one followed only by headings of
    /// its level or above, or by the end. Generated notes whose one line was
    /// the Full Changelog leave "## What's Changed" like that.
    static func dropEmptySections(_ blocks: [Block]) -> [Block] {
        var kept: [Block] = []
        // Walking up from the end: a heading heads something only when its
        // level is below this. 0 while nothing follows, unbounded right above
        // content, and the level of the nearest kept heading otherwise.
        var ceiling = 0
        for block in blocks.reversed() {
            if case .heading(let level, _) = block {
                guard level < ceiling else { continue }
                ceiling = level
            } else {
                ceiling = Int.max
            }
            kept.append(block)
        }
        return kept.reversed()
    }

    private static func heading(in trimmed: String) -> (level: Int, text: String)? {
        guard trimmed.hasPrefix("#") else { return nil }
        let hashes = trimmed.prefix { $0 == "#" }.count
        guard hashes <= 6 else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        // An optional closing run of #s, set off by a space.
        if let match = closingHashes.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
           let range = Range(match.range, in: text) {
            text = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return (hashes, text)
    }

    private static func listMarker(in line: String) -> (indent: Int, number: Int?, text: String)? {
        let ns = line as NSString
        guard let match = listItem.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let indent = match.range(at: 1).length
        let marker = ns.substring(with: match.range(at: 2))
        let text = ns.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespaces)
        let number = Int(marker.trimmingCharacters(in: CharacterSet(charactersIn: ".)")))
        return (indent, number, text)
    }

    /// "> quoted" reads as its text.
    private static func quoteStripped(_ trimmed: String) -> String {
        var text = Substring(trimmed)
        while text.first == ">" {
            text = text.dropFirst().drop(while: { $0 == " " })
        }
        return String(text)
    }

    // MARK: - Patterns

    private static let htmlComment = regex(#"<!--.*?-->"#, options: .dotMatchesLineSeparators)
    private static let fullChangelog = regex(
        #"^\s*(\*\*|__)?\s*full changelog\s*(\*\*|__)?\s*:"#,
        options: .caseInsensitive
    )
    private static let loneHTMLTag = regex(#"^\s*</?[A-Za-z][A-Za-z0-9-]*(\s[^>]*)?/?>\s*$"#)
    private static let attribution = regex(
        #"\s+by\s+@[A-Za-z0-9-]+(?:\[bot\])?\s+in\s+https://github\.com/([^/\s]+/[^/\s]+)/pull/(\d+)\b"#
    )
    /// A Markdown link or code span (kept), or an autolink (group 1) or a bare
    /// URL (group 2) to shorten.
    private static let linkCandidates = regex(
        #"!?\[[^\]]*\]\([^)]*\)|`[^`]*`|<(https?://[^>\s]+)>|(https?://[^\s<>()\[\]]+)"#
    )
    private static let listItem = regex(#"^( *)([-*+]|\d{1,9}[.)])\s+(.*)$"#)
    private static let thematicBreak = regex(#"^([-*_])(\s*\1){2,}$"#)
    private static let setextUnderline = regex(#"^=+$"#)
    /// A heading's optional closing run of #s.
    private static let closingHashes = regex(#"(^|\s)#+$"#)

    private static func regex(
        _ pattern: String,
        options: NSRegularExpression.Options = []
    ) -> NSRegularExpression {
        // The patterns are literals; one that doesn't compile is a bug the
        // harness catches.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static func matches(_ regex: NSRegularExpression, _ string: String) -> Bool {
        regex.firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length)) != nil
    }

    private static func replacing(_ regex: NSRegularExpression, in string: String, with template: String) -> String {
        regex.stringByReplacingMatches(
            in: string,
            range: NSRange(location: 0, length: (string as NSString).length),
            withTemplate: template
        )
    }
}
