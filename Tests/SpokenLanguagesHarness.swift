import Foundation

struct SpokenLanguagesHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw SpokenLanguagesHarnessFailure(description: message)
    }
}

@main
struct SpokenLanguagesHarness {
    @MainActor
    static func main() throws {
        try identifiersReduceToTheirLanguage()
        try aValidOverrideIsTheOnlyAnswer()
        try whatTheUserDictatesBeatsTheMacsSettings()
        try withoutHistoryMenusAndKeyboardsAreJoinedAndTheFirstMenuLanguageLeads()
        try onlyLanguagesSeenOftenEnoughCount()
        try transcriptsAreReadForTheirLanguage()
        try theOwnersMacPicksTheParakeetItHas()
        try theLiveReadingIsWellFormed()
        try theLanguageSettingOffersWhatTheModelKnows()
        try aLanguageTheModelDoesNotKnowIsNamed()
        try theUnheardLanguageIsSaidInWords()
        print("Spoken languages harness passed")
    }

    private static func unheard(
        by known: Set<String>, override: String? = nil, dictated: Set<String> = [], mac: String?
    ) -> SpokenLanguages.Unheard? {
        SpokenLanguages.unheard(override: override, dictatedLanguages: dictated, macLanguage: mac) {
            !known.isDisjoint(with: SpokenLanguages.codes(sameLanguageAs: $0))
        }
    }

    private static func aLanguageTheModelDoesNotKnowIsNamed() throws {
        let european: Set<String> = ["en", "de", "ru", "da", "no"]
        // With no dictation to go by (a model that doesn't know Japanese wrote
        // them all, so none counts), the Mac's language decides.
        try expect(unheard(by: european, mac: "ja-JP") == .init(code: "ja", source: .mac), "a Mac in Japanese counts by itself")
        try expect(unheard(by: european.union(["ja"]), mac: "ja-JP") == nil, "gone once the model knows it")
        try expect(unheard(by: european, mac: "en-GB") == nil, "a Mac in a language it knows says nothing")
        try expect(unheard(by: european, mac: nil) == nil, "no language to go by says nothing")
        try expect(unheard(by: european, mac: "nb-NO") == nil && unheard(by: european, mac: "nn") == nil, "macOS's two codes for Norwegian are \"no\"")
        try expect(SpokenLanguages.codes(sameLanguageAs: "fil").contains("tl"), "and Filipino is Tagalog")

        // Dictations a model that knows the Mac's language wrote do prove
        // what is spoken here.
        try expect(unheard(by: european, dictated: ["en"], mac: "ja-JP") == nil, "a Japanese Mac dictated to in English is fine")
        try expect(unheard(by: european, dictated: ["ja", "en"], mac: "ja-JP") == .init(code: "ja", source: .mac), "both: the Mac's is named")
        try expect(unheard(by: european, dictated: ["en", "hy"], mac: "en-US") == .init(code: "hy", source: .dictations), "another language they dictate in")

        // The Language setting is the last word, either way.
        try expect(unheard(by: european, override: "de", dictated: ["ja"], mac: "ja") == nil, "set to one it knows")
        try expect(unheard(by: european, override: "ja", dictated: ["en"], mac: "en") == .init(code: "ja", source: .setting), "set to one it doesn't")
    }

    private static func theUnheardLanguageIsSaidInWords() throws {
        let english = Locale(identifier: "en_US")
        func sentence(_ source: SpokenLanguages.Unheard.Source) -> String {
            SpokenLanguages.Unheard(code: "ja", source: source).sentence(modelName: "Parakeet TDT v3", locale: english)
        }
        try expect(sentence(.mac) == "Parakeet TDT v3 doesn’t know Japanese, this Mac’s language.", sentence(.mac))
        try expect(sentence(.dictations) == "Parakeet TDT v3 doesn’t know Japanese, a language you dictate in.", sentence(.dictations))
        try expect(sentence(.setting) == "Parakeet TDT v3 doesn’t know Japanese, the language you set.", sentence(.setting))
    }

