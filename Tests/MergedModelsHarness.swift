import Foundation

struct MergedModelsHarnessFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw MergedModelsHarnessFailure(description: message) }
}

/// Runs on the app's own catalog and `ModelStorage`, once per slice, in a home
/// folder the script makes for it.
@main
struct MergedModelsHarness {
    private static let turbo = "whisper-large-v3-turbo"
    private static let large = "whisper-large-v3"
    private static let currentVariant = "openai_whisper-large-v3-v20240930_turbo"
    private static let olderVariant = "openai_whisper-large-v3-v20240930"

    static func main() throws {
        // Everything below deletes model folders, so never in the real home.
        try expect(ModelStorage.whisperKitBaseURL.path.contains("/merged-models-home-"),
                   "run by the script, with CFFIXED_USER_HOME set: \(ModelStorage.whisperKitBaseURL.path)")
        try eachSliceListsItsLocalModels()
        try mergedIdsResolveToALiveModel()
        try olderVariantsBelongToNoRow()
        try otherIdsStayThemselves()
        #if arch(x86_64)
        try intelKeepsTheRealLargeV3()
        try intelNeverTouchesTheOtherModelsFiles()
        #else
        try everyPairOfFoldersLoadsAndCleansUp()
        try cancellingADownloadKeepsAWholeOlderCopy()
        try deletingTheModelLeavesNothing()
        try cleaningUpTwiceIsFine()
        try anOlderCopyThatDoesNotLoadIsReplacedByAnOrdinaryDownload()
        #endif
        try aRepairLeavesTheModel()
        try onlyFetchingMessagesTurnALoadIntoADownload()
        try storedPicksTakeTheCurrentID()
        try onlyTheReleaseCleansUp()
        print("Merged models harness passed (\(slice))")
    }

    // MARK: - Catalog

    #if arch(x86_64)
    private static let slice = "Intel"
    #else
    private static let slice = "Apple Silicon"
    #endif

    private static func eachSliceListsItsLocalModels() throws {
        let local = ModelCatalog.all.filter { !$0.isCloud }.map(\.id)
        #if arch(x86_64)
        let expected = ["parakeet-tdt-v3", turbo, large, "whisper-small", "whisper-base", "whisper-tiny"]
        #else
        let expected = ["parakeet-tdt-v3", turbo, "whisper-small", "whisper-base", "whisper-tiny"]
        #endif
        try expect(local == expected, "the local models, in order: \(local)")
        try expect(Set(ModelCatalog.all.map(\.id)).count == ModelCatalog.all.count, "no id is listed twice")
    }

    private static func mergedIdsResolveToALiveModel() throws {
        #if !arch(x86_64)
        try expect(MergedModels.ids == [large: turbo], "what is merged: \(MergedModels.ids)")
        #endif
        let live = Set(ModelCatalog.all.map(\.id))
        for (merged, target) in MergedModels.ids {
            try expect(!live.contains(merged), "\(merged) isn't also a model of its own")
            try expect(live.contains(target), "\(target), for \(merged), is in the catalog")
            try expect(MergedModels.currentID(for: merged) == target, "\(merged) is \(target)")
            try expect(MergedModels.currentID(for: target) == target, "and \(target) is final")
            try expect(ModelCatalog.model(for: merged)?.id == target, "\(merged) resolves to \(target)")
            try expect(ModelCatalog.openModel(for: merged)?.id == target, "so does Transcribe Again")
            try expect(ModelCatalog.choices(keeping: merged) == ModelCatalog.choices(keeping: target),
                       "a picker keeping \(merged) lists what one keeping \(target) does, once")
        }
    }

    /// Cleaning up an older copy deletes its folder, which must be nobody's.
    private static func olderVariantsBelongToNoRow() throws {
        let rows = ModelCatalog.all.filter { $0.backend == .whisperKit }.map(\.backendModelId)
        #if !arch(x86_64)
        try expect(MergedModels.olderVariants == [currentVariant: olderVariant], "the folders of what is merged")
        #endif
        for (variant, older) in MergedModels.olderVariants {
            try expect(rows.filter { $0 == variant }.count == 1, "\(variant) is what one row downloads")
            try expect(!rows.contains(older), "\(older) is downloaded by none")
        }
    }

    private static func otherIdsStayThemselves() throws {
        for model in ModelCatalog.all {
            try expect(ModelCatalog.model(for: model.id) == model, "\(model.id) is its own model")
            try expect(MergedModels.currentID(for: model.id) == model.id, "\(model.id) isn't renamed")
        }
        // Groq runs the real Large v3, under an id of its own.
        try expect(ModelCatalog.model(for: "groq-whisper-large-v3")?.backendModelId == "whisper-large-v3", "Groq's is untouched")
        let unknown = "a-model-from-a-newer-version"
        try expect(MergedModels.currentID(for: unknown) == unknown && ModelCatalog.model(for: unknown) == nil,
                   "an unknown id stays unknown")
    }

