import AppKit
import Foundation

struct ModelRetirementHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw ModelRetirementHarnessFailure(description: message) }
}

/// Runs on the app's own catalog: the script cuts it out of
/// `ModelRegistry.swift`, whose registry needs the whole app.
@main
struct ModelRetirementHarness {
    private static let gptTranscribe = "openai-gpt-transcribe"
    private static let live = "openai-gpt-live-transcribe"
    private static let fourO = "openai-gpt-4o-transcribe"
    private static let fourOLive = "openai-gpt-4o-transcribe-realtime"
    private static let diarize = "openai-gpt-4o-transcribe-diarize"
    private static let mini = "openai-gpt-4o-mini-transcribe"
    private static let whisper1 = "openai-whisper-1"
    private static let ending: Set<String> = [fourO, fourOLive, diarize, mini, whisper1]

    static func main() throws {
        try theFiveModelsEndTogether()
        try everyReplacementStays()
        try theDayTurnsAtTheSameMomentEverywhere()
        try everyPickMovesOnTheDay()
        try otherPicksAreLeftAlone()
        try oneModelCanMoveBeforeItsDay()
        try aMoveIsSaidOnce()
        try theNoticeSurvivesARelaunch()
        try theLiveModelIsAskedAbout()
        try theCopySaysWhatChangesAndWhatItCosts()
        try theAnnouncementFitsItsLine()
        print("Model retirement harness passed")
    }

    private static func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

    private static func closure(at date: Date) -> (String) -> ModelRetirement? {
        { id in ModelCatalog.model(for: id)?.retirement.flatMap { $0.isOver(at: date) ? $0 : nil } }
    }

    private static let before = date("2027-02-25T23:59:59Z")
    private static let onTheDay = date("2027-02-26T00:00:00Z")
    private static let later = date("2027-06-01T12:00:00Z")

    private static func theFiveModelsEndTogether() throws {
        let retiring = ModelCatalog.all.filter { $0.retirement != nil }
        try expect(Set(retiring.map(\.id)) == ending, "exactly these end: \(retiring.map(\.id))")
        for model in retiring {
            try expect(model.retirement?.day.text == "26 February 2027", "\(model.id) ends \(model.retirement!.day.text)")
            try expect(!model.isOffered, "\(model.id) isn't offered as a new choice")
        }
        // OpenAI closes the backend model, whichever entry calls it.
        let closing: Set = ["whisper-1", "gpt-4o-transcribe", "gpt-4o-mini-transcribe", "gpt-4o-transcribe-diarize"]
        for model in ModelCatalog.all where closing.contains(model.backendModelId) {
            try expect(model.retirement != nil, "\(model.id) calls a closing model, so it ends too")
        }
    }

    private static func everyReplacementStays() throws {
        for model in ModelCatalog.all {
            guard let retirement = model.retirement else { continue }
            for id in [retirement.replacementID, retirement.liveReplacementID].compactMap({ $0 }) {
                guard let replacement = ModelCatalog.model(for: id) else {
                    throw ModelRetirementHarnessFailure(description: "\(id), for \(model.id), isn't in the catalog")
                }
                try expect(replacement.retirement == nil, "\(id) isn't ending itself")
                try expect(replacement.backend.cloudProvider == model.backend.cloudProvider, "\(id) runs on the same key")
                try expect(replacement.hourlyPrice != nil, "\(id) has a price to show")
            }
            try expect(ModelCatalog.model(for: retirement.replacementID)?.isRealtime == false,
                       "\(model.id) moves to a model that can transcribe a recording")
        }
        try expect(ModelCatalog.model(for: fourOLive)?.retirement?.liveReplacementID == live, "the live one names a live one")
        try expect(ModelCatalog.all.filter { $0.retirement?.endsSpeakerLabels == true }.map(\.id) == [diarize],
                   "speaker labels end with Diarize")
    }

