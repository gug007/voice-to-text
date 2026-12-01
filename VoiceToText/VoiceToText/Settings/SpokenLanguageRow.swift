import SwiftUI

/// The language dictation is transcribed in: Auto-detect, or one the
/// dictation model knows. Backed by `decoder.language`
/// (`SpokenLanguages.overrideDefaultsKey`), which the engines read at the
/// start of every take and conversation — so a change applies from the next
/// one. Auto-detect removes the key. Set, it is also the language
/// `SpokenLanguages` takes the user to speak when it picks a model on this
/// Mac for a refused cloud take.
///
/// Short takes are where detection goes wrong — a few words read as half the
/// languages that share a script — and someone who dictates in two languages
/// had no way to stop it. Not every engine takes a language
/// (`ModelDescriptor.takesSpokenLanguage`); for one that doesn't the caption
/// says so, rather than leave a setting that looks like it works.
struct SpokenLanguageRow: View {
    /// Read once and written only here. Not `@AppStorage`: its key contains
    /// dots (see `MicrophoneRow`).
    @State private var stored = Self.readStored()
    private var registry: ModelRegistry { .shared }

    var body: some View {
        let model = registry.activeModel
        SettingsRow("Language", caption: caption(for: model)) {
            MinimalDropdown(
                selection: Binding(get: { stored }, set: { select($0) }),
                sections: sections(for: model),
                title: "Language",
                tooltip: "The language dictation is transcribed in"
            )
        }
    }

    private func sections(for model: ModelDescriptor?) -> [DropdownSection<String?>] {
        let languages = Self.languageItems(for: model?.languageCodes)
        var sections = [DropdownSection<String?>(items: [DropdownItem(value: nil, title: "Auto-detect")])]
        // A language set for an earlier model stays listed, so the closed
        // control shows what is set rather than a placeholder.
        if let stored, !languages.contains(where: { $0.value == stored }) {
            let note = model.map { "Not one of \($0.sectionedDisplayName)’s languages" }
            sections.append(DropdownSection(items: [Self.item(stored, caption: note)]))
        }
        let header = model.map { "\($0.sectionedDisplayName) · \(languages.count) languages" } ?? "Languages"
        sections.append(DropdownSection(header: header, items: languages))
        return sections
    }

    /// What the menu's language list was built for: naming a hundred
    /// languages twice over is a few hundred ICU lookups, so the list is
    /// kept until the model's languages or the Mac's change.
    private struct LanguageListKey: Equatable {
        let modelLanguages: Set<String>?
        let preferredLanguages: [String]
        let locale: String
    }

    private static var cachedLanguageItems: (key: LanguageListKey, items: [DropdownItem<String?>])?

    private static func languageItems(for modelLanguages: Set<String>?) -> [DropdownItem<String?>] {
        let key = LanguageListKey(
            modelLanguages: modelLanguages,
            preferredLanguages: Locale.preferredLanguages,
            locale: Locale.current.identifier
        )
        if let cached = cachedLanguageItems, cached.key == key { return cached.items }
        let items = SpokenLanguages.choices(modelLanguages: modelLanguages, preferredLanguages: key.preferredLanguages)
            .map { item($0) }
        cachedLanguageItems = (key, items)
        return items
    }

    /// The language's name in itself, with the user's name for it beneath
    /// when the two differ: "Deutsch", then "German".
    private static func item(_ code: String, caption: String? = nil) -> DropdownItem<String?> {
        let title = SpokenLanguages.endonym(code)
        let localized = SpokenLanguages.localizedName(code)
        return DropdownItem(value: code, title: title, detail: localized == title ? nil : localized, caption: caption)
    }

    private func caption(for model: ModelDescriptor?) -> String {
        if let model, !model.takesSpokenLanguage {
            return "\(model.sectionedDisplayName) detects the language itself and doesn’t use this."
        }
        guard let stored else { return "Pick one if short takes come back in the wrong language." }
        let name = SpokenLanguages.localizedName(stored)
        if let model, let known = model.languageCodes, !known.contains(stored) {
            return "\(model.sectionedDisplayName) doesn’t list \(name) among its languages."
        }
        return "Takes are transcribed as \(name)."
    }

    private func select(_ code: String?) {
        guard code != stored else { return }
        if let code {
            UserDefaults.standard.set(code, forKey: SpokenLanguages.overrideDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: SpokenLanguages.overrideDefaultsKey)
        }
        stored = code
    }

    /// The set language as a code ("en-US" reads as "en"), or nil for
    /// Auto-detect.
    private static func readStored() -> String? {
        UserDefaults.standard.string(forKey: SpokenLanguages.overrideDefaultsKey)
            .flatMap(SpokenLanguages.primarySubtag)
    }
}