    /// Every language the setting offers is a code each engine that takes a
    /// language accepts — two-letter ISO 639-1, which the OpenAI and Groq
    /// models validate against — and, written as the override, is read back
    /// as exactly that language for the local fallback.
    private static func theLanguageSettingOffersWhatTheModelKnows() throws {
        let whisper = SpokenLanguages.whisperLanguageCodes
        try expect(whisper.count == 96 && Set(whisper).count == 96, "Whisper's 99 less three, each once: \(whisper.count)")
        let iso = Set(Locale.LanguageCode.isoLanguageCodes.map(\.identifier))
        for code in whisper {
            try expect(code.count == 2 && code.allSatisfy { $0.isASCII && $0.isLowercase }, "\(code) is two lowercase letters")
            try expect(iso.contains(code), "\(code) is an ISO 639 code the cloud models accept")
            try expect(
                SpokenLanguages.resolve(override: code, dictatedLanguages: ["en"], preferredLanguages: [], inputSourceLanguages: [])
                    == SpokenLanguages.Reading(languages: [code], primary: nil),
                "\(code), set, is the one language the fallback reads"
            )
        }
        try expect(!whisper.contains("haw") && !whisper.contains("jw") && !whisper.contains("tl"), "codes the check would drop are left out")

        let parakeet: Set<String> = [
            "bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it",
            "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk",
        ]
        try expect(parakeet.isSubset(of: whisper), "Parakeet's languages are all Whisper's too")

        let forParakeet = SpokenLanguages.choices(modelLanguages: parakeet, preferredLanguages: ["en-AM", "hy-AM", "ru-AM"])
        try expect(Set(forParakeet) == parakeet && forParakeet.count == 25, "a model's own list, each once")
        try expect(Array(forParakeet.prefix(2)) == ["en", "ru"], "the user's languages it knows lead, in their order: \(forParakeet.prefix(3))")
        let rest = forParakeet.dropFirst(2).map(SpokenLanguages.endonym)
        try expect(
            zip(rest, rest.dropFirst()).allSatisfy { $0.localizedStandardCompare($1) != .orderedDescending },
            "the rest by their own names: \(rest)"
        )

        let forWhisper = SpokenLanguages.choices(modelLanguages: nil, preferredLanguages: ["de-DE", "de-AT", "en", "xx"])
        try expect(forWhisper.count == 96 && Array(forWhisper.prefix(2)) == ["de", "en"], "no list of its own means Whisper's, de and en first")

        try expect(SpokenLanguages.endonym("de") == "Deutsch", "German in itself")
        try expect(SpokenLanguages.endonym("es") == "Español", "a menu item starts with a capital")
        try expect(SpokenLanguages.localizedName("de", locale: Locale(identifier: "en_US")) == "German", "German in English")
    }

    private static func identifiersReduceToTheirLanguage() throws {
        let cases: [(String, String?)] = [
            ("en-US", "en"), ("ru", "ru"), ("pt_BR", "pt"), ("zh-Hans-CN", "zh"),
            ("yue-Hant", "yue"), (" DE ", "de"), ("", nil), ("auto", nil), ("e1", nil), ("english", nil),
        ]
        for (identifier, expected) in cases {
            let got = SpokenLanguages.primarySubtag(identifier)
            try expect(got == expected, "\"\(identifier)\" → \(String(describing: got)), expected \(String(describing: expected))")
        }
    }

    private static func resolve(
        override: String? = nil,
        dictated: Set<String> = [],
        preferred: [String],
        keyboards: [String]
    ) -> SpokenLanguages.Reading {
        SpokenLanguages.resolve(
            override: override,
            dictatedLanguages: dictated,
            preferredLanguages: preferred,
            inputSourceLanguages: keyboards
        )
    }

    private static func aValidOverrideIsTheOnlyAnswer() throws {
        try expect(
            resolve(override: "ja", dictated: ["en"], preferred: ["en-US"], keyboards: ["ru"])
                == .init(languages: ["ja"], primary: nil),
            "decoder.language alone decides, over History too"
        )
        try expect(
            resolve(override: "auto", preferred: ["en-US"], keyboards: ["ru"])
                == .init(languages: ["en", "ru"], primary: "en"),
            "an override that isn't a language is ignored, not trusted"
        )
    }

    private static func whatTheUserDictatesBeatsTheMacsSettings() throws {
        try expect(
            resolve(dictated: ["en", "ru"], preferred: ["en-AM", "hy-AM", "ru-AM"], keyboards: ["en", "hy", "ru"])
                == .init(languages: ["en", "ru"], primary: nil),
            "dictations in English and Russian answer, whatever the keyboards; every one of them counts"
        )
    }

