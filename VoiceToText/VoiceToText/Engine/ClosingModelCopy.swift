import Foundation

/// Every string about a model its provider is closing: the Models pane before
/// and after the day, the one-line notice, and the refusal on a failure card.
enum ClosingModelCopy {
    /// "Ends 26 February 2027".
    static func ends(_ retirement: ModelRetirement) -> String {
        "Ends \(retirement.day.text)"
    }

    /// The line above `role`'s switch buttons. It names only the models that
    /// row has a button for. `hasKey` says whether a provider's API key is set.
    static func warning(
        for model: ModelDescriptor,
        retirement: ModelRetirement,
        role: ModelPicks.Role,
        hasKey: (CloudProvider) -> Bool
    ) -> String {
        var sentences = ["\(ends(retirement))."]
        if let price = model.hourlyPrice { sentences.append("You pay \(price) now.") }
        if retirement.speakerLabelsID(for: role) != nil {
            sentences.append("Speaker labels end with it.")
            sentences += speakerLabels(retirement, hasKey: hasKey)
        }
        if let live = retirement.liveReplacementID(for: role).flatMap({ ModelCatalog.model(for: $0) }),
           let replacement = ModelCatalog.model(for: retirement.replacementID) {
            sentences.append(
                "\(replacement.sectionedDisplayName) shows text when you stop. \(live.sectionedDisplayName) shows it as you speak."
            )
        }
        return sentences.joined(separator: " ")
    }

    /// The models `role`'s In Use row offers a switch to. The one that labels
    /// speakers belongs to another provider, and is among them once that
    /// provider's key is set; until then see `missingKey`. It is the only one
    /// where conversations follow dictation: the rest are on dictation's row,
    /// and conversations go along.
    static func switchTargets(
        _ retirement: ModelRetirement,
        role: ModelPicks.Role,
        followsDictation: Bool = false,
        hasKey: (CloudProvider) -> Bool
    ) -> [ModelDescriptor] {
        let labels = missingKey(retirement, role: role, hasKey: hasKey) == nil ? retirement.speakerLabelsID(for: role) : nil
        let replacements = followsDictation ? [] : [retirement.replacementID, retirement.liveReplacementID(for: role)]
        return (replacements + [labels])
            .compactMap { $0 }
            .compactMap { ModelCatalog.model(for: $0) }
    }

    /// The provider whose key it takes to keep speaker labels, while there is
    /// none.
    static func missingKey(
        _ retirement: ModelRetirement,
        role: ModelPicks.Role,
        hasKey: (CloudProvider) -> Bool
    ) -> CloudProvider? {
        retirement.speakerLabelsID(for: role)
            .flatMap { ModelCatalog.model(for: $0)?.backend.cloudProvider }
            .flatMap { hasKey($0) ? nil : $0 }
    }

    static func addKeyTitle(_ provider: CloudProvider) -> String { "Add \(provider.displayName) API Key…" }

    /// "Switch to GPT Transcribe, $0.27/hr". The provider is named when it is
    /// another one than `model`'s, as the audio then goes there.
    static func switchTitle(to target: ModelDescriptor, from model: ModelDescriptor) -> String {
        let isSameProvider = target.backend.cloudProvider == model.backend.cloudProvider
        return "Switch to \(isSameProvider ? priced(target) : pricedWithProvider(target))"
    }

    /// "Scribe v3 (ElevenLabs), $0.20/hr, labels speakers in conversations and
    /// files": what still does once this model has closed.
    static func labelsSpeakers(_ retirement: ModelRetirement) -> String? {
        retirement.speakerLabelsID
            .flatMap { ModelCatalog.model(for: $0) }
            .map { "\(pricedWithProvider($0)), labels speakers in conversations and files" }
    }

    /// Why a take on a closing model was refused, written to follow
    /// "Transcription failed: ". Nil for a model with no retirement.
    static func refusal(of model: ModelDescriptor) -> String? {
        guard let retirement = model.retirement,
              let provider = model.backend.cloudProvider?.displayName,
              let replacement = ModelCatalog.model(for: retirement.replacementID)
        else { return nil }
        var reason = "\(provider) no longer offers \(model.sectionedDisplayName). Use \(priced(replacement)), instead."
        if retirement.endsSpeakerLabels { reason += " It has no speaker labels." }
        if retirement.liveReplacementID != nil { reason += " It shows text when you stop." }
        return reason
    }

    // MARK: - After the day

    /// "OpenAI closed GPT-4o Transcribe."
    static func noticeTitle(_ notice: ClosedModelNotice) -> String {
        let models = unique(notice.moves.map(\.from)).compactMap { ModelCatalog.model(for: $0) }
        let provider = models.first?.backend.cloudProvider?.displayName ?? "The provider"
        return "\(provider) closed \(list(models.map(\.sectionedDisplayName)))."
    }

