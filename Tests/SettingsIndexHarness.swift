import Foundation

struct SettingsIndexHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw SettingsIndexHarnessFailure(description: message)
    }
}

private typealias Entry = SettingsIndex.Entry

private func titles(_ query: String, in entries: [Entry] = SettingsIndex.entries) -> [String] {
    SettingsIndex.search(query, in: entries).map(\.title)
}

private func ids(_ query: String) -> [String] {
    SettingsIndex.search(query).map(\.id)
}

/// The sidebar's settings search: which entries a query finds, and in what
/// order — exact title, then keyword, then caption. Run from the repo root:
/// it reads the panes' sources to check every anchor is still on screen.
@main
struct SettingsIndexHarness {
    static func main() throws {
        try theIndexIsWellFormed()
        try everyAnchorIsStillInThePanes()
        try titlesBeatKeywordsBeatCaptions()
        try matchingIgnoresCaseAndDiacritics()
        try everyTermOfAQueryMustMatch()
        try synonymsFindTheirSettings()
        try breadcrumbsReadPaneThenPath()
        try everyProviderHasItsKeyRow()
        try theMicrophoneHasItsRow()
        try emptyQueriesFindNothing()
        print("Settings index harness passed")
    }

    private static func theIndexIsWellFormed() throws {
        let entries = SettingsIndex.entries
        try expect(entries.count >= 40, "the index covers the panes' settings (\(entries.count) entries)")
        try expect(Set(entries.map(\.id)).count == entries.count, "entry ids are unique")
        for pane in SettingsIndex.Pane.allCases {
            try expect(entries.contains { $0.pane == pane }, "\(pane.title) has at least one entry")
        }
        for entry in entries {
            try expect(!entry.title.isEmpty, "\(entry.id) has a title")
            try expect(entry.keywords.allSatisfy { $0 == $0.lowercased() }, "\(entry.id)'s keywords are lowercase")
            try expect(entry.anchors.allSatisfy(SettingsIndex.anchorIDs.contains), "\(entry.id)'s anchors are indexed")
            if entry.disclosure != nil {
                try expect(!entry.path.isEmpty, "\(entry.id) names the disclosure that hides it")
            }
        }
        let hidden = entries.filter { $0.disclosure == SettingsIndex.Disclosure.recordingOptions }
        try expect(hidden.count == 6, "Recording Options hides six settings")
        try expect(hidden.allSatisfy { $0.breadcrumb == "Conversations › Recording Options" }, "each says it is under Recording Options")
        let callApps = entries.first { $0.id == "conversations.callPromptApps" }
        try expect(callApps?.breadcrumb == "Conversations › Recording Options", "the call apps are under Recording Options too")
        try expect(
            callApps?.anchors == ["Suggest recording for", "Suggest recording when a call starts"],
            "the call apps land on the switch above them while it is off"
        )
        let keepOriginal = entries.first { $0.id == "conversations.keepOriginal" }
        try expect(keepOriginal?.anchors == ["Keep original", "Remove silence"], "Keep original lands on Remove silence when it isn't shown")
        let longTakes = entries.first { $0.id == "general.longTakes" }
        try expect(longTakes?.anchors == ["Long means over", "Review before pasting"], "the long-take threshold lands on the review row when it isn't shown")
        let showInFinder = entries.first { $0.id == "history.showInFinder" }
        try expect(showInFinder?.anchors.isEmpty == true, "a menu item has no row to land on")
    }

