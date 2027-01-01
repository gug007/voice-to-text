import AppKit
import Foundation

struct ModelsPaneCopyHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw ModelsPaneCopyHarnessFailure(description: message) }
}

/// What Settings says of the app's own catalog, which the script cuts out of
/// `ModelRegistry.swift`, and of a download.
@main
struct ModelsPaneCopyHarness {
    static func main() throws {
        try aDownloadReadsOneWay()
        try estimatesCarryTheSign()
        try aModelKnowsItsLanguages()
        print("Models pane copy harness passed")
    }

    private static func aDownloadReadsOneWay() throws {
        let cases: [(Double, String)] = [
            (0, "Downloading, 0%"), (0.25, "Downloading, 25%"), (0.999, "Downloading, 99%"), (1, "Downloading, 100%"),
            (1.2, "Downloading, 100%"), (-0.1, "Downloading, 0%"), (.nan, "Downloading, 0%"),
        ]
        for (fraction, text) in cases {
            let got = DownloadProgressCopy.text(fraction: fraction)
            try expect(got == text, "\(fraction) reads \(text), got \(got)")
        }
        try expect(DownloadProgressCopy.loading == "Loading…", "no number once it has arrived: nothing measures the load")
    }

    private static func score(_ id: String) throws -> String? {
        guard let model = ModelCatalog.model(for: id) else {
            throw ModelsPaneCopyHarnessFailure(description: "\(id) is in the catalog")
        }
        return ModelQualityScore.text(for: model.benchmarks)
    }

    private static func estimatesCarryTheSign() throws {
        let expected = [
            "whisper-small": "≈7.4", "whisper-base": "≈6.6", "whisper-tiny": "≈5.6",
            "openai-gpt-transcribe": "8.9", "parakeet-tdt-v3": "7.4",
        ]
        for (id, text) in expected {
            let got = try score(id)
            try expect(got == text, "\(id) reads \(text), got \(got ?? "nothing")")
        }
        let small = ModelCatalog.model(for: "whisper-small")!
        try expect(ModelQualityScore.spokenText(for: small.benchmarks) == "about 7.4", "VoiceOver says it in a word")
        try expect(ModelQualityScore.text(for: []) == nil, "nothing measured, nothing to print")
        for model in ModelCatalog.all {
            try expect(
                (ModelQualityScore.text(for: model.benchmarks)?.hasPrefix("≈") ?? false) == model.isQualityApproximate,
                "\(model.id): the sign and the legend that explains it go together"
            )
        }
    }

    private static func aModelKnowsItsLanguages() throws {
        func knows(_ id: String, _ language: String) -> Bool { ModelCatalog.model(for: id)!.knowsLanguage(language) }
        try expect(!knows("parakeet-tdt-v3", "ja-JP"), "Parakeet doesn't know Japanese")
        try expect(knows("parakeet-tdt-v3", "de-AT"), "and does German")
        try expect(!knows("parakeet-tdt-v3", "nb-NO"), "Norwegian isn't one of Parakeet's 25")
        try expect(knows("whisper-small", "ja") && knows("openai-gpt-transcribe", "fil"), "no list: nothing to say it doesn't")
        for language in ["ja", "nb", "nn", "fil", "ga", "ku", "ky"] {
            try expect(knows("elevenlabs-scribe-v3", language), "Scribe v3 hears \(language), in the Language menu or not")
        }
        try expect(!knows("elevenlabs-scribe-v3", "eu"), "and not Basque")
        try expect(knows("parakeet-tdt-v3", ""), "no language, nothing to warn of")
    }
}