    private static func theDayTurnsAtTheSameMomentEverywhere() throws {
        let saved = NSTimeZone.default
        defer { NSTimeZone.default = saved }
        for zone in ["UTC", "America/Los_Angeles", "Asia/Tokyo", "Pacific/Kiritimati", "Pacific/Pago_Pago"] {
            NSTimeZone.default = TimeZone(identifier: zone)!
            let day = ModelRetirement.openAITranscriptionDay
            try expect(day.start == onTheDay, "\(zone): the day starts at midnight UTC")
            try expect(day.text == "26 February 2027", "\(zone): and reads as OpenAI wrote it: \(day.text)")
            try expect(ModelCatalog.openModel(for: whisper1, at: before)?.id == whisper1, "\(zone): the second before, it runs")
            try expect(ModelCatalog.openModel(for: whisper1, at: onTheDay)?.id == gptTranscribe, "\(zone): on the day, its replacement")
            try expect(ModelCatalog.openModel(for: whisper1, at: later)?.id == gptTranscribe, "\(zone): and after")
        }
        let losAngeles = date("2027-02-25T16:00:00-08:00")
        let tokyo = date("2027-02-26T09:00:00+09:00")
        for moment in [losAngeles, tokyo] {
            try expect(ModelCatalog.openModel(for: fourO, at: moment)?.id == gptTranscribe, "the same moment on a local clock")
            try expect(ModelCatalog.openModel(for: fourO, at: moment.addingTimeInterval(-1))?.id == fourO, "and not a second sooner")
        }
    }

    private static func everyPickMovesOnTheDay() throws {
        for id in ending {
            let picks = ModelPicks(dictation: id, conversations: id, secondShortcut: id)
            try expect(picks.movingOff(closure(at: before)).picks == picks, "\(id) stays the day before")
            let (moved, moves) = picks.movingOff(closure(at: onTheDay))
            try expect(moved == ModelPicks(dictation: gptTranscribe, conversations: gptTranscribe, secondShortcut: gptTranscribe),
                       "\(id) moves in all three picks: \(moved)")
            try expect(moves.map(\.role) == ModelPicks.Role.allCases && moves.allSatisfy { $0.from == id && $0.to == gptTranscribe },
                       "and each move is noted: \(moves)")
            try expect(ModelCatalog.openModel(for: id, at: later)?.id == gptTranscribe, "so does Transcribe Again: \(id)")
        }
    }

    private static func otherPicksAreLeftAlone() throws {
        let picks = ModelPicks(dictation: "parakeet-tdt-v3", conversations: nil, secondShortcut: "a-model-from-a-newer-version")
        let (moved, moves) = picks.movingOff(closure(at: later))
        try expect(moved == picks && moves.isEmpty, "a local, an unset and an unknown pick stay: \(moved)")
        try expect(ModelCatalog.openModel(for: "a-model-from-a-newer-version", at: later) == nil, "an unknown id resolves to nothing")
        let mixed = ModelPicks(dictation: live, conversations: diarize, secondShortcut: nil).movingOff(closure(at: later))
        try expect(mixed.picks == ModelPicks(dictation: live, conversations: gptTranscribe, secondShortcut: nil),
                   "only the closed one moves: \(mixed.picks)")
    }

    private static func oneModelCanMoveBeforeItsDay() throws {
        let picks = ModelPicks(dictation: whisper1, conversations: fourO, secondShortcut: whisper1)
        let moved = picks.movingOff { $0 == whisper1 ? ModelCatalog.model(for: $0)?.retirement : nil }.picks
        try expect(moved == ModelPicks(dictation: gptTranscribe, conversations: fourO, secondShortcut: gptTranscribe),
                   "a model refused early moves wherever it is set, and no other does: \(moved)")
    }

    private static func aMoveIsSaidOnce() throws {
        let picks = ModelPicks(dictation: fourO, conversations: nil, secondShortcut: mini)
        let (moved, moves) = picks.movingOff(closure(at: later))
        let notice = ClosedModelNotice(moves: moves)
        try expect(notice?.standing(in: moved) == notice, "the notice stands while its picks do")
        let again = moved.movingOff(closure(at: later))
        try expect(again.moves.isEmpty && ClosedModelNotice(moves: again.moves) == nil, "the next check moves nothing and says nothing")
        var picked = moved
        picked.dictation = "parakeet-tdt-v3"
        try expect(notice?.standing(in: picked)?.moves.map(\.role) == [.secondShortcut], "a role given another model drops out")
        picked.secondShortcut = nil
        try expect(notice?.standing(in: picked) == nil, "and with none left there is no notice")
    }

    private static func theNoticeSurvivesARelaunch() throws {
        var notice = ClosedModelNotice(moves: [.init(role: .conversations, from: diarize, to: gptTranscribe)])!
        notice.isAnnounced = true
        let decoded = try JSONDecoder().decode(ClosedModelNotice.self, from: JSONEncoder().encode(notice))
        try expect(decoded == notice, "stored and read back whole")
    }

