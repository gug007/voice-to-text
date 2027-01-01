import SwiftUI

/// "OpenAI closed GPT-4o Transcribe." with what runs in its place and what it
/// costs, until the user has read it. Whoever lost live text or speaker labels
/// with it is also asked whether they want them back, at their price.
struct ClosedModelsBanner: View {
    @Bindable var registry: ModelRegistry
    /// Show it only for a notice that covers this role; nil for any.
    var role: ModelPicks.Role?

    var body: some View {
        if let notice, let replacement = notice.moves.first.flatMap({ ModelCatalog.model(for: $0.to) }) {
            let questions = questions(in: notice)
            StatusPlate([
                StatusItem(
                    id: "closedModels",
                    level: .warning,
                    title: ClosingModelCopy.noticeTitle(notice),
                    message: ClosingModelCopy.noticeMessage(notice),
                    actionTitle: questions.isEmpty ? "OK" : "Keep \(replacement.sectionedDisplayName)",
                    action: { registry.dismissClosedModelNotice() }
                ),
            ] + questions)
        }
    }

    private var notice: ClosedModelNotice? {
        guard let notice = registry.visibleClosedModelNotice else { return nil }
        if let role, !notice.moves.contains(where: { $0.role == role }) {
            // Conversations that follow dictation have no move of their own.
            let losesLabels = role == .conversations && ClosingModelCopy.labelsLost(by: notice, picks: registry.picks) != nil
            guard losesLabels else { return nil }
        }
        return notice
    }

    private func questions(in notice: ClosedModelNotice) -> [StatusItem] {
        notice.moves.compactMap(liveQuestion) + [labelsQuestion(in: notice)].compactMap { $0 }
    }

    private func liveQuestion(about move: ClosedModelNotice.Move) -> StatusItem? {
        guard let live = ClosingModelCopy.liveOffer(for: move),
              let replacement = ModelCatalog.model(for: move.to) else { return nil }
        let canSwitch = move.role != .dictation || ModelSwitchPolicy.canChangeDictationModel
        return StatusItem(
            id: "closedModels.\(move.role.rawValue)",
            level: .warning,
            title: ClosingModelCopy.liveQuestion(for: move.role),
            message: ClosingModelCopy.liveDetail(live: live, replacement: replacement),
            actionTitle: canSwitch ? "Use \(live.sectionedDisplayName)" : nil,
            action: { registry.setPick(live.id, for: move.role) }
        )
    }

    private func labelsQuestion(in notice: ClosedModelNotice) -> StatusItem? {
        guard let move = ClosingModelCopy.labelsLost(by: notice, picks: registry.picks),
              let retirement = ModelCatalog.model(for: move.from)?.retirement,
              let labels = retirement.speakerLabelsID.flatMap({ ModelCatalog.model(for: $0) }),
              let replacement = ModelCatalog.model(for: move.to) else { return nil }
        var item = StatusItem(
            id: "closedModels.speakerLabels",
            level: .warning,
            title: ClosingModelCopy.labelsQuestion,
            message: ClosingModelCopy.labelsDetail(
                retirement, replacement: replacement, followsDictation: move.role == .dictation
            ) { $0.hasAPIKey }
        )
        if let provider = ClosingModelCopy.missingKey(retirement, role: .conversations, hasKey: { $0.hasAPIKey }) {
            item.actionTitle = ClosingModelCopy.addKeyTitle(provider)
            item.action = { SettingsRouter.shared.showAPIKey(of: provider) }
        } else if !MeetingController.shared.holdsConversationModel {
            item.actionTitle = "Use \(labels.sectionedDisplayName)"
            item.action = { registry.setPick(labels.id, for: .conversations) }
        }
        return item
    }
}

/// Under an In Use row whose model is closing: the day, what it costs now, and
/// a button for each model that can take its place, with its price. Where one
/// more could with another provider's key, a button that goes to that key.
struct ClosingModelSwitch: View {
    let model: ModelDescriptor
    let retirement: ModelRetirement
    let role: ModelPicks.Role
    /// The role has no model of its own; a button here gives it one.
    let followsDictation: Bool
    let registry: ModelRegistry
    /// False while a take or conversation holds the model still.
    let canSwitch: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            WarningNote(message: ClosingModelCopy.warning(for: model, retirement: retirement, role: role) { $0.hasAPIKey }) {}
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s4) { buttons }
                VStack(alignment: .leading, spacing: Space.s3) { buttons }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var targets: [ModelDescriptor] {
        ClosingModelCopy.switchTargets(retirement, role: role, followsDictation: followsDictation) { $0.hasAPIKey }
    }

    @ViewBuilder
    private var buttons: some View {
        ForEach(targets) { target in
            Button(ClosingModelCopy.switchTitle(to: target, from: model)) {
                registry.setPick(target.id, for: role)
            }
            .buttonTier(.secondary)
            .controlSize(.small)
            .fixedSize()
            .disabled(!canSwitch)
        }
        if let provider = ClosingModelCopy.missingKey(retirement, role: role, hasKey: { $0.hasAPIKey }) {
            Button(ClosingModelCopy.addKeyTitle(provider)) { SettingsReveal.shared.revealKey(of: provider) }
                .buttonTier(.secondary)
                .controlSize(.small)
                .fixedSize()
                .help("Go to the \(provider.displayName) API key in this list")
        }
    }
}
