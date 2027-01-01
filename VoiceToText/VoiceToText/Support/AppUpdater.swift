import AppKit
import Foundation
import Network
import Observation
import OSLog
import Security

@Observable
@MainActor
final class AppUpdater {
    static let shared = AppUpdater()

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(latestVersion: String, assetURL: URL, notes: String)
        case downloading(fraction: Double)
        case installing
        /// The new version is on disk but the quit that should have relaunched
        /// into it was cancelled. `relaunches` says whether the helper that
        /// reopens the app on quit is waiting.
        case installed(relaunches: Bool)
        case checkFailed(reason: String)
        /// Still carries the update, so that Try Again installs the same one.
        case installFailed(latestVersion: String, assetURL: URL, notes: String, reason: String)
    }

    private(set) var status: Status = .idle

    /// When GitHub last answered a check (up to date or an update found),
    /// for the Updates pane's "Last checked 5 minutes ago". Persisted.
    private(set) var lastCheckedAt: Date?

    /// Whether the background check (at launch, then daily) runs. On by
    /// default; turning it back on checks right away only if the last check
    /// is a day old or more. Manual "Check Now" works either way.
    var automaticallyChecksForUpdates: Bool {
        didSet {
            guard automaticallyChecksForUpdates != oldValue else { return }
            UserDefaults.standard.set(automaticallyChecksForUpdates, forKey: Self.automaticChecksKey)
            if automaticallyChecksForUpdates, lastCheckIsStale { pendingSleep?.cancel() }
        }
    }

    private var lastCheckIsStale: Bool {
        guard let lastCheckedAt else { return true }
        return Date().timeIntervalSince(lastCheckedAt) >= UpdateCheckPolicy.checkInterval
    }

    /// True from the moment the verified update is swapped in until the app
    /// quits (or the quit is cancelled). A conversation mustn't start then:
    /// the quit would cut it off, and the bundle on disk is already the new one.
    private(set) var isFinishingInstall = false

    /// The user asked for the update during a conversation; it installs when
    /// that is over. See `installWhenConversationEnds()`.
    private(set) var installIsScheduled = false
    @ObservationIgnored private var scheduledInstall: ScheduledInstallPolicy?
    @ObservationIgnored private var scheduledInstallWatch: Task<Void, Never>?
    /// A conversation ended in an error since the wish was made. Kept, because
    /// the error itself is dismissed as soon as its pane is left.
    @ObservationIgnored private var conversationFailed = false
    /// One whose transcript had already failed when the wish was made.
    @ObservationIgnored private var oldFailedConversation: UUID?

    var currentVersion: String { Self.runningVersion }

    private nonisolated static var runningVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
    }

    private nonisolated static let repo = "gug007/voice-to-text"
    nonisolated static let repositoryURL = URL(string: "https://github.com/\(repo)")!
    /// Where every failed or refused install sends the user: the latest
    /// release's page, to download the DMG and install it by hand.
    nonisolated static let releasesPageURL = URL(string: "https://github.com/\(repo)/releases/latest")!

    private static let skippedVersionKey = "updater.skippedVersion"
    private static let postponedVersionKey = "updater.postponedVersion"
    private static let postponedAtKey = "updater.postponedAt"
    private static let lastCheckedKey = "updater.lastCheckedAt"
    private static let automaticChecksKey = "updater.automaticChecks"

    /// The newest release the last answered check found, while it's newer
    /// than this build. Kept apart from `status` so an install that fails, or
    /// a background check that can't get through, doesn't hide it.
    private(set) var availableVersion: String?

    /// The GitHub page of the release `availableVersion` came from, for the
    /// Updates pane's "Full release notes" link, which falls back to the
    /// latest release's page — the same one — should the API leave it out.
    private(set) var availableReleasePage: URL?

    /// The version "Skip This Version" was pressed for. Mirrored from
    /// UserDefaults so the indicators drop it the moment it's skipped.
    private(set) var skippedVersion: String?

    /// The update the menu bar item and the sidebar badge point at, or nil
    /// when there's nothing to point at.
    var indicatedVersion: String? {
        var isInstalled = false
        if case .installed = status { isInstalled = true }
        return UpdateCheckPolicy.indicatedVersion(
            available: availableVersion,
            running: currentVersion,
            skippedVersion: skippedVersion,
            isInstalled: isInstalled
        )
    }

    /// What the floating card offers (`UpdateCardPanel`), from the check that
    /// found it until it is answered.
    private(set) var cardOffer: UpdateOffer?
    @ObservationIgnored private var postponement: UpdateCheckPolicy.Postponement?
    /// Whether any check this session has had an answer from GitHub. Only
    /// the first answer may prompt.
    @ObservationIgnored private var hasAnsweredCheck = false
    @ObservationIgnored private var lastFailure: UpdateCheckPolicy.Failure?
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private var notBefore: Date?
    @ObservationIgnored private var lastAttemptAt: Date?
    /// The wait before the next background check, cancelled to check early
    /// when the network comes back.
    @ObservationIgnored private var pendingSleep: Task<Void, Never>?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?

    private init() {
        let defaults = UserDefaults.standard
        skippedVersion = defaults.string(forKey: Self.skippedVersionKey)
        if let version = defaults.string(forKey: Self.postponedVersionKey),
           let date = defaults.object(forKey: Self.postponedAtKey) as? Date {
            postponement = UpdateCheckPolicy.Postponement(version: version, date: date)
        }
        lastCheckedAt = defaults.object(forKey: Self.lastCheckedKey) as? Date
        automaticallyChecksForUpdates = defaults.object(forKey: Self.automaticChecksKey) as? Bool ?? true
    }

    /// Background auto-check loop. Checks once on start, then on the cadence
    /// `UpdateCheckPolicy` sets: a short backoff after a failure, every 24h
    /// otherwise, and early when the network returns after a failure. While
    /// `automaticallyChecksForUpdates` is off it only waits.
    /// No-op in Debug builds so local runs don't thrash the GitHub API.
    func autoCheckLoop() async {
        // A crash or a failure mid-install can leave a staging copy or the old
        // bundle's backup beside the app; this runs once per launch.
        await Task.detached(priority: .utility) { Self.removeInstallLeftovers() }.value
        #if DEBUG
        // `-debugUpdateOffer 9.9.9`: the card, with nothing behind it to install.
        if let version = UserDefaults.standard.string(forKey: "debugUpdateOffer") {
            availableVersion = version
            status = .available(
                latestVersion: version,
                assetURL: Self.releasesPageURL,
                notes: "### New\n- Searching History shows how many matches an open transcript has, and steps through them."
            )
            offerAvailableUpdate(isFirstAnsweredCheck: true)
        }
        return
        #else
        startNetworkMonitor()
        while !Task.isCancelled {
            guard automaticallyChecksForUpdates else {
                await sleepUntilNextCheck(UpdateCheckPolicy.checkInterval)
                continue
            }
            let isFirstAnsweredCheck = !hasAnsweredCheck
            if await checkForUpdate(silent: true) == .answered {
                offerAvailableUpdate(isFirstAnsweredCheck: isFirstAnsweredCheck)
            }
            let delay = UpdateCheckPolicy.nextCheckDelay(
                after: lastFailure,
                consecutiveFailures: consecutiveFailures
            )
            await sleepUntilNextCheck(delay)
        }
        #endif
    }

    private func sleepUntilNextCheck(_ delay: TimeInterval) async {
        let sleeper = Task<Void, Never> { try? await Task.sleep(for: .seconds(delay)) }
        pendingSleep = sleeper
        await withTaskCancellationHandler {
            await sleeper.value
        } onCancel: {
            sleeper.cancel()
        }
        pendingSleep = nil
    }

    // MARK: - Network

    private func startNetworkMonitor() {
        guard pathMonitor == nil else { return }
        pathMonitor = Self.makePathMonitor()
    }

    /// Built outside the main actor: the handler runs on the monitor's queue,
    /// where a closure inferred as main-actor isolated would trap.
    private nonisolated static func makePathMonitor() -> NWPathMonitor {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in AppUpdater.shared.networkBecameAvailable() }
        }
        monitor.start(queue: DispatchQueue(label: "voice-to-text-ai.VoiceToText.updater.network", qos: .utility))
        return monitor
    }

    /// A check that failed for want of a connection shouldn't wait out its
    /// backoff (up to a day) once there is one again.
    private func networkBecameAvailable() {
        guard automaticallyChecksForUpdates,
              let pendingSleep,
              UpdateCheckPolicy.shouldCheckWhenNetworkReturns(
                  lastFailure: lastFailure,
                  notBefore: notBefore,
                  lastAttemptAt: lastAttemptAt,
                  now: Date()
              ) else { return }
        AppLog.app.notice("Network is back; checking for updates now")
        pendingSleep.cancel()
    }

    // MARK: - Offer

    /// Puts the update a background check just found on the floating card, when
    /// the policy says this is the moment. Everything else is left to the
    /// indicators.
    private func offerAvailableUpdate(isFirstAnsweredCheck: Bool) {
        guard !installIsScheduled, case .available(let latest, _, let notes) = status else { return }
        let offer = UpdateCheckPolicy.offer(
            latest: latest,
            running: currentVersion,
            skippedVersion: skippedVersion,
            postponement: postponement,
            isFirstAnsweredCheck: isFirstAnsweredCheck,
            now: Date()
        )
        guard offer == .prompt else { return }
        cardOffer = UpdateOffer(version: latest, notes: notes)
        UpdateCardPanel.shared.follow()
    }

    /// Install on the card: the Updates pane shows the progress, and the
    /// reason if it fails.
    func installFromCard() {
        cardOffer = nil
        WindowOpener.shared.showMain(section: .updates)
        Task {
            // A background check holds the update back while it asks again.
            while status == .checking { try? await Task.sleep(for: .milliseconds(200)) }
            await installUpdate()
        }
    }

    /// Later on the card. The indicators stay.
    func postponeOffer() {
        guard let version = cardOffer?.version else { return }
        cardOffer = nil
        let now = Date()
        postponement = UpdateCheckPolicy.Postponement(version: version, date: now)
        UserDefaults.standard.set(version, forKey: Self.postponedVersionKey)
        UserDefaults.standard.set(now, forKey: Self.postponedAtKey)
    }

    /// Skip This Version on the card.
    func skipOffer() {
        guard let version = cardOffer?.version else { return }
        cardOffer = nil
        skipVersion(version)
    }

    /// Whether the card has to stay out of the way: a dictation, a
    /// conversation, a call prompt, or setup in the window.
    var cardMustWait: Bool {
        isUserBusy
            || ExternalDictationSession.shared.isActive
            || CallPromptController.shared.prompt != nil
            || isSetupShowing
    }

    private var isSetupShowing: Bool {
        guard !MicPermission.isGranted || FirstRunSetupStore.shared.plan != nil else { return false }
        return NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
    }

    /// Recording, transcribing, reviewing — or idle with a card still up that
    /// the user can act on: a discard's Undo, or a failure card's Retry.
    private var isUserBusy: Bool {
        if MeetingController.shared.hasPendingWork { return true }
        if DictationController.shared.isHoldingUserAttention { return true }
        switch DictationController.shared.state {
        case .idle, .error: return false
        case .preparing, .recording, .transcribing, .reviewing, .delivering: return true
        }
    }

    private func skipVersion(_ version: String) {
        skippedVersion = version
        UserDefaults.standard.set(version, forKey: Self.skippedVersionKey)
        // The later answer wins. An older skip doesn't stand in the way of
        // asking for that version afterwards.
        cancelScheduledInstall()
    }

    // MARK: - Check

    enum CheckOutcome: Equatable {
        /// GitHub answered: up to date, or an update is available.
        case answered
        case failed
        /// Not run: another check, a download or an install is under way, or
        /// the update is already installed.
        case skipped
    }

    /// - Parameter silent: When true (background checks), a failure leaves
    ///   the status as it was instead of surfacing `.checkFailed` to the
    ///   Updates pane, so an update found earlier stays on offer.
    @discardableResult
    func checkForUpdate(silent: Bool = false) async -> CheckOutcome {
        switch status {
        case .installed:
            // The running version predates the one already on disk, so a check
            // would offer it again.
            return .skipped
        case .checking, .downloading, .installing:
            // A check now would overwrite the progress the pane is showing.
            return .skipped
        case .idle, .upToDate, .available, .checkFailed, .installFailed:
            break
        }
        let previous = status
        status = .checking
        lastAttemptAt = Date()
        do {
            let release = try await fetchLatestRelease()
            let latest = UpdateEligibility.stripV(release.tagName)
            let current = UpdateEligibility.stripV(currentVersion)
            guard UpdateEligibility.isNewer(latest: latest, current: current) else {
                recordAnswer()
                availableVersion = nil
                availableReleasePage = nil
                cardOffer = nil
                status = .upToDate
                return .answered
            }
            guard let asset = release.assets.first(where: { asset in
                asset.name.hasPrefix("VoiceToText-") && asset.name.hasSuffix(".dmg")
            }) else {
                throw UpdaterError.missingAsset(version: latest)
            }
            recordAnswer()
            availableVersion = latest
            availableReleasePage = release.htmlURL
            status = .available(
                latestVersion: latest,
                assetURL: asset.browserDownloadURL,
                notes: release.body ?? ""
            )
            if cardOffer != nil { cardOffer = UpdateOffer(version: latest, notes: release.body ?? "") }
            return .answered
        } catch {
            recordFailure(Self.checkFailure(for: error))
            AppLog.app.notice("Update check failed (\(self.consecutiveFailures, privacy: .public) in a row): \(error.localizedDescription, privacy: .public)")
            status = silent ? previous : .checkFailed(reason: error.localizedDescription)
            if !silent { cardOffer = nil }
            return .failed
        }
    }

    private func recordAnswer() {
        hasAnsweredCheck = true
        let now = Date()
        lastCheckedAt = now
        UserDefaults.standard.set(now, forKey: Self.lastCheckedKey)
        lastFailure = nil
        consecutiveFailures = 0
        notBefore = nil
    }

    private func recordFailure(_ failure: UpdateCheckPolicy.Failure) {
        lastFailure = failure
        consecutiveFailures += 1
        notBefore = UpdateCheckPolicy.notBefore(after: failure, now: Date())
    }

    private static func checkFailure(for error: Error) -> UpdateCheckPolicy.Failure {
        switch error as? UpdaterError {
        case .httpStatus(let code, let retryAfter):
            return UpdateCheckPolicy.failure(forHTTPStatus: code, retryAfter: retryAfter)
        case .missingAsset:
            // Most likely published moments before its DMG finished uploading.
            return .transient
        case .network, .install, .unverifiableBuild, nil:
            return UpdateCheckPolicy.failure(for: error)
        }
    }

    // MARK: - Install when the conversation ends

    /// Takes the user's word now for an install that has to wait: the app
    /// quits to update, which would cut off the conversation in progress.
    /// `ScheduledInstallPolicy` decides when; the install is the button's own.
    func installWhenConversationEnds() {
        guard let offered, case .available(let version, _, _) = offered, !installIsScheduled else { return }
        status = offered
        scheduledInstall = ScheduledInstallPolicy(version: version)
        conversationFailed = false
        oldFailedConversation = TranscriptRegenerator.shared.failedConversation?.id
        installIsScheduled = true
        watchForFailedConversation()
        AppLog.app.notice("Update \(version, privacy: .public) will install when the conversation ends")
        cardOffer = nil
        // A clock rather than observation: a dictation over the local API and
        // an open dialog have nothing to observe, and one clock covers all.
        scheduledInstallWatch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, await self.advanceScheduledInstall() else { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func cancelScheduledInstall() {
        guard installIsScheduled else { return }
        installIsScheduled = false
        scheduledInstall = nil
        scheduledInstallWatch?.cancel()
        scheduledInstallWatch = nil
        AppLog.app.notice("The scheduled update install is off")
    }

    /// One look at whether it is time. False once there is nothing left to
    /// wait for.
    private func advanceScheduledInstall() async -> Bool {
        guard var policy = scheduledInstall else { return false }
        let decision = policy.update(
            offer: scheduledOffer,
            conversation: conversationOutcome,
            isClear: isClearForInstall,
            now: ProcessInfo.processInfo.systemUptime
        )
        scheduledInstall = policy
        switch decision {
        case .wait:
            return true
        case .drop:
            cancelScheduledInstall()
            return false
        case .install:
            await installUpdate(scheduled: true)
            // Still on offer: a conversation started during the download, and
            // the wish waits for that one too. Anything else is the end of
            // it, a failure included, so this never tries twice on its own.
            guard case .available(let version, _, _) = status, MeetingController.shared.hasPendingWork else {
                cancelScheduledInstall()
                return false
            }
            scheduledInstall = ScheduledInstallPolicy(version: version)
            return true
        }
    }

    private var scheduledOffer: ScheduledInstallPolicy.Offer {
        switch status {
        case .available(let version, _, _): return .available(version: version)
        case .checking: return .checking
        case .idle, .upToDate, .downloading, .installing, .installed, .checkFailed, .installFailed: return .gone
        }
    }

    private var conversationOutcome: ScheduledInstallPolicy.Conversation {
        if conversationFailed { return .failed }
        if let failed = TranscriptRegenerator.shared.failedConversation, failed.id != oldFailedConversation {
            return .failed
        }
        let meeting = MeetingController.shared
        // Before the state: an error stays on it while the next one starts.
        if meeting.hasPendingWork { return .inProgress }
        if case .error = meeting.state { return .failed }
        return .over
    }

    private func watchForFailedConversation() {
        withObservationTracking {
            _ = MeetingController.shared.state
        } onChange: {
            Task { @MainActor in
                let updater = AppUpdater.shared
                guard updater.installIsScheduled else { return }
                if case .error = MeetingController.shared.state { updater.conversationFailed = true }
                updater.watchForFailedConversation()
            }
        }
    }

    /// Nothing but a conversation in the way of an install nobody clicked
    /// just now. More than `isUserBusy`, which only keeps a prompt from
    /// landing on top of something: this one quits the app.
    private var isClearForInstall: Bool {
        !isUserBusy
            && !ExternalDictationSession.shared.isActive
            && TranscriptInsightGenerator.shared.running.isEmpty
            && RecordingHistoryStore.shared.inFlightIDs.isEmpty
            // A copy cut short would leave half a file behind.
            && RecordingExport.running == 0
            && ModelRegistry.shared.downloads.downloading.isEmpty
            // Quitting would make what was just thrown away final before its Undo is up.
            && MeetingController.shared.discarded == nil
            && !RecordingHistoryStore.shared.hasOpenUndo
            && NSApp.modalWindow == nil
            // An open editor or question.
            && !NSApp.windows.contains { $0.attachedSheet != nil }
            // Text being typed in a popover. AppKit names its window's class
            // and offers nothing better to ask.
            && !NSApp.windows.contains { $0.isVisible && $0.className.contains("Popover") }
    }

    /// The update there is to install, as it was on offer: the one a check
    /// found, or the one whose install just failed.
    private var offered: Status? {
        switch status {
        case .available: return status
        case .installFailed(let version, let url, let notes, _):
            return .available(latestVersion: version, assetURL: url, notes: notes)
        case .idle, .checking, .upToDate, .downloading, .installing, .installed, .checkFailed: return nil
        }
    }

    /// - Parameter scheduled: When true, the user asked earlier
    ///   (`installWhenConversationEnds`) and may be doing something else by
    ///   now: nothing alerts, and the quit waits for whatever they started
    ///   while the update downloaded.
    func installUpdate(scheduled: Bool = false) async {
        guard let available = offered, case .available(let version, let url, let notes) = available else { return }
        func failed(_ error: Error) -> Status {
            .installFailed(latestVersion: version, assetURL: url, notes: notes, reason: error.localizedDescription)
        }
        if scheduled {
            guard !MeetingController.shared.hasPendingWork else { return }
        } else {
            guard !conversationBlocksInstall() else { return }
            // Installing now; a wish for later is answered by it.
            cancelScheduledInstall()
            cardOffer = nil
        }
        // stageUpdate enforces this before anything is copied; checking here as
        // well saves a download that could never be installed.
        guard CodeSigning.runningIdentity() != nil else {
            status = failed(UpdaterError.unverifiableBuild)
            return
        }
        do {
            status = .downloading(fraction: 0)
            let dmgURL = try await downloadDMG(from: url) { [weak self] pct in
                Task { @MainActor [weak self] in
                    // One that arrives late must not cover what came of the
                    // download.
                    guard let self, case .downloading = self.status else { return }
                    self.status = .downloading(fraction: pct)
                }
            }
            // A conversation started while the update downloaded. The Updates
            // pane already says why Install is unavailable; an alert here would
            // steal focus in the middle of the meeting.
            if MeetingController.shared.hasPendingWork {
                try? FileManager.default.removeItem(at: dmgURL)
                status = available
                return
            }
            status = .installing
            // Mounting, copying and verifying block on hdiutil/ditto — keep them
            // off the main actor.
            let staged = try await Task.detached { try Self.stageUpdate(dmgURL: dmgURL) }.value
            if scheduled {
                // On offer again while it waits, so the pane says what for and
                // keeps its Cancel.
                status = available
                var quiet = ScheduledInstallPolicy.Quiet()
                // A conversation isn't waited out here: `finishInstall` puts
                // the update back on offer, and the wish with it.
                while installIsScheduled, !MeetingController.shared.hasPendingWork,
                      !quiet.hasSettled(isClear: isClearForInstall, now: ProcessInfo.processInfo.systemUptime) {
                    try? await Task.sleep(for: .seconds(1))
                }
                // Called off, or a conversation that started and failed
                // meanwhile has something to say first.
                guard installIsScheduled, conversationOutcome != .failed else {
                    try? FileManager.default.removeItem(at: staged)
                    return
                }
                status = .installing
            }
            try finishInstall(staged: staged, version: version, available: available)
        } catch {
            AppLog.dictation.error("Update install failed: \(error.localizedDescription)")
            status = failed(error)
        }
    }

    /// Swaps the verified update in and quits, in one main-actor turn, so no
    /// conversation can start between the busy check and the quit: one that
    /// did would face a quit prompt with the old bundle already replaced.
    /// On success the process exits; returning means the swap was called off
    /// or the quit was cancelled.
    private func finishInstall(staged: URL, version: String, available: Status) throws {
        guard !MeetingController.shared.hasPendingWork else {
            // Started while the update was being copied and checked. Keep the
            // running app as it is; the update stays available.
            try? FileManager.default.removeItem(at: staged)
            status = available
            return
        }
        isFinishingInstall = true
        do {
            try Self.swapIn(staged: staged)
        } catch {
            isFinishingInstall = false
            throw error
        }
        let relaunches = BundleInstaller.openAfterExit(Bundle.main.bundleURL)
        if !relaunches {
            AppLog.app.error("Couldn't start the relaunch helper")
            // Installed all the same; it just can't reopen itself.
            let alert = NSAlert()
            alert.messageText = "VoiceToText \(version) is installed"
            alert.informativeText = "VoiceToText couldn't reopen itself after the update. It quits now; open it again from your Applications folder."
            alert.addButton(withTitle: "Quit")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        NSApp.terminate(nil)
        // Only reached when the quit was cancelled.
        isFinishingInstall = false
        status = .installed(relaunches: relaunches)
    }

    /// Installing quits and relaunches the app, which would cut off a
    /// conversation that is recording or a transcript under way, so it's
    /// refused with a word of why, and the offer to do it afterwards. Never
    /// deferred without asking: an app that quits by itself the moment a
    /// meeting ends is a surprise unless it was asked to. The update stays
    /// available. Returns true when the install must not go ahead.
    private func conversationBlocksInstall() -> Bool {
        guard MeetingController.shared.hasPendingWork else { return false }
        let alert = NSAlert()
        alert.messageText = MeetingController.shared.isRecorderBusy
            ? "Finish the conversation first"
            : "A recording is still being transcribed"
        alert.informativeText = "Installing the update quits and relaunches VoiceToText, which would cut off what's recording or being transcribed. It can install once everything is saved and transcribed, or later from Settings → Updates."
        alert.addButton(withTitle: "Install When It Ends")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            installWhenConversationEnds()
        }
        return true
    }

    // MARK: - GitHub API

    private struct Release: Decodable {
        let tagName: String
        let body: String?
        let htmlURL: URL?
        let assets: [Asset]
        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case body
            case htmlURL = "html_url"
            case assets
        }
    }

    private struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL
        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    private func fetchLatestRelease() async throws -> Release {
        let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdaterError.network("Invalid response")
        }
        guard http.statusCode == 200 else {
            throw UpdaterError.httpStatus(
                http.statusCode,
                retryAfter: UpdateCheckPolicy.retryAfter(
                    retryAfterHeader: http.value(forHTTPHeaderField: "Retry-After"),
                    rateLimitRemaining: http.value(forHTTPHeaderField: "X-RateLimit-Remaining"),
                    rateLimitReset: http.value(forHTTPHeaderField: "X-RateLimit-Reset"),
                    now: Date()
                )
            )
        }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    // MARK: - Download

    private func downloadDMG(
        from url: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            let delegate = DownloadDelegate(progress: progress) { result in
                cont.resume(with: result)
            }
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForResource = 600
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            delegate.session = session
            let task = session.downloadTask(with: url)
            task.resume()
        }
    }

    // MARK: - Install

    /// Mounts the DMG, copies its app beside the running one and verifies the
    /// copy. Returns the verified staging copy; leaves nothing behind (mount,
    /// DMG, partial or rejected copy) when it throws.
    private nonisolated static func stageUpdate(dmgURL: URL) throws -> URL {
        let fm = FileManager.default
        defer { try? fm.removeItem(at: dmgURL) }

        // Running from the disk image, or from macOS's hidden copy of it, we
        // can't overwrite the bundle in place. Fail fast with a message the
        // user can actually act on.
        if AppRelocation.isOnReadOnlyVolume {
            throw UpdaterError.install(
                "VoiceToText is running from a read-only location. Move it to /Applications and relaunch, then try updating again."
            )
        }

        guard let identity = CodeSigning.runningIdentity() else {
            throw UpdaterError.unverifiableBuild
        }

        let mountPoint = fm.temporaryDirectory
            .appendingPathComponent("vtt-mount-\(UUID().uuidString)")
        try fm.createDirectory(at: mountPoint, withIntermediateDirectories: true)

        defer {
            _ = try? BundleInstaller.run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-quiet"])
            try? fm.removeItem(at: mountPoint)
        }

        // Mount the DMG
        try BundleInstaller.run("/usr/bin/hdiutil", [
            "attach", dmgURL.path,
            "-nobrowse",
            "-mountpoint", mountPoint.path
        ])

        // Find the .app inside the mounted volume. Its name doesn't matter: the
        // update always goes over the running bundle's own path, never a name
        // taken from the DMG, which could install a second copy elsewhere.
        let contents = try fm.contentsOfDirectory(atPath: mountPoint.path)
        guard let newAppName = contents.first(where: { $0.hasSuffix(".app") }) else {
            throw UpdaterError.install("No .app found inside the DMG")
        }

        return try BundleInstaller.stage(mountPoint.appendingPathComponent(newAppName), for: Bundle.main.bundleURL) {
            try verifyUpdate(at: $0, against: identity)
        }
    }

    private nonisolated static func swapIn(staged: URL) throws {
        guard let identity = CodeSigning.runningIdentity() else {
            try? FileManager.default.removeItem(at: staged)
            throw UpdaterError.unverifiableBuild
        }
        try BundleInstaller.swapIn(staged, over: Bundle.main.bundleURL) {
            try verifyUpdate(at: $0, against: identity)
        }
    }

    /// Removes a staging copy or backup left beside the app by an install
    /// that crashed or failed partway. The running bundle is never touched.
    private nonisolated static func removeInstallLeftovers() {
        let fm = FileManager.default
        let app = Bundle.main.bundleURL
        for leftover in [BundleInstaller.stagingURL(for: app), BundleInstaller.backupURL(for: app)] where fm.fileExists(atPath: leftover.path) {
            do {
                try fm.removeItem(at: leftover)
            } catch {
                AppLog.app.error("Couldn't remove update leftover \(leftover.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Refuses a bundle unless it is this app (same bundle ID), a newer
    /// version, intact, and signed to satisfy the running build's designated
    /// requirement (an Apple-issued chain and the same identifier) by the same
    /// team. Anyone able to swap a release asset, but without the signing key,
    /// gets stopped here, and so does a genuine older release.
    private nonisolated static func verifyUpdate(at url: URL, against identity: CodeSigning.Identity) throws {
        let infoURL = url.appendingPathComponent("Contents/Info.plist")
        let info = NSDictionary(contentsOf: infoURL) as? [String: Any]
        let verdict = UpdateEligibility.verdict(
            candidateBundleID: info?["CFBundleIdentifier"] as? String,
            candidateVersion: info?["CFBundleShortVersionString"] as? String,
            runningBundleID: Bundle.main.bundleIdentifier,
            runningVersion: runningVersion
        )
        switch verdict {
        case .eligible:
            break
        case .differentApp(let candidate, let running):
            throw UpdaterError.install(
                "The downloaded update is for “\(candidate ?? "an unknown app")”, not this app (“\(running ?? "unknown")”), so it wasn't installed."
            )
        case .notNewer(let candidate, let running):
            throw UpdaterError.install(
                "The downloaded update (version \(candidate ?? "unknown")) isn't newer than this one (\(running)), so it wasn't installed."
            )
        }

        if let failure = CodeSigning.validationFailure(ofBundleAt: url, against: identity) {
            AppLog.app.error("Update signature check failed: \(failure, privacy: .public)")
            throw UpdaterError.install(
                "The downloaded update isn't signed by the VoiceToText developer, so it wasn't installed."
            )
        }
    }

    // MARK: - Errors

    enum UpdaterError: LocalizedError {
        case network(String)
        /// The release feed answered with something other than 200.
        /// `retryAfter` is the wait GitHub asked for, when it said.
        case httpStatus(Int, retryAfter: TimeInterval?)
        /// The latest release has no DMG to install, at least not yet.
        case missingAsset(version: String)
        case install(String)
        /// The running build has no Developer ID signature to hold an update
        /// to (an ad-hoc or unsigned local build), so nothing can be verified.
        case unverifiableBuild

        var errorDescription: String? {
            switch self {
            case .network(let msg): return msg
            case .httpStatus(403, _), .httpStatus(429, _):
                return "GitHub is limiting update checks from this network for now. VoiceToText will try again on its own."
            case .httpStatus(let code, _): return "GitHub API returned status \(code)"
            case .missingAsset(let version): return "Release v\(version) has no DMG asset"
            case .install(let msg): return msg
            case .unverifiableBuild:
                return "This build of VoiceToText isn't signed with a Developer ID, so it can't verify an update and won't install one automatically."
            }
        }
    }
}

// MARK: - Download delegate

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progressHandler: @Sendable (Double) -> Void
    private let completionHandler: @Sendable (Result<URL, Error>) -> Void
    private let lock = NSLock()
    private var finished = false
    // Strong ref so we can invalidate. URLSession also retains its delegate,
    // so we must break this cycle via finishTasksAndInvalidate() on completion.
    var session: URLSession?

    init(
        progress: @escaping @Sendable (Double) -> Void,
        completion: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.progressHandler = progress
        self.completionHandler = completion
    }

    private func finishOnce(_ result: Result<URL, Error>) {
        lock.lock()
        let alreadyFinished = finished
        finished = true
        let sess = session
        session = nil
        lock.unlock()
        guard !alreadyFinished else { return }
        sess?.finishTasksAndInvalidate()
        completionHandler(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let pct = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        progressHandler(pct)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // An error page (a 404 for a missing asset, a rate-limit page) still
        // "finishes downloading"; only a 200 is the DMG.
        guard let http = downloadTask.response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (downloadTask.response as? HTTPURLResponse)?.statusCode
            finishOnce(.failure(AppUpdater.UpdaterError.network(
                "The update download failed (HTTP \(code.map(String.init) ?? "no response"))."
            )))
            return
        }
        // URLSession deletes `location` as soon as this method returns,
        // so move the file to a stable temp path before we leave.
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("vtt-update-\(UUID().uuidString).dmg")
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: location, to: dest)
            finishOnce(.success(dest))
        } catch {
            finishOnce(.failure(error))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            finishOnce(.failure(error))
        }
        // Success path is handled in didFinishDownloadingTo.
    }
}