    // MARK: - Folders

    /// How far the download of a folder got.
    private enum Files: CaseIterable {
        case none
        /// Only what the Hub keeps outside the folder.
        case cacheOnly
        case firstBundle
        /// Every bundle a load needs, but not the last one's weights.
        case allButTheLastWeights
        /// Every bundle a load needs, and part of the one it can do without.
        case partOfTheOptionalBundle
        case whole
    }

    private static let bundles = ["AudioEncoder", "MelSpectrogram", "TextDecoder"]
    /// Last on the Hub too. Only Turbo's current folder comes with it.
    private static let optionalBundle = "TextDecoderContextPrefill"

    private static func folder(_ variant: String) -> URL { ModelStorage.whisperKitModelFolder(variant: variant) }
    private static func cache(_ variant: String) -> URL { ModelStorage.whisperKitDownloadCacheFolder(variant: variant) }
    private static func isThere(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private static func write(_ url: URL, bytes: Int = 1) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
    }

    /// Files as the Hub puts them there: one after another, by name.
    private static func lay(_ files: Files, for variant: String) throws {
        for url in [folder(variant), cache(variant)] where isThere(url) {
            try FileManager.default.removeItem(at: url)
        }
        guard files != .none else { return }
        try write(cache(variant).appendingPathComponent("AudioEncoder.mlmodelc/weights/weight.bin.etag.incomplete"))
        guard files != .cacheOnly else { return }
        var laid = files == .firstBundle ? Array(bundles.prefix(1)) : bundles
        if files == .partOfTheOptionalBundle || (files == .whole && variant == currentVariant) { laid.append(optionalBundle) }
        for bundle in laid {
            let url = folder(variant).appendingPathComponent("\(bundle).mlmodelc")
            try write(url.appendingPathComponent("analytics/coremldata.bin"))
            try write(url.appendingPathComponent("coremldata.bin"))
            if files == .whole || files == .firstBundle || bundle != laid.last {
                // Sizes that tell the two folders apart.
                try write(url.appendingPathComponent("weights/weight.bin"), bytes: variant == olderVariant ? 40_000 : 200_000)
            }
        }
        if files == .whole { try write(folder(variant).appendingPathComponent("config.json")) }
    }

    private static func model(_ id: String) throws -> ModelDescriptor {
        guard let model = ModelCatalog.model(for: id) else {
            throw MergedModelsHarnessFailure(description: "\(id) isn't in the catalog")
        }
        return model
    }

    #if !arch(x86_64)
    private static func everyPairOfFoldersLoadsAndCleansUp() throws {
        let turbo = try model(turbo)
        for current in Files.allCases {
            for older in Files.allCases {
                let pair = "current \(current), older \(older)"
                try lay(current, for: currentVariant)
                try lay(older, for: olderVariant)

                let loads = current == .whole ? currentVariant : older == .whole ? olderVariant : nil
                let copies = ModelStorage.whisperKitCopies(variant: turbo.backendModelId)
                try expect(copies.loadable?.folder == loads.map(folder), "\(pair): loads \(loads ?? "nothing")")
                try expect(ModelStorage.isWhole(turbo) == (loads != nil), "\(pair): installed only if something loads")
                try expect(ModelStorage.isDownloaded(turbo, readiness: .notInstalled) == (loads != nil), "\(pair): and offline")
                try expect(ModelStorage.location(for: turbo) == folder(loads ?? currentVariant), "\(pair): where it is")
                try expect(ModelStorage.downloadFolder(for: turbo) == folder(currentVariant), "\(pair): where it downloads to")
                try expect(ModelStorage.isDownloadWhole(turbo) == (current == .whole), "\(pair): and whether that is whole")
                if let loads {
                    let size = ModelStorage.diskUsageBytes(turbo)
                    try expect(loads == olderVariant ? (1..<400_000).contains(size) : size > 600_000,
                               "\(pair): sized by the folder it loads: \(size)")
                }

                let spare = copies.spareOlder
                let isOnlyWholeCopy = older == .whole && current != .whole
                try expect((spare != nil) == (older != .none && !isOnlyWholeCopy), "\(pair): spare is \(spare as Any)")
                try spare?.remove()
                try expect(isThere(folder(olderVariant)) == isOnlyWholeCopy && isThere(cache(olderVariant)) == isOnlyWholeCopy,
                           "\(pair): the older copy stays only as the one whole copy")
                try expect(isThere(folder(currentVariant)) == ![.none, .cacheOnly].contains(current)
                               && isThere(cache(currentVariant)) == (current != .none),
                           "\(pair): cleaning up leaves the current copy as it was")
                try expect(copies.loadable?.folder == loads.map(folder), "\(pair): and what loads is the same")
                try expect(copies.spareOlder == nil, "\(pair): nothing is left to clean up")
            }
        }
    }

