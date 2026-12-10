import SwiftUI

/// A release's notes in the Updates pane, read by `ReleaseNotes`: headings in
/// the small header register, items as a hanging-indent list, paragraphs as
/// caption copy. Long notes stop at `maxHeight` and scroll, fading out at the
/// bottom edge so it's clear there is more.
struct ReleaseNotesView: View {
    /// A release's notes read into blocks and styled, once per notes text:
    /// the parse and `AttributedString(markdown:)` per block are too much
    /// work for every pass of the pane that shows them.
    struct Content {
        /// The Markdown they were read from.
        let notes: String
        fileprivate let blocks: [ReleaseNotes.Block]
        /// Each block's text, styled; in step with `blocks`.
        fileprivate let styled: [AttributedString]

        init(notes: String) {
            self.notes = notes
            blocks = ReleaseNotes.blocks(from: notes)
            styled = blocks.map { block in
                switch block {
                case .heading(_, let text):
                    ReleaseNotesView.styled(text, strongFont: Typo.sidebarHeader)
                case .listItem(_, _, let text), .paragraph(let text):
                    ReleaseNotesView.styled(text, strongFont: Typo.captionMedium)
                }
            }
        }

        /// Nothing worth showing was left (see `ReleaseNotes.blocks(from:)`).
        var isEmpty: Bool { blocks.isEmpty }
    }

    let content: Content

    /// About thirteen caption lines: a typical release fits, a long one scrolls.
    static let maxHeight: CGFloat = 196

    @State private var contentHeight: CGFloat = 0

    private var overflows: Bool { contentHeight > Self.maxHeight }

    var body: some View {
        ScrollView {
            blockList
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    contentHeight = height
                }
                // Lets the last line scroll clear of the fade.
                .padding(.bottom, overflows ? Space.s6 : 0)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(contentHeight, 1), Self.maxHeight))
        .mask { fade }
        .tint(Palette.link)
    }

    private var blockList: some View {
        let blocks = content.blocks
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block, text: content.styled[index])
                    .padding(.top, index == 0 ? 0 : gap(before: block, after: blocks[index - 1]))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Wider above a heading, tight between a heading and its items and
    /// between items, in between elsewhere.
    private func gap(before block: ReleaseNotes.Block, after previous: ReleaseNotes.Block) -> CGFloat {
        if case .heading = block { return Space.s5 }
        return ReleaseNotes.startsGroup(block, after: previous) ? Space.s4 : Space.s2
    }

    /// `text` is the block's own, styled.
    @ViewBuilder
    private func blockView(_ block: ReleaseNotes.Block, text: AttributedString) -> some View {
        switch block {
        case .heading:
            NotesText(text)
                .font(Typo.sidebarHeader)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)

        case .listItem(let depth, let number, _):
            // The marker sits in its own column, so a wrapped line lines up
            // under the text, not under the bullet.
            HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                Text(number.map { "\($0)." } ?? "•")
                    .typo(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.inkFaint)
                    .frame(minWidth: Space.s4, alignment: .trailing)
                    .accessibilityHidden(number == nil)
                bodyText(text)
            }
            .padding(.leading, CGFloat(depth) * Space.s6)

        case .paragraph:
            bodyText(text)
        }
    }

    private func bodyText(_ text: AttributedString) -> some View {
        NotesText(text)
            .typo(.caption)
            .foregroundStyle(Palette.inkMuted)
    }

    /// The block's inline Markdown with the app's link colour, and strong
    /// emphasis as a heavier weight from the type scale rather than bold
    /// (which the scale leaves out).
    private static func styled(_ source: String, strongFont: Font) -> AttributedString {
        var text = ReleaseNotes.inline(source)
        for run in text.runs {
            if run.link != nil {
                text[run.range].foregroundColor = Palette.link
            }
            if let intent = run.inlinePresentationIntent, intent.contains(.stronglyEmphasized) {
                text[run.range].inlinePresentationIntent = intent.subtracting(.stronglyEmphasized)
                text[run.range].font = strongFont
            }
        }
        return text
    }

    @ViewBuilder
    private var fade: some View {
        if overflows {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Space.s6)
            }
        } else {
            Color.black
        }
    }
}

/// One block's text. Selectable, except where it carries a link: a selectable
/// `Text` can swallow the click a link needs, and the release page linked
/// under the notes has every word to copy.
private struct NotesText: View {
    let text: AttributedString

    init(_ text: AttributedString) { self.text = text }

    private var hasLink: Bool {
        text.runs.contains { $0.link != nil }
    }

    var body: some View {
        if hasLink {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

#if DEBUG
#Preview("Release notes") {
    ReleaseNotesView(content: .init(notes: """
        ### New
        - A short item.
        - A longer item that wraps onto a second line, to show the hanging indent lining up under the text.

        ### Fixed
        - An item with **strong** text, `code` and a link: https://github.com/gug007/voice-to-text/pull/37

        ## What's Changed
        * A generated item by @someone in https://github.com/gug007/voice-to-text/pull/36

        **Full Changelog**: https://github.com/gug007/voice-to-text/compare/v0.3.18...v0.3.19
        """))
        .padding(Space.s6)
        .frame(width: 480)
        .background(Palette.plate)
}
#endif