    private static func withoutHistoryMenusAndKeyboardsAreJoinedAndTheFirstMenuLanguageLeads() throws {
        try expect(
            resolve(preferred: ["en-GB", "en-US"], keyboards: ["ru", "en"])
                == .init(languages: ["en", "ru"], primary: "en"),
            "English menus and a Russian keyboard: {en, ru}, sure of English"
        )
        try expect(
            resolve(preferred: ["en-AM", "hy-AM", "ru-AM"], keyboards: ["en", "hy", "ru"])
                == .init(languages: ["en", "hy", "ru"], primary: "en"),
            "the owner's settings alone: {en, hy, ru}, sure of English"
        )
        try expect(
            resolve(preferred: [], keyboards: []) == .init(languages: [], primary: nil),
            "nothing known is an empty set, which the policy reads as covered"
        )
    }

    private static func onlyLanguagesSeenOftenEnoughCount() throws {
        let repeated = { (language: String, times: Int) in Array(repeating: language, count: times) }
        try expect(
            SpokenLanguages.dominantLanguages(repeated("en", 20) + repeated("ru", 8)) == ["en", "ru"],
            "a second language dictated now and then counts"
        )
        try expect(
            SpokenLanguages.dominantLanguages(repeated("en", 28) + ["hy"]) == ["en"],
            "one misread transcript doesn't add a language"
        )
        try expect(
            SpokenLanguages.dominantLanguages(repeated("en", 27) + repeated("de", 2)) == ["en"],
            "nor do two among thirty, under a tenth"
        )
        try expect(
            SpokenLanguages.dominantLanguages(["en", "en"]).isEmpty,
            "two dictations are too few to go on"
        )
        try expect(
            SpokenLanguages.dominantLanguages(["en", "ru", "de"]).isEmpty,
            "three dictations that agree on nothing say nothing"
        )
        try expect(
            SpokenLanguages.dominantLanguages(["en", "en", "en"]) == ["en"],
            "three that agree are enough"
        )
    }

    private static func transcriptsAreReadForTheirLanguage() throws {
        let cases: [(String, String?)] = [
            ("Let's meet tomorrow at ten and go over the quarterly numbers together.", "en"),
            ("Давай встретимся завтра в десять и вместе обсудим квартальные цифры.", "ru"),
            ("Վաղը ժամը տասին հանդիպենք և միասին քննարկենք եռամսյակի թվերը։", "hy"),
            ("OK, thanks", nil),
            ("   ", nil),
        ]
        for (text, expected) in cases {
            let got = SpokenLanguages.detectedLanguage(of: text)
            try expect(got == expected, "\"\(text)\" → \(String(describing: got)), expected \(String(describing: expected))")
        }
    }

    /// The owner dictates in English and Russian, has an Armenian keyboard,
    /// and Parakeet installed: out of credit, Parakeet transcribes at once.
    private static func theOwnersMacPicksTheParakeetItHas() throws {
        let dictated = Array(repeating: "en", count: 22) + Array(repeating: "ru", count: 8)
        let reading = resolve(
            dictated: SpokenLanguages.dominantLanguages(dictated),
            preferred: ["en-AM", "hy-AM", "ru-AM"],
            keyboards: ["en", "hy", "ru"]
        )
        let parakeetLanguages: Set<String> = [
            "bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it",
            "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk",
        ]
        let candidates = [
            DictationTakePolicy.LocalCandidate(
                id: "parakeet-tdt-v3", isInstalled: true, languageCodes: parakeetLanguages, sizeMB: 470, autoPickable: true
            ),
            DictationTakePolicy.LocalCandidate(
                id: "whisper-large-v3-turbo", isInstalled: false, languageCodes: nil, sizeMB: 632, autoPickable: true
            ),
        ]
        let picked = DictationTakePolicy.localFallback(
            candidates: candidates,
            failedModelID: "openai-gpt-transcribe",
            spokenLanguages: reading.languages,
            primaryLanguage: reading.primary,
            canDownload: true
        )
        try expect(
            picked == .ready(id: "parakeet-tdt-v3", coversLanguages: true),
            "{en, ru} dictations with an Armenian keyboard pick the installed Parakeet, got \(String(describing: picked))"
        )
    }

    @MainActor
    private static func theLiveReadingIsWellFormed() throws {
        let live = SpokenLanguages.current(recentDictations: [])
        try expect(
            live.languages.allSatisfy { SpokenLanguages.primarySubtag($0) == $0 },
            "this Mac's reading is primary subtags only: \(live.languages.sorted())"
        )
        try expect(
            live.primary.map { live.languages.contains($0) } ?? true,
            "the primary language is one of the set"
        )
        try expect(SpokenLanguages.current(recentDictations: []) == live, "a second reading comes from the cache, unchanged")
    }
}