    /// "Dictation now uses GPT Transcribe, $0.27/hr instead of $0.36/hr."
    static func noticeMessage(_ notice: ClosedModelNotice) -> String {
        unique(notice.moves.map(\.to)).compactMap { id -> String? in
            guard let replacement = ModelCatalog.model(for: id) else { return nil }
            let moves = notice.moves.filter { $0.to == id }
            let line = nowUses(moves.map(\.role), replacement)
            let before = unique(moves.compactMap { ModelCatalog.model(for: $0.from)?.hourlyPrice })
            guard let price = before.first, before.count == 1, price != replacement.hourlyPrice else { return "\(line)." }
            return "\(line) instead of \(price)."
        }.joined(separator: " ")
    }

    /// The one line shown after a dictation, about the role that matters most
    /// to someone dictating.
    static func announcement(_ notice: ClosedModelNotice) -> String? {
        guard let move = notice.moves.first(where: { $0.role != .conversations }) ?? notice.moves.first,
              let replacement = ModelCatalog.model(for: move.to) else { return nil }
        return nowUses([move.role], replacement)
    }

    static let announcementButton = "See Why"

    /// The live model to ask about for a move, or nil when there is no
    /// question.
    static func liveOffer(for move: ClosedModelNotice.Move) -> ModelDescriptor? {
        ModelCatalog.model(for: move.from)?.retirement?.liveReplacementID(for: move.role)
            .flatMap { ModelCatalog.model(for: $0) }
    }

    static func liveQuestion(for role: ModelPicks.Role) -> String {
        "Want live text back for \(phrase(role))?"
    }

    static func liveDetail(live: ModelDescriptor, replacement: ModelDescriptor) -> String {
        "\(priced(live)), shows words as you speak. \(priced(replacement)), shows them when you stop."
    }

    /// The move that took the speaker labels from conversations, or nil when
    /// they still have them or never did. Conversations that follow dictation
    /// moved with it; the ones on a model of their own did only if it closed.
    static func labelsLost(by notice: ClosedModelNotice, picks: ModelPicks) -> ClosedModelNotice.Move? {
        let ownModel = picks.conversations.flatMap { ModelCatalog.model(for: $0) }
        let role: ModelPicks.Role = ownModel == nil ? .dictation : .conversations
        return notice.moves.first {
            $0.role == role && ModelCatalog.model(for: $0.from)?.retirement?.endsSpeakerLabels == true
        }
    }

    static let labelsQuestion = "Want speaker labels back for conversations?"

    /// `followsDictation` when `labelsLost` is dictation's move: the notice
    /// above names dictation alone.
    static func labelsDetail(
        _ retirement: ModelRetirement,
        replacement: ModelDescriptor,
        followsDictation: Bool,
        hasKey: (CloudProvider) -> Bool
    ) -> String {
        let loss = "\(replacement.sectionedDisplayName) has none."
        return ([followsDictation ? "They use the same model as dictation, and \(loss)" : loss] + speakerLabels(retirement, hasKey: hasKey)).joined(separator: " ")
    }

    // MARK: - Pieces

    /// `labelsSpeakers` as a sentence, and the key it takes if there is none.
    private static func speakerLabels(_ retirement: ModelRetirement, hasKey: (CloudProvider) -> Bool) -> [String] {
        guard let labels = labelsSpeakers(retirement) else { return [] }
        let key = missingKey(retirement, role: .conversations, hasKey: hasKey)
        return ["\(labels)."] + (key.map { ["It needs \($0.apiKeyPhrase)."] } ?? [])
    }

    private static func priced(_ model: ModelDescriptor) -> String {
        [model.sectionedDisplayName, model.hourlyPrice].compactMap { $0 }.joined(separator: ", ")
    }

    private static func pricedWithProvider(_ model: ModelDescriptor) -> String {
        [model.displayName, model.hourlyPrice].compactMap { $0 }.joined(separator: ", ")
    }

    private static func nowUses(_ roles: [ModelPicks.Role], _ model: ModelDescriptor) -> String {
        let subject = list(roles.map { phrase($0) })
        let verb = roles.count == 1 && roles.first != .conversations ? "uses" : "use"
        return "\(subject.prefix(1).uppercased())\(subject.dropFirst()) now \(verb) \(priced(model))"
    }

    private static func phrase(_ role: ModelPicks.Role) -> String {
        switch role {
        case .dictation: return "dictation"
        case .conversations: return "conversations"
        case .secondShortcut: return "your second shortcut"
        }
    }

    private static func list(_ items: [String]) -> String {
        items.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }

    private static func unique(_ items: [String]) -> [String] {
        items.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
