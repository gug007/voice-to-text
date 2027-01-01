import Carbon.HIToolbox
import Foundation
import NaturalLanguage

/// The languages this user plausibly dictates in, as lowercase ISO 639
/// codes — what decides which model on this Mac a refused cloud take is
/// offered to (`DictationTakePolicy.localFallback`).
///
/// A failed take has no transcript to detect a language from, and the cloud
/// never answered, so the signal comes from around it, best first. A
/// `decoder.language` default, when set, is the user saying outright what
/// they speak, and is the only answer. Next, what they have actually
/// dictated: the languages of their recent dictations in History. Only when
/// History has too little to go on, the Mac's settings — the languages macOS
/// is set to show and the ones the user has keyboards for. Those are a guess
/// that over-counts: an Armenian keyboard kept for the odd message, or a
/// second menu language, says little about what someone dictates, so a guess
/// also names the one language it is sure of (`Reading.primary`), and the
/// policy keeps a model on this Mac that knows it ahead of a download.
nonisolated enum SpokenLanguages {
    /// `UserDefaults` key the engines read as their forced language
    /// (`TranscriptionDecoderOptions.language`).
    static let overrideDefaultsKey = "decoder.language"

    /// How many of the most recent dictations with a real transcript are read.
    /// Enough for a second language used now and then to show, recent enough
    /// to follow a user who has moved on from one.
    static let recentDictationsRead = 30
    /// Below this many characters a transcript says too little about its
    /// language — "OK, thanks" reads as half the languages that use Latin
    /// script — and is skipped.
    static let minimumDetectedCharacters = 20
    /// The recognizer's probability a transcript's language needs to count.
    static let minimumConfidence = 0.5
    /// Fewer usable dictations than this is no signal: the Mac's settings
    /// answer instead.
    static let minimumDetections = 3
    /// The share of usable dictations a language needs to count as one the
    /// user dictates in — and never fewer than `minimumDetectionsPerLanguage`,
    /// so one misread transcript can't add a language.
    static let minimumShare = 0.1
    static let minimumDetectionsPerLanguage = 2

    /// The languages, and how far to trust them.
    struct Reading: Equatable, Sendable {
        /// Every language the user is taken to dictate in. Empty when nothing
        /// is known, which the policy reads as covered.
        let languages: Set<String>
        /// The one language a guess from the Mac's settings is sure of — the
        /// first preferred language. nil when the user said (the override) or
        /// showed (History) what they dictate: then every language counts.
        let primary: String?
    }

    /// One recent dictation, as History holds it. `id` keys the detection
    /// cache, so each transcript is only read once.
    struct Dictation: Sendable {
        let id: UUID
        let text: String
    }

    /// The reading for this Mac right now, from the user's most recent
    /// dictations (newest first, real transcripts only, at most
    /// `recentDictationsRead`). Main actor because the Text Input Sources API
    /// is only safe there. Cheap enough to ask from a view's body: each
    /// transcript's language is detected once and kept, and the keyboards
    /// are read once and kept until the user changes them.
    @MainActor
    static func current(recentDictations: [Dictation]) -> Reading {
        let override = UserDefaults.standard.string(forKey: overrideDefaultsKey)
        let isOverridden = override.flatMap(primarySubtag) != nil
        let dictated = isOverridden ? [] : dominantLanguages(detectedLanguages(in: recentDictations))
        let needsSettings = !isOverridden && dictated.isEmpty
        return resolve(
            override: override,
            dictatedLanguages: dictated,
            preferredLanguages: needsSettings ? Locale.preferredLanguages : [],
            inputSourceLanguages: needsSettings ? enabledInputSourceLanguages() : []
        )
    }

    /// The pure rule behind `current()`: a valid override alone; else the
    /// languages the user dictates in (`dominantLanguages`); else the union of
    /// the preferred languages and the input sources' languages, with the
    /// first preferred language as the one a guess is sure of. Each is reduced
    /// to its primary subtag ("zh-Hans-CN" → "zh"). An override that isn't a
    /// language code is ignored rather than trusted — the engines drop it the
    /// same way — so a typo can't empty the set.
    static func resolve(
        override: String?,
        dictatedLanguages: Set<String>,
        preferredLanguages: [String],
        inputSourceLanguages: [String]
    ) -> Reading {
        if let forced = override.flatMap(primarySubtag) {
            return Reading(languages: [forced], primary: nil)
        }
        if !dictatedLanguages.isEmpty {
            return Reading(languages: dictatedLanguages, primary: nil)
        }
        let preferred = preferredLanguages.compactMap(primarySubtag)
        return Reading(
            languages: Set(preferred + inputSourceLanguages.compactMap(primarySubtag)),
            primary: preferred.first
        )
    }

    // MARK: - A language the model doesn't know

    /// A language the user dictates in that a model doesn't know, and what
    /// says they do.
    struct Unheard: Equatable, Sendable {
        enum Source: Equatable, Sendable {
            /// General → Language.
            case setting
            case dictations
            /// The first of the Mac's languages.
            case mac
        }

        let code: String
        let source: Source

        /// "Parakeet TDT v3 doesn’t know Japanese, this Mac’s language."
        func sentence(modelName: String, locale: Locale = .current) -> String {
            let language = SpokenLanguages.localizedName(code, locale: locale)
            let reason = switch source {
            case .setting: "the language you set"
            case .dictations: "a language you dictate in"
            case .mac: "this Mac’s language"
            }
            return "\(modelName) doesn’t know \(language), \(reason)."
        }
    }

    /// The user's language that a model doesn't know, or nil when it knows
    /// them; `modelKnows` is asked with a primary subtag.
    ///
    /// `dictatedLanguages` must come only from dictations written by a model
    /// that knows `macLanguage`. One that doesn't writes something in a
    /// language it does know whatever is said to it, so Japanese dictated to
    /// Parakeet reads as European text, and would pass for proof that nothing
    /// is wrong. Without that proof the Mac's own first language decides; its
    /// other languages and its keyboards say too little to warn over.
    static func unheard(
        override: String?,
        dictatedLanguages: Set<String>,
        macLanguage: String?,
        modelKnows: (String) -> Bool
    ) -> Unheard? {
        let mac = macLanguage.flatMap(primarySubtag)
        if let forced = override.flatMap(primarySubtag) {
            return modelKnows(forced) ? nil : Unheard(code: forced, source: .setting)
        }
        if !dictatedLanguages.isEmpty {
            let missing = dictatedLanguages.filter { !modelKnows($0) }
            if let mac, missing.contains(mac) { return Unheard(code: mac, source: .mac) }
            return missing.min().map { Unheard(code: $0, source: .dictations) }
        }
        return mac.flatMap { modelKnows($0) ? nil : Unheard(code: $0, source: .mac) }
    }

    /// The codes `code`'s language goes by: macOS has its own for the two
    /// written forms of Norwegian and for Filipino.
    static func codes(sameLanguageAs code: String) -> Set<String> {
        switch code {
        case "nb", "nn", "no": ["nb", "nn", "no"]
        case "fil", "tl": ["fil", "tl"]
        default: [code]
        }
    }

    /// `dominantLanguages` of these dictations, each read once and kept, like
    /// `current(recentDictations:)`'s.
    @MainActor
    static func dictatedLanguages(in dictations: [Dictation]) -> Set<String> {
        dominantLanguages(detectedLanguages(in: dictations))
    }

    /// The languages a user dictates in, from the language detected in each
    /// of their recent dictations: every one seen in at least `minimumShare`
    /// of them, and at least `minimumDetectionsPerLanguage` times. Empty —
    /// no signal — with fewer than `minimumDetections` to go on.
    static func dominantLanguages(_ detected: [String]) -> Set<String> {
        guard detected.count >= minimumDetections else { return [] }
        let counts = Dictionary(detected.map { ($0, 1) }, uniquingKeysWith: +)
        let needed = max(
            minimumDetectionsPerLanguage,
            Int((Double(detected.count) * minimumShare).rounded(.up))
        )
        return Set(counts.filter { $0.value >= needed }.keys)
    }

    /// The language a transcript is written in, as a primary subtag, or nil
    /// when it is too short or the recognizer isn't sure.
    static func detectedLanguage(of text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumDetectedCharacters else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).max(by: { $0.value < $1.value }),
              best.key != .undetermined,
              best.value >= minimumConfidence else {
            return nil
        }
        return primarySubtag(best.key.rawValue)
    }

    /// Each transcript's detected language, by id, with the length it was
    /// read at — a transcript regenerated since is read again. Holds only the
    /// last window asked about.
    @MainActor
    private static var detections: [UUID: (length: Int, language: String?)] = [:]

    @MainActor
    private static func detectedLanguages(in dictations: [Dictation]) -> [String] {
        var window: [UUID: (length: Int, language: String?)] = [:]
        let languages = dictations.compactMap { dictation -> String? in
            let length = dictation.text.utf8.count
            let language: String?
            if let cached = detections[dictation.id], cached.length == length {
                language = cached.language
            } else {
                language = detectedLanguage(of: dictation.text)
            }
            window[dictation.id] = (length, language)
            return language
        }
        detections = window
        return languages
    }

    // MARK: - The Language setting

    /// Whisper's languages as ISO 639-1 codes: what Settings → General →
    /// Language offers for a model with no list of its own
    /// (`ModelDescriptor.languageCodes` nil). Whisper's 99 less the three the
    /// OpenAI and Groq models' code check (`OpenAIModelCapabilities
    /// .validatedLanguageCode`) would quietly drop: Hawaiian and Javanese,
    /// whose Whisper codes ("haw", "jw") aren't ISO 639-1, and Tagalog, whose
    /// "tl" is missing from the ISO table the check reads.
    static let whisperLanguageCodes = [
        "en", "zh", "de", "es", "ru", "ko", "fr", "ja", "pt", "tr", "pl", "ca", "nl",
        "ar", "sv", "it", "id", "hi", "fi", "vi", "he", "uk", "el", "ms", "cs", "ro",
        "da", "hu", "ta", "no", "th", "ur", "hr", "bg", "lt", "la", "mi", "ml", "cy",
        "sk", "te", "fa", "lv", "bn", "sr", "az", "sl", "kn", "et", "mk", "br", "eu",
        "is", "hy", "ne", "mn", "bs", "kk", "sq", "sw", "gl", "mr", "pa", "si", "km",
        "sn", "yo", "so", "af", "oc", "ka", "be", "tg", "sd", "gu", "am", "yi", "lo",
        "uz", "fo", "ht", "ps", "tk", "nn", "mt", "sa", "lb", "my", "bo", "mg",
        "as", "tt", "ln", "ha", "ba", "su",
    ]

    /// The languages the Language setting offers for a model: its own
    /// (`modelLanguages`), or Whisper's. The user's own languages come first,
    /// in the order of `preferredLanguages` (the Mac's, as BCP 47 tags), then
    /// the rest by their names in themselves.
    static func choices(modelLanguages: Set<String>?, preferredLanguages: [String]) -> [String] {
        let offered = modelLanguages.map { Array($0) } ?? whisperLanguageCodes
        var first: [String] = []
        for code in preferredLanguages.compactMap(primarySubtag) where offered.contains(code) && !first.contains(code) {
            first.append(code)
        }
        let rest = offered
            .filter { !first.contains($0) }
            .map { (code: $0, name: endonym($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(\.code)
        return first + rest
    }

    /// A language's name in itself, as a menu item starts it: "Deutsch",
    /// "Español", "Русский". The code when the system has no name for it.
    static func endonym(_ code: String) -> String {
        name(of: code, in: Locale(identifier: code))
    }

    /// A language's name in the user's language: "German" on an English Mac.
    static func localizedName(_ code: String, locale: Locale = .current) -> String {
        name(of: code, in: locale)
    }

    private static func name(of code: String, in locale: Locale) -> String {
        guard let name = locale.localizedString(forLanguageCode: code), let initial = name.first else {
            return code
        }
        return String(initial).uppercased(with: locale) + name.dropFirst()
    }

    /// The language part of a BCP 47 tag or a locale identifier, lowercased:
    /// "en-US" → "en", "pt_BR" → "pt", "yue-Hant" → "yue". nil for anything
    /// that isn't two or three ASCII letters.
    static func primarySubtag(_ identifier: String) -> String? {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.split(whereSeparator: { $0 == "-" || $0 == "_" }).first else {
            return nil
        }
        let code = first.lowercased()
        guard (2...3).contains(code.count), code.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return nil
        }
        return code
    }

    /// `enabledInputSourceLanguages()` as last read, until the user enables
    /// or removes a keyboard.
    @MainActor
    private static var cachedInputSourceLanguages: [String]?
    @MainActor
    private static var observesInputSourceChanges = false

    /// The intended language of each enabled keyboard layout and input mode.
    /// A source lists every language it can type, but only the first is the
    /// one it is for — the U.S. layout can type French, which says nothing
    /// about whether its owner speaks it. Empty if the API returns nothing,
    /// which leaves the preferred languages to answer alone. Kept until the
    /// system says the enabled sources changed.
    @MainActor
    private static func enabledInputSourceLanguages() -> [String] {
        if let cachedInputSourceLanguages { return cachedInputSourceLanguages }
        if !observesInputSourceChanges {
            observesInputSourceChanges = true
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated { cachedInputSourceLanguages = nil }
            }
        }
        let languages = readInputSourceLanguages()
        cachedInputSourceLanguages = languages
        return languages
    }

    @MainActor
    private static func readInputSourceLanguages() -> [String] {
        let filter = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
            return []
        }
        return list.compactMap { source in
            guard isSelectable(source),
                  let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else {
                return nil
            }
            let languages = Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String]
            return languages?.first
        }
    }

    /// Only sources the user can switch to: an input method's container
    /// (Japanese's, say) is listed beside its modes but isn't one.
    @MainActor
    private static func isSelectable(_ source: TISInputSource) -> Bool {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsSelectCapable) else {
            return false
        }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue())
    }
}
