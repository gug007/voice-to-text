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
/// (`ModelDescriptor.takesSpokenLanguage`); for one that doesn't the row says
/// so in words instead of a picker, unless conversations or the second shortcut
/// use a model that does: the language is theirs too, and has to stay in reach.
/// The stored language stays put and the picker comes back with a model that
/// uses it.
///
/// A dictation model that doesn't know the user's language at all
/// (`ModelRegistry.unheardLanguage`) writes nonsense whatever is set here, so
/// the row says that instead, with the way to another model, for as long as
/// it is true.
struct SpokenLanguageRow: View {
    /// Read once and written only here. Not `@AppStorage`: its key contains
    /// dots (see `MicrophoneRow`).
    @State private var stored = Self.readStored()
    private var registry: ModelRegistry { .shared }

    /// A model in use beside a dictation model that detects the language.
    private struct OtherUse {
        let model: ModelDescriptor
        /// "conversations, which use", to go before the model's name.
        let phrase: String
    }

    private var otherUse: OtherUse? {
        if let model = registry.conversationModel, model.takesSpokenLanguage {
            return OtherUse(model: model, phrase: "conversations, which use")
        }
        let hotkeys = HotkeyStore.shared
        if hotkeys.secondBinding != nil, let model = hotkeys.secondModelId.flatMap({ ModelCatalog.model(for: $0) }),
           model.takesSpokenLanguage {
            return OtherUse(model: model, phrase: "your second shortcut, which uses")
        }
        return nil
    }

    var body: some View {
        let dictation = registry.activeModel
        let detects = dictation.map { !$0.takesSpokenLanguage } ?? false
        let other = detects ? otherUse : nil
        let model = other?.model ?? dictation
        let warning = dictation.flatMap { dictation in
            registry.unheardLanguage(by: dictation)?.sentence(modelName: dictation.sectionedDisplayName)
        }
        if detects, other == nil, let warning {
            unheardRow(warning)
        } else {
            // With a picker the warning goes under it: the language may still
            // be another model's.
            SettingsRow("Language", caption: warning != nil && other == nil ? nil : caption(for: dictation, other: other)) {
                if detects, other == nil {
                    Text("Detected automatically")
                        .typo(.body)
                        .foregroundStyle(Palette.inkMuted)
                } else {
                    MinimalDropdown(
                        selection: Binding(get: { stored }, set: { select($0) }),
                        sections: sections(for: model),
                        title: "Language",
                        tooltip: other == nil
                            ? "The language dictation is transcribed in"
                            : "The language for models that don't detect it themselves"
                    )
                }
            } below: {
                if let warning {
                    WarningNote(message: warning) {
                        Spacer(minLength: Space.s5)
                        chooseModelButton
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    /// The warning where the caption goes, and the button where "Detected
    /// automatically" does.
    private func unheardRow(_ warning: String) -> some View {
        HStack(alignment: .center, spacing: Space.s6) {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("Language")
                    .typo(.body)
                    .foregroundStyle(Palette.ink)
                WarningNote(message: warning) {}
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            chooseModelButton
        }
        .settingsRowPadding()
        .accessibilityElement(children: .contain)
        .settingsAnchor("Language")
    }

    private var chooseModelButton: some View {
        Button("Choose a Model…") { SettingsRouter.shared.pendingSection = .models }
            .buttonTier(.secondary)
            .fixedSize()
            .help("Go to Models")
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

    private func caption(for model: ModelDescriptor?, other: OtherUse?) -> String {
        if let model, let other {
            return "\(model.sectionedDisplayName) detects the language itself. "
                + "This is for \(other.phrase) \(other.model.sectionedDisplayName)."
        }
        if let model, !model.takesSpokenLanguage {
            return Self.detectedCaption(for: model)
        }
        guard let stored else { return "Pick one if short takes come back in the wrong language." }
        let name = SpokenLanguages.localizedName(stored)
        if let model, let known = model.languageCodes, !known.contains(stored) {
            return "\(model.sectionedDisplayName) doesn’t list \(name) among its languages."
        }
        return "Takes are transcribed as \(name)."
    }

    /// "Parakeet TDT v3 hears 25 languages. To pin one, …", without the count
    /// for a model whose catalog entry has none. A live model names the live
    /// one on the same key that takes a language. "On this Mac" because one
    /// cloud model with Whisper in its name takes no language either.
    private static func detectedCaption(for model: ModelDescriptor) -> String {
        let name = model.sectionedDisplayName
        let sibling = ModelCatalog.all.first { $0.backend == model.backend && $0.isOffered && $0.takesSpokenLanguage }
        let choice = sibling.map { "\($0.sectionedDisplayName), or to a Whisper model" } ?? "a Whisper model"
        let advice = "To pin one, switch to \(choice) on this Mac."
        // "90+" stays "90+": it is all the provider says.
        let count = model.languageCodes.map { String($0.count) }
            ?? String(model.languages.prefix { $0.isNumber || $0 == "+" })
        guard !count.isEmpty else { return "\(name) detects the language itself. \(advice)" }
        return "\(name) hears \(count) languages. \(advice)"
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
