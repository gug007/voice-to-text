import SwiftUI

/// "OpenAI closed GPT-4o Transcribe." with what runs in its place and what it
/// costs, until the user has read it. A live model's users are also asked
/// whether they want a live one back at its price.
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
        if let role, !notice.moves.contains(where: { $0.role == role }) { return nil }
        return notice
    }

    private func questions(in notice: ClosedModelNotice) -> [StatusItem] {
        notice.moves.compactMap { move in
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
    }
}

/// Under an In Use row whose model is closing: the day, what it costs now, and
/// a button for each model that can take its place, with its price.
struct ClosingModelSwitch: View {
    let model: ModelDescriptor
    let retirement: ModelRetirement
    let role: ModelPicks.Role
    let registry: ModelRegistry
    /// False while a take or conversation holds the model still.
    let canSwitch: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            WarningNote(message: ClosingModelCopy.warning(for: model, retirement: retirement)) {}
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s4) { buttons }
                VStack(alignment: .leading, spacing: Space.s3) { buttons }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var buttons: some View {
        let ids = [retirement.replacementID, retirement.liveReplacementID(for: role)].compactMap { $0 }
        ForEach(ids.compactMap { ModelCatalog.model(for: $0) }) { target in
            Button(ClosingModelCopy.switchTitle(to: target)) {
                registry.setPick(target.id, for: role)
            }
            .buttonTier(.secondary)
            .controlSize(.small)
            .fixedSize()
            .disabled(!canSwitch)
        }
    }
}
