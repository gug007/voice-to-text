import Foundation

struct DictationObstacleHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ actual: String, _ expected: String) throws {
    if actual != expected {
        throw DictationObstacleHarnessFailure(description: "expected \"\(expected)\", got \"\(actual)\"")
    }
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw DictationObstacleHarnessFailure(description: message)
    }
}

@main
struct DictationObstacleHarness {
    static func main() throws {
        try eachObstacleNamesItselfAndItsFix()
        try aDownloadSaysHowFarItIs()
        try aModelThatArrivedIsLoading()
        try aFailureSaysWhatFailedAndWhy()
        print("Dictation obstacle harness passed")
    }

    private static func eachObstacleNamesItselfAndItsFix() throws {
        let accessibility = DictationObstacle.accessibilityOff
        try expect(accessibility.title, "Accessibility is off")
        try expect(accessibility.explanation, "Accessibility is off. Dictation can't start without it.")
        try expect(accessibility.fix == .openAccessibilitySettings, "Accessibility is given in System Settings")
        try expect(accessibility.fix?.title ?? "", "Open Settings…")

        let key = DictationObstacle.needsKey(model: "GPT Transcribe", provider: .openAI)
        try expect(key.title, "No API key")
        try expect(key.explanation, "GPT Transcribe needs an OpenAI API key.")
        try expect(key.fix == .addKey(.openAI), "the key asked for is the model's provider's")
        try expect(key.fix?.title ?? "", "Add API Key…")
        let groq = DictationObstacle.needsKey(model: "Whisper Large v3", provider: .groq)
        try expect(groq.explanation, "Whisper Large v3 needs a Groq API key.")
        try expect(groq.fix == .addKey(.groq), "not always OpenAI's")

        let missing = DictationObstacle.notDownloaded(model: "Parakeet TDT v3")
        try expect(missing.title, "Not downloaded")
        try expect(missing.explanation, "Parakeet TDT v3 isn't downloaded.")
        try expect(missing.fix?.title ?? "", "Download")

        let none = DictationObstacle.noModel
        try expect(none.explanation, "No dictation model chosen.")
        try expect(none.fix == .chooseModel, "a model has to be chosen first")
    }

    private static func aDownloadSaysHowFarItIs() throws {
        let underway = DictationObstacle.downloading(model: "Parakeet TDT v3", fraction: 0.42, megabytes: 470)
        try expect(underway.title, "Downloading… 42%")
        try expect(underway.explanation, "Downloading Parakeet TDT v3 · 42% of 470 MB. You can dictate once it's done.")
        try expect(underway.fix == nil, "it ends by itself")

        let starting = DictationObstacle.downloading(model: "Parakeet TDT v3", fraction: 0, megabytes: 470)
        try expect(starting.title, "Downloading…")
        try expect(starting.explanation, "Downloading Parakeet TDT v3 · 470 MB. You can dictate once it's done.")

        try expect(DictationObstacle.amount(fraction: 0.12, megabytes: 470), "12% of 470 MB")
        try expect(DictationObstacle.amount(fraction: 0, megabytes: 470), "470 MB")
    }

    private static func aModelThatArrivedIsLoading() throws {
        let loading = DictationObstacle.loading(model: "Whisper Large v3 Turbo")
        try expect(loading.title, "Loading…")
        try expect(loading.explanation, "Loading Whisper Large v3 Turbo. You can dictate once it's done.")
        try expect(loading.fix == nil, "it ends by itself")
    }

    private static func aFailureSaysWhatFailedAndWhy() throws {
        let download = DictationObstacle.failed(
            model: "Parakeet TDT v3",
            isDownloaded: false,
            reason: "The network connection was lost."
        )
        try expect(download.title, "Download failed")
        try expect(download.explanation, "Parakeet TDT v3 couldn't be downloaded. The network connection was lost.")
        try expect(download.fix == .retry, "worth another try")

        let load = DictationObstacle.failed(model: "Parakeet TDT v3", isDownloaded: true, reason: nil)
        try expect(load.title, "Model failed to load")
        try expect(load.explanation, "Parakeet TDT v3 couldn't be loaded.")
        try expect(load.fix == .retry, "worth another try")
    }
}
