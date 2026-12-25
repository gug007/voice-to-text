import Foundation

/// The user's vocabulary (Settings → Corrections → Vocabulary) as a prompt:
/// a list after their own standing prompt, "Claude Code, GitHub, Tailscale.",
/// for the engines whose hint is a prompt — Whisper on this Mac
/// (`WhisperPartBudget`, `WhisperRunOptions`) and the OpenAI and Groq models
/// that take one (`OpenAIModelCapabilities.batchPrompt`). A model that takes
/// `keywords` gets the words there instead (`OpenAIModelCapabilities.keywords`).
///
/// The list is the part of a prompt spent last. The rolling context keeps a
/// transcript consistent across a cut, and `decoder.initialPrompt` is the
/// user's own words, so the list only takes what the prompt budget leaves
/// once both are in. Whisper keeps the end of a prompt that is too long, so a
/// list that overran would push the user's prompt out the front — a cost the
/// user never chose. Terms go in whole and in order; the first that doesn't
/// fit ends the list. WhisperKit counts its prompt in tokens, against a
/// smaller budget of its own (`WhisperPartBudget`).
///
/// Foundation-only and `nonisolated` so the harnesses can compile it
/// standalone (see `Tests/GroqRequestHarness.swift`).
nonisolated enum VocabularyHint {
    /// The budget, in UTF-8 bytes, the whole prompt keeps to once the list
    /// is in, for a model with no budget of its own — Whisper's 224 tokens by
    /// the same measure as Groq's, whose models take this list against their
    /// own budget. OpenAI's models state no limit, but every word there is
    /// billed as input, and this is already more of a list than a Whisper
    /// model reads.
    static let promptByteLimit = OpenAIModelCapabilities.groqPromptByteLimit

    /// Words an app asked to hint for the take it started over the app API
    /// (`params.vocabulary`), such as lpm's project names. Task-local, so
    /// only that take's engine calls read them: History's re-transcriptions
    /// and the hotkey's takes never see another app's words.
    @TaskLocal static var take: [String] = []

    /// `initial` with as much of `vocabulary` after it as fits in what
    /// `byteLimit` leaves once `initial` and `context` are in — what to pass
    /// on as the standing prompt, ahead of the context. `initial` unchanged
    /// when no term fits.
    static func prompt(
        initial: String?,
        vocabulary: [String],
        context: String?,
        byteLimit: Int = promptByteLimit
    ) -> String? {
        let initial = initial.flatMap { $0.isEmpty ? nil : $0 }
        // As the budgeted prompts spend it: the context first, kept to the
        // budget, then the user's prompt, each joined by a space.
        let contextBytes = context.map { $0.isEmpty ? 0 : min($0.utf8.count, byteLimit) + 1 } ?? 0
        let initialBytes = initial.map { $0.utf8.count + 1 } ?? 0
        guard let list = list(of: vocabulary, maxUTF8Bytes: byteLimit - contextBytes - initialBytes) else {
            return initial
        }
        return initial.map { $0 + " " + list } ?? list
    }

    /// "Claude Code, GitHub, Tailscale." — the terms in order up to the first
    /// that would take the list past `maxUTF8Bytes`, or nil when not even one
    /// fits. Ending on a period keeps Whisper, which writes in the style of
    /// its prompt, punctuating what follows.
    static func list(of terms: [String], maxUTF8Bytes: Int) -> String? {
        list(of: terms) { $0.utf8.count <= maxUTF8Bytes }
    }

    /// The same list, up to the first term it no longer `fits` with. `fits`
    /// is asked about the list as it would be sent, period included.
    static func list(of terms: [String], fits: (String) -> Bool) -> String? {
        var list = ""
        for term in terms {
            let term = term.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !term.isEmpty else { continue }
            let next = list.isEmpty ? term : list + ", " + term
            guard fits(next + ".") else { break }
            list = next
        }
        guard !list.isEmpty else { return nil }
        return list.last.map { $0.isPunctuation } == true ? list : list + "."
    }
}