    private static func theLiveModelIsAskedAbout() throws {
        let moves = ModelPicks(dictation: fourOLive, conversations: fourOLive, secondShortcut: fourOLive)
            .movingOff(closure(at: later)).moves
        try expect(moves.allSatisfy { $0.to == gptTranscribe }, "never moved to the dearer live model")
        try expect(moves.map { ClosingModelCopy.liveOffer(for: $0)?.id } == [live, nil, live],
                   "dictation and the second shortcut are asked; a conversation is never live")
        let batch = ModelPicks(dictation: fourO, conversations: nil, secondShortcut: nil).movingOff(closure(at: later)).moves
        try expect(batch.compactMap(ClosingModelCopy.liveOffer).isEmpty, "nothing to ask a model that wasn't live")
        let detail = ClosingModelCopy.liveDetail(
            live: ModelCatalog.model(for: live)!, replacement: ModelCatalog.model(for: gptTranscribe)!
        )
        try expect(detail.contains("$1.02/hr") && detail.contains("$0.27/hr"), "both prices: \(detail)")
    }

    private static func theCopySaysWhatChangesAndWhatItCosts() throws {
        func warning(_ id: String) -> String {
            let model = ModelCatalog.model(for: id)!
            return ClosingModelCopy.warning(for: model, retirement: model.retirement!)
        }
        try expect(warning(mini) == "Ends 26 February 2027. You pay $0.18/hr now.", warning(mini))
        try expect(warning(diarize).contains("Speaker labels end with it."), warning(diarize))
        try expect(ClosingModelCopy.switchTitle(to: ModelCatalog.model(for: gptTranscribe)!) == "Switch to GPT Transcribe, $0.27/hr",
                   "the switch names the price")

        let notice = ClosedModelNotice(moves: [
            .init(role: .dictation, from: fourO, to: gptTranscribe),
            .init(role: .conversations, from: diarize, to: gptTranscribe),
        ])!
        let title = ClosingModelCopy.noticeTitle(notice)
        try expect(title == "OpenAI closed GPT-4o Transcribe and GPT-4o Transcribe Diarize.", title)
        let message = ClosingModelCopy.noticeMessage(notice)
        try expect(message.hasPrefix("Dictation and conversations now use GPT Transcribe, $0.27/hr instead of $0.36/hr. "), message)
        try expect(message.contains("no speaker labels"), message)

        try expect(ClosingModelCopy.refusal(of: ModelCatalog.model(for: gptTranscribe)!) == nil, "a model that stays has no refusal of its own")
        for id in ending {
            let refusal = ClosingModelCopy.refusal(of: ModelCatalog.model(for: id)!)!
            try expect(refusal.hasPrefix("OpenAI no longer offers ") && refusal.contains("Use GPT Transcribe, $0.27/hr, instead."), refusal)
            try expect("Transcription failed: \(refusal)".count <= 150, "fits the failure card's two lines: \(refusal)")
        }
    }

    /// The notice card is 600pt at its widest; `HUDLayout.noticeWidth` leaves
    /// about 100pt of that to insets, spacing and the button's own chrome.
    private static func theAnnouncementFitsItsLine() throws {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        for role in ModelPicks.Role.allCases {
            let notice = ClosedModelNotice(moves: [.init(role: role, from: fourO, to: gptTranscribe)])!
            let line = ClosingModelCopy.announcement(notice)!
            let width = [line, ClosingModelCopy.announcementButton]
                .map { ($0 as NSString).size(withAttributes: [.font: font]).width }.reduce(0, +)
            try expect(width <= 500, "\(line) is \(width)pt")
        }
        let both = ClosedModelNotice(moves: [
            .init(role: .conversations, from: fourO, to: gptTranscribe),
            .init(role: .secondShortcut, from: fourO, to: gptTranscribe),
        ])!
        try expect(ClosingModelCopy.announcement(both) == "Your second shortcut now uses GPT Transcribe, $0.27/hr",
                   "after a dictation, the dictating role is the one named")
        try expect(ClosingModelCopy.announcement(ClosedModelNotice(moves: [both.moves[0]])!)
            == "Conversations now use GPT Transcribe, $0.27/hr", "conversations alone are named")
    }
}
