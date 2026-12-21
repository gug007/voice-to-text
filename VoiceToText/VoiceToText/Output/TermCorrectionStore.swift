import Foundation
import Observation

/// The user's corrections, how often each has fixed a transcript, the
/// vocabulary hinted to the model, and whether the review card offers to
/// remember the fixes made on it.
/// JSON-encoded into UserDefaults (same pattern as `ActionsStore`).
@Observable
@MainActor
final class TermCorrectionStore {
    static let shared = TermCorrectionStore()

    nonisolated private enum Keys {
        static let list = "corrections.list.v1"
        static let learnsFromEdits = "corrections.learnsFromEdits"
        static let usage = "corrections.usage.v1"
        static let hintsVocabulary = "corrections.hintsVocabulary"
        static let addedWords = "corrections.vocabulary.added"
        static let removedWords = "corrections.vocabulary.removed"
    }

    private(set) var corrections: [TermCorrection]

    /// How often each correction, by id, has changed a transcript. Every
    /// correction in the list has one. A removed correction's stays until
    /// the next launch, so Undo brings the correction back with its count.
    private(set) var usage: [UUID: TermCorrectionUsage]

    /// Whether fixing a term on the review card gets an offer to remember
    /// the fix. Corrections already in the list are made either way.
    var learnsFromEdits: Bool {
        didSet { UserDefaults.standard.set(learnsFromEdits, forKey: Keys.learnsFromEdits) }
    }

    /// Whether the engines that take a hint are sent `vocabulary`, and an
    /// app's words for its take (`TranscriptionDecoderOptions.vocabulary`).
    /// On by default: the words are the user's own fixes, and corrections
    /// still apply either way.
    var hintsVocabulary: Bool {
        didSet { UserDefaults.standard.set(hintsVocabulary, forKey: Keys.hintsVocabulary) }
    }

    /// Words the user added to the vocabulary themselves, as typed.
    private(set) var addedWords: [String]
    /// Words the user took out of the vocabulary that a correction would
    /// otherwise put in, as `TermCorrections.key`s.
    private(set) var removedWords: Set<String>

    /// The vocabulary as it stands, hinted or not: what each correction
    /// writes, then the words added by hand.
    private(set) var vocabulary: [String] = []
    /// `vocabulary` as `TermCorrections.key`s, to tell whether a word is in
    /// it whatever its case.
    private(set) var vocabularyKeys: Set<String> = []

    private init() {
        let defaults = UserDefaults.standard
        learnsFromEdits = defaults.object(forKey: Keys.learnsFromEdits) as? Bool ?? true
        hintsVocabulary = defaults.object(forKey: Keys.hintsVocabulary) as? Bool ?? true
        addedWords = defaults.stringArray(forKey: Keys.addedWords) ?? []
        removedWords = Set(defaults.stringArray(forKey: Keys.removedWords) ?? [])
        let stored = defaults.data(forKey: Keys.list)
        let list = Self.decodedList(stored)
        if list == nil, stored != nil {
            // Keep an unreadable blob recoverable by a future version
            // instead of overwriting it with the first correction stored.
            defaults.set(stored, forKey: Keys.list + ".unreadable-backup")
        }
        corrections = list ?? []
        // Counts of corrections removed since, Undo included, go; one that
        // predates counting starts its clock now.
        let ids = Set((list ?? []).map(\.id))
        let counted = defaults.data(forKey: Keys.usage)
            .flatMap { try? JSONDecoder().decode([String: TermCorrectionUsage].self, from: $0) } ?? [:]
        usage = Dictionary(uniqueKeysWithValues: counted.compactMap { key, value in
            UUID(uuidString: key).flatMap { ids.contains($0) ? ($0, value) : nil }
        })
        if counted.count != usage.count || startCounting() {
            persistUsage()
        }
        refreshVocabulary()
    }

    /// What the user typed over on the review card would change in the
    /// list, for the card to ask about. Stores nothing. Nil when learning is
    /// off or nothing would change.
    func proposal(from edits: [TermEdit]) -> TermCorrectionLearner.Outcome? {
        guard learnsFromEdits, !edits.isEmpty else { return nil }
        let outcome = TermCorrectionLearner.propose(edits, to: corrections, isKnownWord: { KnownWords.contains($0) })
        return outcome.changes ? outcome : nil
    }

    /// Makes the change the user said yes to, in the list as it is now:
    /// Settings may have changed it while the card was asking.
    func accept(_ proposal: TermCorrectionLearner.Outcome) {
        set(proposal.applied(to: corrections))
    }

    /// Adds a correction typed into Settings under `id`, or changes the one
    /// that has it.
    func save(heard: String, replacement: String, id: UUID) {
        var saved = TermCorrection(id: id, heard: heard, replacement: replacement)
        guard saved.isUsable else { return }
        if let existing = corrections.first(where: { $0.id == id }) {
            // Edited by hand, it is the user's own from here on.
            saved.isLearned = existing.isLearned
                && existing.heard == saved.heard && existing.replacement == saved.replacement
            // The count was of the old mishearing; a new one starts afresh.
            if TermCorrections.key(existing.heard) != TermCorrections.key(saved.heard) {
                usage[id] = nil
            }
        }
        set(TermCorrections.placing(saved, in: corrections))
    }

    func remove(id: UUID) {
        set(corrections.filter { $0.id != id })
    }

    /// Puts the list back as it was: the Undo for a change the user has just
    /// accepted on the review card.
    func restore(_ previous: [TermCorrection]) {
        set(previous)
    }

