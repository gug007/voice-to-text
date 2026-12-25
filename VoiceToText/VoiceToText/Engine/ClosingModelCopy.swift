import Foundation

/// Every string about a model its provider is closing: the Models pane before
/// and after the day, the one-line notice, and the refusal on a failure card.
enum ClosingModelCopy {
    /// "Ends 26 February 2027".
    static func ends(_ retirement: ModelRetirement) -> String {
        "Ends \(retirement.day.text)"
    }

    /// The In Use row's line above its switch buttons.
    static func warning(for model: ModelDescriptor, retirement: ModelRetirement) -> String {
        var sentences = ["\(ends(retirement))."]
        if let price = model.hourlyPrice { sentences.append("You pay \(price) now.") }
        if retirement.endsSpeakerLabels {
            sentences.append("Speaker labels end with it. No other model in the app adds them.")
        }
        if let live = retirement.liveReplacementID.flatMap({ ModelCatalog.model(for: $0) }),
           let replacement = ModelCatalog.model(for: retirement.replacementID) {
            sentences.append(
                "\(replacement.sectionedDisplayName) shows text when you stop. \(live.sectionedDisplayName) shows it as you speak."
            )
        }
        return sentences.joined(separator: " ")
    }

    /// "Switch to GPT Transcribe, $0.27/hr".
    static func switchTitle(to model: ModelDescriptor) -> String {
        "Switch to \(priced(model))"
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
        var sentences = unique(notice.moves.map(\.to)).compactMap { id -> String? in
            guard let replacement = ModelCatalog.model(for: id) else { return nil }
            let moves = notice.moves.filter { $0.to == id }
            let line = nowUses(moves.map(\.role), replacement)
            let before = unique(moves.compactMap { ModelCatalog.model(for: $0.from)?.hourlyPrice })
            guard let price = before.first, before.count == 1, price != replacement.hourlyPrice else { return "\(line)." }
            return "\(line) instead of \(price)."
        }
        if notice.moves.contains(where: { ModelCatalog.model(for: $0.from)?.retirement?.endsSpeakerLabels == true }) {
            sentences.append("New recordings have no speaker labels, because no other model in the app adds them.")
        }
        return sentences.joined(separator: " ")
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

    // MARK: - Pieces

    private static func priced(_ model: ModelDescriptor) -> String {
        [model.sectionedDisplayName, model.hourlyPrice].compactMap { $0 }.joined(separator: ", ")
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