    /// Cancel Download, and what a cancel just before a quit left to remove.
    private static func cancellingADownloadKeepsAWholeOlderCopy() throws {
        let turbo = try model(turbo)
        for current in Files.allCases {
            for older in Files.allCases {
                let pair = "current \(current), older \(older)"
                try lay(current, for: currentVariant)
                try lay(older, for: olderVariant)
                try ModelStorage.deleteDownload(of: turbo)
                try expect(!isThere(folder(currentVariant)) && !isThere(cache(currentVariant)), "\(pair): the download is gone")
                try expect(isThere(folder(olderVariant)) == ![.none, .cacheOnly].contains(older)
                               && isThere(cache(olderVariant)) == (older != .none),
                           "\(pair): the older copy isn't touched")
                try expect(ModelStorage.isWhole(turbo) == (older == .whole), "\(pair): and still loads if it was whole")
            }
        }
    }

    private static func deletingTheModelLeavesNothing() throws {
        let turbo = try model(turbo)
        let neighbour = "openai_whisper-tiny"
        for current in Files.allCases {
            for older in Files.allCases {
                let pair = "current \(current), older \(older)"
                try lay(current, for: currentVariant)
                try lay(older, for: olderVariant)
                try lay(.whole, for: neighbour)
                try ModelStorage.delete(turbo)
                for variant in [currentVariant, olderVariant] {
                    try expect(!isThere(folder(variant)) && !isThere(cache(variant)), "\(pair): \(variant) is gone")
                }
                try expect(!ModelStorage.isWhole(turbo), "\(pair): not installed")
                try expect(ModelStorage.isWhole(try model("whisper-tiny")) && isThere(cache(neighbour)),
                           "\(pair): the other models stay")
            }
        }
    }

    /// Delete Model while the cleanup at launch is at the same folder.
    private static func cleaningUpTwiceIsFine() throws {
        try lay(.whole, for: currentVariant)
        try lay(.whole, for: olderVariant)
        let spare = ModelStorage.whisperKitCopies(variant: currentVariant).spareOlder
        try spare?.remove()
        try spare?.remove()
        try expect(spare != nil && !isThere(folder(olderVariant)), "removed once, and the second time is no error")
    }

    /// Review: with only an older copy, which didn't load, the engine went on
    /// to download 1.6 GB as if it were still loading. What the registry does
    /// with the engine's progress and with Cancel, on the same files.
    private static func anOlderCopyThatDoesNotLoadIsReplacedByAnOrdinaryDownload() throws {
        let turbo = try model(turbo)
        for current in Files.allCases where current != .whole {
            try lay(current, for: currentVariant)
            try lay(.whole, for: olderVariant)
            var ledger = ModelDownloadLedger()
            ledger.began(turbo.id, isDownload: !ModelStorage.isDownloaded(turbo, readiness: .notInstalled))
            try expect(!ledger.canCancel(turbo.id), "\(current): it begins as a load")

            try expect(!ModelStorage.isDownloadWhole(turbo), "\(current): what follows is no repair")
            ledger.turnedIntoDownload(turbo.id, isRepair: ModelStorage.isDownloadWhole(turbo))
            try lay(.allButTheLastWeights, for: currentVariant)
            try expect(ledger.cancel(turbo.id, isDictationModel: true), "\(current): it can be cancelled")
            try expect(!ledger.keepsFilesOnCancel(turbo.id), "\(current): and its files go")
            try ModelStorage.deleteDownload(of: turbo)
            try expect(!isThere(folder(currentVariant)) && !isThere(cache(currentVariant)), "\(current): all of them")
            try expect(ModelStorage.whisperKitCopies(variant: currentVariant).loadable?.folder == folder(olderVariant),
                       "\(current): the older copy is there still")
            try expect(ledger.skipsLaunchDownload(of: turbo.id), "\(current): and the next launch doesn't try again")
        }
    }
    #else
    private static func intelKeepsTheRealLargeV3() throws {
        try expect(MergedModels.ids.isEmpty && MergedModels.olderVariants.isEmpty, "nothing is merged on Intel")
        let model = try model(large)
        try expect(model.id == large && model.displayName == "Whisper Large v3", "a model of its own")
        try expect(model.approxSizeMB == 1161 && model.notes.contains("slow on an Intel Mac"), "with transcribe.cpp's size and note")
        try expect(TranscribeCppModel.model(forCatalogID: large)?.fileName == "whisper-large-v3-Q5_K_M.gguf", "and the real weights")
    }