    /// A result lands on its row by matching the index's copy of the row's
    /// title against the title on screen, so a reworded row would leave its
    /// result landing nowhere. Every anchor must still be written in the
    /// panes: a title as a string literal, an id through its constant.
    private static func everyAnchorIsStillInThePanes() throws {
        let root = FileManager.default.currentDirectoryPath
        var sources = ""
        for folder in ["VoiceToText/VoiceToText/Settings", "VoiceToText/VoiceToText/DesignSystem"] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: "\(root)/\(folder)")) ?? []
            // Not the index itself, which holds every title.
            for name in names.sorted() where name.hasSuffix(".swift") && name != "SettingsIndex.swift" {
                sources += try String(contentsOfFile: "\(root)/\(folder)/\(name)", encoding: .utf8) + "\n"
            }
        }
        try expect(sources.contains("SettingsRow("), "run from the repo root: no pane sources under \(root)")

        // Anchors that are ids, not titles, by the constant a pane carries.
        let constants = [
            SettingsIndex.Anchor.capture: "SettingsIndex.Anchor.capture",
            SettingsIndex.Anchor.reviewCard: "SettingsIndex.Anchor.reviewCard",
            SettingsIndex.Anchor.iPhoneApp: "SettingsIndex.Anchor.iPhoneApp",
            SettingsIndex.Anchor.tailscale: "SettingsIndex.Anchor.tailscale",
            SettingsIndex.Anchor.version: "SettingsIndex.Anchor.version",
            SettingsIndex.Anchor.vocabulary: "SettingsIndex.Anchor.vocabulary",
            SettingsIndex.Anchor.gpu: "SettingsIndex.Anchor.gpu",
        ]
        // Ids made from a row's own title or id: the maker, and that
        // argument as a literal.
        let makers = [
            (prefix: SettingsIndex.Anchor.inUse(""), call: "SettingsIndex.Anchor.inUse("),
            (prefix: SettingsIndex.Anchor.permission(""), call: "SettingsIndex.Anchor.permission("),
        ]

        for anchor in SettingsIndex.anchorIDs.sorted() {
            if let constant = constants[anchor] {
                try expect(sources.contains(constant), "no pane carries \(constant) (\"\(anchor)\")")
            } else if let maker = makers.first(where: { anchor.hasPrefix($0.prefix) }) {
                let argument = String(anchor.dropFirst(maker.prefix.count))
                try expect(sources.contains(maker.call), "no pane calls \(maker.call)…) for \"\(anchor)\"")
                try expect(sources.contains("\"\(argument)\""), "\"\(argument)\" (for \"\(anchor)\") isn't in the panes any more")
            } else {
                try expect(sources.contains("\"\(anchor)\""), "\"\(anchor)\" isn't in the panes any more: was the row renamed? Update SettingsIndex too")
            }
        }
    }

    private static func titlesBeatKeywordsBeatCaptions() throws {
        let entries = [
            Entry("caption", "Third", caption: "Mentions the widget in passing.", pane: .general),
            Entry("keyword", "Second", pane: .general, keywords: ["widget"]),
            Entry("title", "Widget", pane: .general),
            Entry("titleWord", "Big widget size", pane: .general),
            Entry("breadcrumb", "Fourth", pane: .general, path: ["Widget Options"]),
            Entry("midWord", "Fifth", caption: "Superwidgets.", pane: .general),
        ]
        try expect(
            titles("widget", in: entries) == ["Widget", "Second", "Big widget size", "Third", "Fourth", "Fifth"],
            "exact title, then keyword, then a title word, caption, breadcrumb and mid-word: \(titles("widget", in: entries))"
        )
        try expect(SettingsIndex.rank(of: entries[2], query: "widget") == .exactTitle, "an exact title ranks first")
        try expect(SettingsIndex.rank(of: entries[3], query: "big wid") == .titlePrefix, "a title prefix ranks second")
        try expect(SettingsIndex.rank(of: entries[1], query: "widg") == .keywords, "a keyword prefix counts as a keyword")
        try expect(SettingsIndex.rank(of: entries[5], query: "widget") == .anywhere, "a mid-word hit ranks last")
        try expect(SettingsIndex.rank(of: entries[0], query: "gadget") == nil, "an unmatched query finds nothing")

        // Ties keep index order.
        let twins = [
            Entry("a", "Alpha beta", pane: .general),
            Entry("b", "Beta alpha", pane: .general),
        ]
        try expect(titles("alpha", in: twins) == ["Alpha beta", "Beta alpha"], "a title prefix beats a later title word")
        try expect(titles("beta alpha", in: twins) == ["Beta alpha", "Alpha beta"], "the exact title beats the same words reordered")

        // On the real index.
        try expect(titles("remove silence").first == "Remove silence", "Remove silence by its title")
        try expect(titles("appearance").first == "Appearance", "Appearance by its title")
        try expect(ids("openai").first == "models.key.openAI", "OpenAI's own row before anything that mentions it")
    }

    private static func matchingIgnoresCaseAndDiacritics() throws {
        try expect(titles("MICROPHONE").first == "Microphone", "case doesn't matter")
        try expect(titles("Micrôphoné").first == "Microphone", "diacritics in the query don't matter")
        try expect(titles("langüage").first == "Language", "an umlaut folds away")
        let accented = [Entry("cafe", "Café mode", caption: "Résumé of the day.", pane: .general)]
        try expect(titles("cafe", in: accented) == ["Café mode"], "diacritics in a title don't matter")
        try expect(titles("CAFÉ MODE", in: accented) == ["Café mode"], "an accented, upper-case query matches exactly")
        try expect(SettingsIndex.rank(of: accented[0], query: "CAFÉ MODE") == .exactTitle, "folded, it is the exact title")
        try expect(titles("resume", in: accented) == ["Café mode"], "a caption's accents fold too")
        try expect(titles("whats new") .contains("Release notes"), "an apostrophe is ignored")
        try expect(SettingsIndex.normalized("  Café’s   MODE ") == "cafes mode", "normalising folds case, accents, apostrophes and spaces")
    }

    private static func everyTermOfAQueryMustMatch() throws {
        try expect(titles("launch login").first == "Launch at login", "two title words, skipping one")
        try expect(titles("login launch").first == "Launch at login", "in either order")
        let underOptions = SettingsIndex.search("recording options").prefix(5)
        try expect(
            underOptions.allSatisfy { $0.path == ["Recording Options"] },
            "a breadcrumb finds the settings under it first: \(underOptions.map(\.title))"
        )
        try expect(titles("conversation silence") == ["Remove silence"], "one term from the pane, one from the title")
        try expect(titles("dock menu") == ["Show in Dock"], "every term must match: \(titles("dock menu"))")
        try expect(titles("microphone teleport").isEmpty, "a term nothing has rules the entry out")
        try expect(titles("remove   SILENCE").first == "Remove silence", "extra spaces and case don't matter")
    }

    private static func synonymsFindTheirSettings() throws {
        for query in ["hotkey", "keyboard"] {
            let found = ids(query)
            try expect(found.first == "shortcut.dictation", "\"\(query)\" finds the dictation shortcut first: \(found)")
            try expect(found.contains("shortcut.conversation"), "\"\(query)\" finds the conversation shortcut")
        }
        try expect(ids("silence").first == "conversations.removeSilence", "\"silence\" finds Remove silence")
        for query in ["mic", "input"] {
            try expect(ids(query).first == "general.microphone", "\"\(query)\" finds the microphone setting first")
        }
        for query in ["api key", "API KEY", "openai"] {
            let found = SettingsIndex.search(query)
            try expect(found.first?.id == "models.key.openAI", "\"\(query)\" finds the OpenAI key first")
        }
        try expect(ids("api key").prefix(3) == ["models.key.openAI", "models.key.elevenLabs", "models.key.groq"], "\"api key\" finds every provider")
        try expect(ids("who said what").first == "models.key.elevenLabs", "speaker labels take an ElevenLabs key: \(ids("who said what"))")
        try expect(ids("cloud").prefix(3) == ["models.key.openAI", "models.key.elevenLabs", "models.key.groq"], "\"cloud\" finds the providers: \(ids("cloud"))")
        try expect(ids("phone").first == "iphone.app", "\"phone\" finds iPhone before Microphone")
        try expect(ids("phone").contains("general.microphone"), "\"phone\" still finds Microphone, mid-word")
        try expect(ids("dark").first == "general.appearance", "\"dark\" finds Appearance")
        try expect(ids("screen").first == "conversations.capture", "\"screen\" finds Screen + Audio")
        for query in ["slack", "never for", "Never for Slack", "zoom"] {
            try expect(ids(query).first == "conversations.callPromptApps", "\"\(query)\" finds the call apps first: \(ids(query))")
        }
        try expect(ids("threshold").first == "general.longTakes", "\"threshold\" finds the long-take row")
        try expect(ids("long takes").contains("general.longTakes"), "\"long takes\" finds the row, shown or not")
        try expect(ids("long takes").contains("general.review"), "\"long takes\" still finds the review setting")
    }

    private static func breadcrumbsReadPaneThenPath() throws {
        let removeSilence = SettingsIndex.entries.first { $0.id == "conversations.removeSilence" }
        try expect(removeSilence?.breadcrumb == "Conversations › Recording Options", "pane, then disclosure")
        let openSource = SettingsIndex.entries.first { $0.id == "updates.openSource" }
        try expect(openSource?.breadcrumb == "Updates", "a row in an untitled group names only its pane")
        try expect(SettingsIndex.Pane.meetings.title == "Conversations", "the meetings pane is titled Conversations")
        try expect(SettingsIndex.Pane.hotkey.title == "Shortcut", "the hotkey pane is titled Shortcut")
    }

    /// `SettingsReveal.revealKey(of:)` finds a provider's row by this id, and
    /// the row anchors itself by the provider's name.
    private static func everyProviderHasItsKeyRow() throws {
        for provider in CloudProvider.allCases {
            let entry = SettingsIndex.keyEntry(provider: provider.rawValue)
            try expect(entry?.pane == .models, "\(provider.displayName)'s key is in Models")
            try expect(entry?.anchors == [provider.displayName], "\(provider.displayName)'s key lands on its row")
            try expect(entry?.disclosure == SettingsIndex.Disclosure.cloudModels, "\(provider.displayName)'s row can be hidden by the Show menu")
        }
        try expect(SettingsIndex.keyEntry(provider: "nobody") == nil, "an unknown provider has no row")
    }

    /// The failure card's Check Microphone lands on it.
    private static func theMicrophoneHasItsRow() throws {
        let entry = SettingsIndex.microphone
        try expect(entry?.pane == .general, "the Microphone row is in General")
        try expect(entry?.anchors == ["Microphone"], "and is reached by its own title")
    }

    private static func emptyQueriesFindNothing() throws {
        for query in ["", " ", "\n\t "] {
            try expect(!SettingsIndex.isActive(query), "\"\(query)\" isn't a search")
            try expect(SettingsIndex.search(query).isEmpty, "\"\(query)\" lists nothing")
        }
        try expect(SettingsIndex.isActive(" a "), "one letter is a search")
    }
}