    /// Puts a correction removed in Settings back where it was, keeping what
    /// was added since (`TermCorrections.restoring`).
    func restore(_ correction: TermCorrection, at index: Int) {
        set(TermCorrections.restoring(correction, at: index, in: corrections))
    }

    /// Counts what a transcript's corrections just fixed
    /// (`TermCorrections.Prepared.fixes`). A correction removed while the
    /// transcript was being made isn't counted.
    func noteFixes(_ fixes: [UUID: Int], at date: Date = .now) {
        var counted = false
        let ids = Set(corrections.map(\.id))
        for (id, count) in fixes where count > 0 && ids.contains(id) {
            usage[id]?.fixes += count
            usage[id]?.lastFixed = date
            counted = true
        }
        if counted { persistUsage() }
    }

    /// `raw` post-processed (`TranscriptPostProcessor`) with the corrections
    /// as they stand, counting what they fixed.
    func postProcess(_ raw: String) -> String {
        var prepared = TermCorrections.Prepared(corrections)
        let processed = TranscriptPostProcessor.process(raw, corrections: &prepared)
        noteFixes(prepared.fixes)
        return processed
    }

    // MARK: - Vocabulary

    /// Adds what was typed into Add Word — one word or several
    /// (`TermCorrections.vocabularyEntries`). A word a correction already
    /// brings, or that was added before, isn't added twice; one the user
    /// took out comes back.
    func addWords(_ text: String) {
        var added = addedWords
        var removed = removedWords
        for word in TermCorrections.vocabularyEntries(in: text) {
            let key = TermCorrections.key(word)
            removed.remove(key)
            let listed = TermCorrections.vocabulary(from: corrections, added: added, removed: removed)
            if !listed.contains(where: { TermCorrections.key($0) == key }) {
                added.append(word)
            }
        }
        setVocabulary(added: added, removed: removed)
    }

    /// Takes `word` out of the vocabulary. One a correction brings stays out
    /// until it is added again; the correction itself is kept.
    func removeWord(_ word: String) {
        let key = TermCorrections.key(word)
        var removed = removedWords
        if corrections.contains(where: { $0.isUsable && TermCorrections.key($0.replacement) == key }) {
            removed.insert(key)
        }
        setVocabulary(added: addedWords.filter { TermCorrections.key($0) != key }, removed: removed)
    }

    /// The vocabulary the engines are to hint (`TranscriptionDecoderOptions`),
    /// read from `defaults` rather than the store so an engine can ask from
    /// any thread, and so it is there from the first take after launch,
    /// before anything has touched the store. `take`, the words an app hints
    /// for its take (`VocabularyHint.take`), go first. Empty when hinting is
    /// off, `take` too.
    nonisolated static func hintedVocabulary(in defaults: UserDefaults, take: [String]) -> [String] {
        guard defaults.object(forKey: Keys.hintsVocabulary) as? Bool ?? true else { return [] }
        let user = TermCorrections.vocabulary(
            from: decodedList(defaults.data(forKey: Keys.list)) ?? [],
            added: defaults.stringArray(forKey: Keys.addedWords) ?? [],
            removed: Set(defaults.stringArray(forKey: Keys.removedWords) ?? [])
        )
        guard !take.isEmpty else { return user }
        return TermCorrections.vocabulary(from: [], added: take + user, removed: [])
    }

    // MARK: - Storage

    private nonisolated static func decodedList(_ data: Data?) -> [TermCorrection]? {
        data.flatMap { try? JSONDecoder().decode([TermCorrection].self, from: $0) }
    }

    private func set(_ updated: [TermCorrection]) {
        guard updated != corrections else { return }
        corrections = updated
        refreshVocabulary()
        if startCounting() { persistUsage() }
        guard let data = try? JSONEncoder().encode(updated) else { return }
        UserDefaults.standard.set(data, forKey: Keys.list)
    }

    /// Gives every correction without a count one, starting now. Whether
    /// any did.
    private func startCounting(at date: Date = .now) -> Bool {
        let uncounted = corrections.filter { usage[$0.id] == nil }
        for correction in uncounted {
            usage[correction.id] = TermCorrectionUsage(since: date)
        }
        return !uncounted.isEmpty
    }

    private func persistUsage() {
        let stored = Dictionary(uniqueKeysWithValues: usage.map { ($0.key.uuidString, $0.value) })
        guard let data = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(data, forKey: Keys.usage)
    }

    /// Puts a word removed in Settings back where it was, keeping the words
    /// added since. `index` is where it sat in `addedWords`, nil for a word
    /// a correction brings.
    func restoreWord(_ word: String, at index: Int?) {
        let restored = TermCorrections.restoringWord(word, at: index, added: addedWords, removed: removedWords)
        setVocabulary(added: restored.added, removed: restored.removed)
    }

    /// Stores the words added and taken out by hand.
    func setVocabulary(added: [String], removed: Set<String>) {
        guard added != addedWords || removed != removedWords else { return }
        if added != addedWords {
            addedWords = added
            UserDefaults.standard.set(added, forKey: Keys.addedWords)
        }
        if removed != removedWords {
            removedWords = removed
            UserDefaults.standard.set(removed.sorted(), forKey: Keys.removedWords)
        }
        refreshVocabulary()
    }

    private func refreshVocabulary() {
        vocabulary = TermCorrections.vocabulary(from: corrections, added: addedWords, removed: removedWords)
        vocabularyKeys = Set(vocabulary.map(TermCorrections.key))
    }
}