    /// Core ML folders left from before v0.2.8, and the GGUF folders.
    private static func intelNeverTouchesTheOtherModelsFiles() throws {
        for (deleted, kept, keptVariant) in [(turbo, large, olderVariant), (large, turbo, currentVariant)] {
            let deletedModel = try model(deleted), keptModel = try model(kept)
            for remove in [ModelStorage.delete, ModelStorage.deleteDownload] {
                try lay(.whole, for: currentVariant)
                try lay(.whole, for: olderVariant)
                for id in [turbo, large] {
                    try write(TranscribeCppModel.model(forCatalogID: id)!.fileURL)
                }
                try expect(ModelStorage.location(for: deletedModel) == TranscribeCppModel.model(forCatalogID: deleted)?.folder,
                           "\(deleted) is where transcribe.cpp keeps it")
                try remove(deletedModel)
                try expect(!isThere(folder(deletedModel.backendModelId)) && !isThere(cache(deletedModel.backendModelId))
                               && !isThere(ModelStorage.location(for: deletedModel)!),
                           "\(deleted) is gone")
                try expect(isThere(folder(keptVariant)) && isThere(cache(keptVariant))
                               && isThere(ModelStorage.location(for: keptModel)!),
                           "\(kept) stays")
                try expect(ModelStorage.whisperKitCopies(variant: currentVariant).older == nil, "no older copy to clean up")
            }
        }
    }
    #endif

    // MARK: - Repairs, stored picks and builds

    /// A folder that is whole and still doesn't load: the download adds to it.
    private static func aRepairLeavesTheModel() throws {
        let small = try model("whisper-small")
        #if arch(x86_64)
        let file = TranscribeCppModel.model(forCatalogID: small.id)!
        try write(file.fileURL)
        try FileHandle(forWritingTo: file.fileURL).truncate(atOffset: UInt64(file.byteCount))
        #else
        try lay(.whole, for: small.backendModelId)
        #endif
        try expect(ModelStorage.isDownloadWhole(small), "what it downloads into is the model itself")
        var ledger = ModelDownloadLedger()
        ledger.began(small.id, isDownload: !ModelStorage.isDownloaded(small, readiness: .notInstalled))
        ledger.turnedIntoDownload(small.id, isRepair: ModelStorage.isDownloadWhole(small))
        try expect(ledger.cancel(small.id) && ledger.keepsFilesOnCancel(small.id), "cancelling the repair leaves it installed")
        try ModelStorage.delete(small)
        try expect(!ModelStorage.isDownloadWhole(small), "and with it gone the next download is an ordinary one")
    }

    /// The engines' own messages, first to last.
    private static func onlyFetchingMessagesTurnALoadIntoADownload() throws {
        func isFetching(_ message: String) -> Bool { ModelReadiness.preparing(fraction: 0, message: message).isFetchingFiles }
        for message in ["Starting…", "Listing files…", "Loading model…", "Compiling AudioEncoder…", "Loading model into memory…", "Ready"] {
            try expect(!isFetching(message), "a load goes through “\(message)”")
        }
        for message in ["Connecting to HuggingFace…", "Downloading 0/24 files", "Downloading 12 MB of 1.16 GB"] {
            try expect(isFetching(message), "only a download says “\(message)”")
        }
        try expect(!ModelReadiness.installed(sizeBytes: 0).isFetchingFiles && !ModelReadiness.failed("Downloading").isFetchingFiles,
                   "and only while it prepares")
    }

    /// Going back to v0.3.25 once the older copy is gone.
    private static func storedPicksTakeTheCurrentID() throws {
        let suite = "merged-models-harness-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for id in [large, turbo, "parakeet-tdt-v3", "a-model-from-a-newer-version"] {
            defaults.set(id, forKey: "pick")
            MergedModels.updateStoredID(forKey: "pick", in: defaults)
            try expect(defaults.string(forKey: "pick") == MergedModels.currentID(for: id), "\(id) is stored as what it stands for")
        }
        MergedModels.updateStoredID(forKey: "never set", in: defaults)
        try expect(defaults.object(forKey: "never set") == nil, "a pick never made stays unset")
    }

    private static func onlyTheReleaseCleansUp() throws {
        try expect(WhisperKitCopies.areCleanedUp(by: "voice-to-text-ai.VoiceToText"), "the release does")
        for other in ["voice-to-text-ai.VoiceToText.dev", "voice-to-text-ai.VoiceToText.qa", "", nil] {
            try expect(!WhisperKitCopies.areCleanedUp(by: other), "\(other ?? "no bundle id") shares its folders, and doesn't")
        }
    }
}
