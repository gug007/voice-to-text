import Foundation

enum ModelStorage {
    nonisolated static var whisperKitBaseURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("VoiceToText/WhisperKit", isDirectory: true)
    }

    nonisolated static var fluidAudioBaseURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("FluidAudio/Models", isDirectory: true)
    }

    /// The folder the model loads from, and is sized by.
    nonisolated static func location(for descriptor: ModelDescriptor) -> URL? {
        #if !arch(x86_64)
        if case .whisperKit = descriptor.backend,
           let copy = whisperKitCopies(variant: descriptor.backendModelId).loadable {
            return copy.folder
        }
        #endif
        return downloadFolder(for: descriptor)
    }

    /// The folder a download of the model writes into.
    nonisolated static func downloadFolder(for descriptor: ModelDescriptor) -> URL? {
        switch descriptor.backend {
        case .fluidAudio:
            #if arch(x86_64)
            // The Intel slice runs the local models on transcribe.cpp, from
            // its own files.
            return TranscribeCppModel.model(forCatalogID: descriptor.id)?.folder
            #else
            return fluidAudioParakeetFolder
            #endif
        case .whisperKit:
            #if arch(x86_64)
            return TranscribeCppModel.model(forCatalogID: descriptor.id)?.folder
            #else
            return whisperKitModelFolder(variant: descriptor.backendModelId)
            #endif
        case .openAI, .openAIRealtime, .elevenLabs, .elevenLabsBatch, .groq:
            return nil
        }
    }

    /// Where FluidAudio keeps Parakeet's CoreML bundles.
    nonisolated static var fluidAudioParakeetFolder: URL {
        fluidAudioBaseURL.appendingPathComponent("parakeet-tdt-0.6b-v3", isDirectory: true)
    }

    /// Where `WhisperKit.download` puts a variant under `whisperKitBaseURL`:
    /// the Hub snapshot of `argmaxinc/whisperkit-coreml`, then the variant's
    /// own folder. `WhisperKitEngine` loads from here without the network.
    nonisolated static func whisperKitModelFolder(variant: String) -> URL {
        whisperKitBaseURL
            .appendingPathComponent("models/argmaxinc/whisperkit-coreml/\(variant)", isDirectory: true)
    }

    /// The Hub's download records for a variant, and the `.incomplete` file
    /// of any download that stopped part way — which it resumes from, and
    /// which can run to hundreds of megabytes outside the model folder.
    nonisolated static func whisperKitDownloadCacheFolder(variant: String) -> URL {
        whisperKitBaseURL
            .appendingPathComponent("models/argmaxinc/whisperkit-coreml/.cache/huggingface/download/\(variant)", isDirectory: true)
    }

    /// The folders `variant` can be loaded from. `WhisperKitEngine` and every
    /// question here about a Whisper model's files go through it, so they
    /// agree on which one that is.
    nonisolated static func whisperKitCopies(variant: String) -> WhisperKitCopies {
        func copy(_ variant: String) -> WhisperKitCopies.Copy {
            WhisperKitCopies.Copy(
                folder: whisperKitModelFolder(variant: variant),
                downloadCache: whisperKitDownloadCacheFolder(variant: variant)
            )
        }
        return WhisperKitCopies(current: copy(variant), older: MergedModels.olderVariants[variant].map(copy))
    }

    /// Where the local models live, for asking its volume how much room is left.
    nonisolated static var modelsVolumeURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    }

    /// Whether the model's folder holds any file. Stops at the first one,
    /// where `installedState` sizes the whole tree.
    static func isInstalled(_ descriptor: ModelDescriptor) -> Bool {
        guard let url = location(for: descriptor) else { return false }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
              let enumerator = FileManager.default.enumerator(
                  at: url,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else { return false }
        return enumerator.nextObject() != nil
    }

    /// Whether the model is downloaded, ready to load without the network:
    /// on disk, and not still being fetched (`readiness`). `isInstalled`
    /// alone is true once the folder holds any file, and a download writes
    /// into that same folder as it goes. The folder must also hold every
    /// file a load needs — Whisper's CoreML bundles (`WhisperKitModelFiles`),
    /// Parakeet's bundles and vocabulary (`ParakeetModelFiles`) — which
    /// catches a download cancelled, dropped or stalled out part way, which
    /// leaves the files it finished behind.
    static func isDownloaded(_ descriptor: ModelDescriptor, readiness: ModelReadiness) -> Bool {
        !readiness.isDownloading && isWhole(descriptor)
    }

    /// Whether the model's folder holds every file a load needs, whoever is
    /// writing into it. What the Models list calls Installed: a download the
    /// app quit in the middle of leaves files behind too, and those are
    /// not a model.
    static func isWhole(_ descriptor: ModelDescriptor) -> Bool {
        guard isInstalled(descriptor) else { return false }
        #if arch(x86_64)
        if !descriptor.isCloud {
            return TranscribeCppModel.model(forCatalogID: descriptor.id)?.isDownloaded() ?? false
        }
        #endif
        switch descriptor.backend {
        case .whisperKit:
            return whisperKitCopies(variant: descriptor.backendModelId).loadable != nil
        case .fluidAudio:
            return location(for: descriptor).map { ParakeetModelFiles.hasRequiredModels(in: $0) } ?? false
        case .openAI, .openAIRealtime, .elevenLabs, .elevenLabsBatch, .groq:
            return true
        }
    }

    /// Whether the whole model is in the folder a download writes into, so one
    /// would only add what a load still missed.
    static func isDownloadWhole(_ descriptor: ModelDescriptor) -> Bool {
        isWhole(descriptor) && location(for: descriptor) == downloadFolder(for: descriptor)
    }

    static func diskUsageBytes(_ descriptor: ModelDescriptor) -> Int64 {
        installedState(descriptor).sizeBytes
    }

    /// Single-pass walk that returns both whether the model directory has
    /// any contents and its total allocated size. Callers that need both
    /// should prefer this over `isInstalled` + `diskUsageBytes`, which would
    /// enumerate the same tree twice.
    static func installedState(_ descriptor: ModelDescriptor) -> (installed: Bool, sizeBytes: Int64) {
        guard let url = location(for: descriptor) else { return (false, 0) }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return (false, 0)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return (false, 0) }

        var total: Int64 = 0
        var hasFiles = false
        for case let fileURL as URL in enumerator {
            hasFiles = true
            let values = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey])
            total += Int64(values?.totalFileAllocatedSize ?? 0)
        }
        return (hasFiles, total)
    }

    /// Deletes every copy of the model there is.
    static func delete(_ descriptor: ModelDescriptor) throws {
        if descriptor.backend == .whisperKit {
            try whisperKitCopies(variant: descriptor.backendModelId).older?.remove()
        }
        try deleteDownload(of: descriptor)
    }

    /// Deletes what a download of the model wrote. An older copy of a Whisper
    /// model stays: it may be the only one that is whole.
    static func deleteDownload(of descriptor: ModelDescriptor) throws {
        #if arch(x86_64)
        // Up to v0.2.6 an Intel Mac could download WhisperKit's CoreML build
        // of a model, and up to v0.2.8 it ran Parakeet's CoreML build; neither
        // runs there now. Deleting the model frees that too.
        let stale: URL?
        switch descriptor.backend {
        case .whisperKit: stale = whisperKitModelFolder(variant: descriptor.backendModelId)
        case .fluidAudio: stale = fluidAudioParakeetFolder
        case .openAI, .openAIRealtime, .elevenLabs, .elevenLabsBatch, .groq: stale = nil
        }
        if let stale, FileManager.default.fileExists(atPath: stale.path) {
            try FileManager.default.removeItem(at: stale)
        }
        #endif
        if descriptor.backend == .whisperKit {
            let cache = whisperKitDownloadCacheFolder(variant: descriptor.backendModelId)
            if FileManager.default.fileExists(atPath: cache.path) {
                try FileManager.default.removeItem(at: cache)
            }
        }
        guard let url = downloadFolder(for: descriptor) else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

extension Int64 {
    nonisolated var formattedDiskSize: String {
        let mb = Double(self) / 1_000_000.0
        if mb >= 1000 {
            return String(format: "%.2f GB", mb / 1000.0)
        }
        if mb >= 1 {
            return String(format: "%.0f MB", mb)
        }
        return String(format: "%.1f KB", Double(self) / 1000.0)
    }
}
