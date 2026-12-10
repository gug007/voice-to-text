import Foundation

struct ReleaseNotesHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw ReleaseNotesHarnessFailure(description: message)
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw ReleaseNotesHarnessFailure(description: "\(message)\n  expected: \(expected)\n  actual:   \(actual)")
    }
}

private typealias Notes = ReleaseNotes
private typealias Block = ReleaseNotes.Block

/// Holds the Updates pane's reading of release notes — CHANGELOG sections and
/// the notes GitHub generated for older releases — and the script the release
/// workflow takes a version's CHANGELOG section with. Run from the repo root.
@main
struct ReleaseNotesHarness {
    static func main() throws {
        try readsAChangelogSection()
        try readsGeneratedNotes()
        try generatedNotesWithNothingInThemShowNothing()
        try dropsHeadingsThatHeadNothing()
        try nestsAndNumbersLists()
        try readsHeadingsStrictly()
        try skipsRulesCommentsAndLoneTags()
        try readsQuotesAndLineEndings()
        try shortensBareURLs()
        try keepsWrittenLinksAndCode()
        try keepsOnlyWebLinks()
        try writesPlainText()
        try extractsChangelogSections()
        try theChangelogKeepsItsShape()
        print("Release notes harness passed")
    }

    // MARK: - Blocks

    private static func readsAChangelogSection() throws {
        let section = """
            ### New
            - Record the screen along with a conversation.
            - A long item
              that wraps in the file.

            ### Fixed
            - Pasting works again in **some** apps.
            """
        try expectEqual(Notes.blocks(from: section), [
            .heading(level: 3, text: "New"),
            .listItem(depth: 0, number: nil, text: "Record the screen along with a conversation."),
            .listItem(depth: 0, number: nil, text: "A long item that wraps in the file."),
            .heading(level: 3, text: "Fixed"),
            .listItem(depth: 0, number: nil, text: "Pasting works again in **some** apps."),
        ], "a CHANGELOG section reads as headings and items, continuation lines joined")
    }

    /// v0.3.19's body, as GitHub generated it and the workflow appended to it.
    private static let generatedNotes = """
        ## What's Changed
        * Add mobile recording controls, note sharing, and auto summaries by @gug007 in https://github.com/gug007/voice-to-text/pull/37
        * Fix CI by setting up Go before building libtailscale by @gug007 in https://github.com/gug007/voice-to-text/pull/39


        **Full Changelog**: https://github.com/gug007/voice-to-text/compare/v0.3.18...v0.3.19


        If VoiceToText is useful to you, a star helps other people find it: https://github.com/gug007/voice-to-text
        """

    private static func readsGeneratedNotes() throws {
        try expectEqual(Notes.blocks(from: generatedNotes), [
            .heading(level: 2, text: "What's Changed"),
            .listItem(
                depth: 0, number: nil,
                text: "Add mobile recording controls, note sharing, and auto summaries ([#37](https://github.com/gug007/voice-to-text/pull/37))"
            ),
            .listItem(
                depth: 0, number: nil,
                text: "Fix CI by setting up Go before building libtailscale ([#39](https://github.com/gug007/voice-to-text/pull/39))"
            ),
            .paragraph(
                "If VoiceToText is useful to you, a star helps other people find it: [github.com/gug007/voice-to-text](https://github.com/gug007/voice-to-text)"
            ),
        ], "generated notes lose the Full Changelog line and the attribution, and keep short links")

        let plain = Notes.plainText(from: generatedNotes)
        for raw in ["http", "**", "##", "Full Changelog", "@gug007", "* "] {
            try expect(!plain.contains(raw), "plain text of generated notes has no \(raw.debugDescription): \(plain)")
        }
        try expect(plain.contains("• Add mobile recording controls, note sharing, and auto summaries (#37)"), "an item keeps its PR number as text: \(plain)")
    }

    private static func generatedNotesWithNothingInThemShowNothing() throws {
        let onlyFullChangelog = "**Full Changelog**: https://github.com/gug007/voice-to-text/compare/v0.3.16...v0.3.17"
        try expectEqual(Notes.blocks(from: onlyFullChangelog), [], "a release whose notes were only the Full Changelog line shows nothing")
        try expectEqual(Notes.plainText(from: onlyFullChangelog), "", "and has no plain text either")

        let headedNothing = """
            ## What's Changed


            Full Changelog: https://github.com/o/r/compare/v1...v2
            """
        try expectEqual(Notes.blocks(from: headedNothing), [], "a heading left over the dropped line goes too")
        try expectEqual(Notes.blocks(from: ""), [], "empty notes are no blocks")
        try expectEqual(Notes.blocks(from: "  \n\n \t\n"), [], "blank notes are no blocks")
    }

    private static func dropsHeadingsThatHeadNothing() throws {
        let notes = """
            # Release
            ## Empty
            ## Changes
            ### New
            - x
            ### Fixed
            ## Trailing
            """
        try expectEqual(Notes.blocks(from: notes), [
            .heading(level: 1, text: "Release"),
            .heading(level: 2, text: "Changes"),
            .heading(level: 3, text: "New"),
            .listItem(depth: 0, number: nil, text: "x"),
        ], "only headings with something under them stay, a parent kept for its child's content")
    }

    private static func nestsAndNumbersLists() throws {
        let notes = """
            - a
              - b
                - c
                  - d
            - e
            + f

            1. one
            2) two
            10. ten
            """
        try expectEqual(Notes.blocks(from: notes), [
            .listItem(depth: 0, number: nil, text: "a"),
            .listItem(depth: 1, number: nil, text: "b"),
            .listItem(depth: 2, number: nil, text: "c"),
            .listItem(depth: Notes.maxListDepth, number: nil, text: "d"),
            .listItem(depth: 0, number: nil, text: "e"),
            .listItem(depth: 0, number: nil, text: "f"),
            .listItem(depth: 0, number: 1, text: "one"),
            .listItem(depth: 0, number: 2, text: "two"),
            .listItem(depth: 0, number: 10, text: "ten"),
        ], "indentation nests items (capped), and ordered items keep their numbers")

        try expectEqual(Notes.blocks(from: "* **Bold** start\n*emphasis* is not a bullet"), [
            .listItem(depth: 0, number: nil, text: "**Bold** start *emphasis* is not a bullet"),
        ], "a line starting with emphasis continues the item instead of starting one")

        try expectEqual(Notes.blocks(from: "- \n- real"), [
            .listItem(depth: 0, number: nil, text: "real"),
        ], "an empty item is dropped")
    }

    private static func readsHeadingsStrictly() throws {
        try expectEqual(Notes.blocks(from: "## Closed ##\n- x"), [
            .heading(level: 2, text: "Closed"),
            .listItem(depth: 0, number: nil, text: "x"),
        ], "a closing run of #s is not part of the heading")
        try expectEqual(Notes.blocks(from: "### C# support\n- x").first, .heading(level: 3, text: "C# support"), "a # inside a word stays")
        try expectEqual(Notes.blocks(from: "#hashtag"), [.paragraph("#hashtag")], "no space after # is not a heading")
        try expectEqual(Notes.blocks(from: "####### seven"), [.paragraph("####### seven")], "seven #s is not a heading")
        try expectEqual(Notes.blocks(from: "##\n- x"), [.listItem(depth: 0, number: nil, text: "x")], "an empty heading is dropped")
        try expectEqual(Notes.blocks(from: "    ## indented code"), [.paragraph("## indented code")], "four spaces in is not a heading")
    }

    private static func skipsRulesCommentsAndLoneTags() throws {
        let notes = """
            <!-- Notes for the
            next release go here. -->
            Before <!-- inline --> after
            ---
            * * *
            <details>
            <summary>
            - inside
            </details>

            Title
            ===
            """
        try expectEqual(Notes.blocks(from: notes), [
            .paragraph("Before  after"),
            .listItem(depth: 0, number: nil, text: "inside"),
            .paragraph("Title"),
        ], "comments, rules, lone HTML tags and setext underlines don't show")
    }

    private static func readsQuotesAndLineEndings() throws {
        try expectEqual(Notes.blocks(from: "> quoted\n> > more"), [.paragraph("quoted more")], "a quote reads as its text")
        try expectEqual(
            Notes.blocks(from: "### New\r\n- a\r\n- b\r\n"),
            [.heading(level: 3, text: "New"), .listItem(depth: 0, number: nil, text: "a"), .listItem(depth: 0, number: nil, text: "b")],
            "CRLF line endings read the same"
        )
        try expectEqual(Notes.blocks(from: "one\ntwo\n\nthree"), [.paragraph("one two"), .paragraph("three")], "a blank line separates paragraphs")
    }

    // MARK: - Links

    private static func shortensBareURLs() throws {
        let cases: [(String, String)] = [
            ("https://github.com/gug007/voice-to-text/pull/37", "#37"),
            ("https://github.com/gug007/voice-to-text/pull/37/files", "#37"),
            ("https://github.com/gug007/voice-to-text/issues/12", "#12"),
            ("https://github.com/gug007/voice-to-text/compare/v0.3.18...v0.3.19", "v0.3.18…v0.3.19"),
            ("https://github.com/gug007/voice-to-text/releases/tag/v0.3.19", "v0.3.19"),
            ("https://github.com/gug007/voice-to-text/commit/0123bb0abcdef1234", "0123bb0"),
            ("https://github.com/gug007/voice-to-text", "github.com/gug007/voice-to-text"),
            ("https://www.example.com/", "example.com"),
            ("https://example.com/a/very/long/path/that/goes/on/and/on/for/ever/and/ever", "example.com/a/very/long/path/that/goes/on/and/o…"),
        ]
        for (url, label) in cases {
            try expectEqual(Notes.label(for: url), label, "label for \(url)")
        }
        try expect(Notes.label(for: "https://example.com/a/very/long/path/that/goes/on/and/on/for/ever").count <= 48, "long labels are capped")

        try expectEqual(
            Notes.linkify("See https://example.com/docs. Then <https://github.com/o/r/pull/5>, or (https://github.com/o/r/issues/6)."),
            "See [example.com/docs](https://example.com/docs). Then [#5](https://github.com/o/r/pull/5), or ([#6](https://github.com/o/r/issues/6)).",
            "bare and angle-bracket URLs become links, sentence punctuation stays outside"
        )
        try expectEqual(
            Notes.linkify("**https://example.com/x**"),
            "**[example.com/x](https://example.com/x)**",
            "emphasis markers around a URL aren't part of it"
        )
        try expectEqual(
            Notes.blocks(from: "* @someone made their first contribution in https://github.com/o/r/pull/12"),
            [.listItem(depth: 0, number: nil, text: "@someone made their first contribution in [#12](https://github.com/o/r/pull/12)")],
            "a New Contributors line keeps its words and shortens its link"
        )
    }

    private static func keepsWrittenLinksAndCode() throws {
        let line = "Read [the guide](https://example.com/guide \"Guide\") and run `curl https://example.com/install`."
        try expectEqual(Notes.linkify(line), line, "written links and code spans are left as they are")
    }

    private static func keepsOnlyWebLinks() throws {
        let text = Notes.inline("[web](https://example.com) [file](file:///etc/hosts) [js](javascript:alert(1)) [app](x-apple.systempreferences:com.apple.preference)")
        let links = text.runs.compactMap { $0.link?.absoluteString }
        try expectEqual(links, ["https://example.com"], "only http(s) links survive")
        try expectEqual(String(text.characters), "web file js app", "a dropped link keeps its text")

        let strong = Notes.inline("a **b** `c`")
        try expect(
            strong.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true },
            "strong emphasis comes through for the view to style"
        )
        try expectEqual(Notes.plain("a **b** `c` [d](https://e.com)"), "a b c d", "plain text drops the markup")
    }

    private static func writesPlainText() throws {
        let section = """
            ### New
            - One.
              - Nested.
            1. First.

            A closing line.

            ### Fixed
            - Two.
            """
        try expectEqual(
            Notes.plainText(from: section),
            "New\n• One.\n  • Nested.\n1. First.\n\nA closing line.\n\nFixed\n• Two.",
            "plain text puts groups apart and marks items"
        )
    }

    // MARK: - CHANGELOG.md and its extraction script

    private static let script = FileManager.default.currentDirectoryPath + "/scripts/changelog-section.sh"
    private static let changelog = FileManager.default.currentDirectoryPath + "/CHANGELOG.md"

    private static func extract(_ version: String, from path: String, stdin: String? = nil) throws -> (status: Int32, out: String, err: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, version, path]
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let input = Pipe()
        process.standardInput = input
        try process.run()
        if let stdin { input.fileHandleForWriting.write(Data(stdin.utf8)) }
        try input.fileHandleForWriting.close()
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }

    private static func extractsChangelogSections() throws {
        try expect(FileManager.default.fileExists(atPath: script), "run from the repo root: no \(script)")
        let sample = """
            # Changelog

            <!-- How this file is used. -->

            ## Unreleased

            <!-- Add notes here. -->

            ## 0.3.19 — 2026-12-08

            ### New
            - Screen recording.
            <!-- a note
            over two lines -->

            ### Fixed
            - A fix.

            ## [0.3.18] — 2026-11-30

            - Bracketed.

            ## v0.3.1 — 2026-10-20
            - Prefix of 0.3.19, and v-prefixed.

            ## 0.3.0 — 2026-10-20

            <!-- nothing yet -->

            """
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("release-notes-harness-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("CHANGELOG.md").path
        try sample.write(toFile: file, atomically: true, encoding: .utf8)

        let present = try extract("0.3.19", from: file)
        try expectEqual(present.status, 0, "a present version extracts: \(present.err)")
        try expectEqual(present.out, "### New\n- Screen recording.\n\n### Fixed\n- A fix.\n", "the section's body, without its heading, comments or edge blank lines")

        try expectEqual(try extract("v0.3.19", from: file).out, present.out, "a v-prefixed version reads the same section")
        try expectEqual(try extract("0.3.18", from: file).out, "- Bracketed.\n", "a bracketed version heading is found")
        try expectEqual(try extract("0.3.1", from: file).out, "- Prefix of 0.3.19, and v-prefixed.\n", "0.3.1 is its own section, not 0.3.19's")

        let missing = try extract("0.3.20", from: file)
        try expectEqual(missing.status, 1, "a missing version fails")
        try expectEqual(missing.out, "", "and prints no notes")
        try expect(missing.err.contains("no \"## 0.3.20\" section"), "and says why: \(missing.err)")

        let empty = try extract("0.3.0", from: file)
        try expectEqual(empty.status, 1, "a section with only a comment fails")
        try expect(empty.err.contains("is empty"), "and says it's empty: \(empty.err)")

        try expectEqual(try extract("Unreleased", from: file).status, 1, "an empty Unreleased section counts as empty")

        let piped = try extract("0.3.19", from: "-", stdin: sample)
        try expectEqual(piped.out, present.out, "\"-\" reads the changelog from stdin, as release.sh pipes it")

        try expectEqual(try extract("0.3.19", from: dir.appendingPathComponent("nope.md").path).status, 1, "a missing file fails")

        try expectEqual(Notes.blocks(from: present.out), [
            .heading(level: 3, text: "New"),
            .listItem(depth: 0, number: nil, text: "Screen recording."),
            .heading(level: 3, text: "Fixed"),
            .listItem(depth: 0, number: nil, text: "A fix."),
        ], "what the workflow publishes is what the pane reads")
    }

    /// Every released version's section in the real CHANGELOG.md extracts,
    /// newest first, grouped only under New / Improved / Fixed in that order.
    private static func theChangelogKeepsItsShape() throws {
        guard let text = try? String(contentsOfFile: changelog, encoding: .utf8) else {
            throw ReleaseNotesHarnessFailure(description: "run from the repo root: no \(changelog)")
        }
        let headings = text.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }
        try expectEqual(headings.first, "## Unreleased", "the first section is Unreleased")

        let versionHeading = try NSRegularExpression(pattern: #"^## (\d+)\.(\d+)\.(\d+) — (\d{4}-\d{2}-\d{2})$"#)
        var previous: (version: [Int], date: String)?
        let groups = ["New", "Improved", "Fixed"]
        for heading in headings.dropFirst() {
            let ns = heading as NSString
            guard let match = versionHeading.firstMatch(in: heading, range: NSRange(location: 0, length: ns.length)) else {
                throw ReleaseNotesHarnessFailure(description: "version heading isn't \"## x.y.z — yyyy-mm-dd\": \(heading)")
            }
            let version = (1...3).map { Int(ns.substring(with: match.range(at: $0)))! }
            let date = ns.substring(with: match.range(at: 4))
            if let previous {
                try expect(version.lexicographicallyPrecedes(previous.version), "versions run newest first: \(heading)")
                try expect(date <= previous.date, "dates run newest first: \(heading)")
            }
            previous = (version, date)

            let name = version.map(String.init).joined(separator: ".")
            let section = try extract(name, from: changelog)
            try expectEqual(section.status, 0, "\(name) extracts: \(section.err)")
            let blocks = Notes.blocks(from: section.out)
            let titles = blocks.compactMap { block -> String? in
                if case .heading(let level, let title) = block, level == 3 { return title }
                return nil
            }
            try expect(!titles.isEmpty, "\(name) has at least one group")
            try expect(titles.allSatisfy(groups.contains), "\(name) groups only under New / Improved / Fixed: \(titles)")
            try expectEqual(titles, groups.filter(titles.contains), "\(name) keeps New, Improved, Fixed in that order")
            try expect(blocks.contains { if case .listItem = $0 { return true } else { return false } }, "\(name) has items")
            try expect(!section.out.contains("http"), "\(name) has no raw URLs")
        }
        try expect(previous != nil, "the changelog has released versions")
    }
}
