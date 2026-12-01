import Foundation
import Observation

nonisolated enum OpenAIChat {
    static let endpoint = URL(string: "https://api.openai.com/v1/chat/completions")!
    static let modelsEndpoint = URL(string: "https://api.openai.com/v1/models")!
    static let modelId = "gpt-5.5"
    static let chunkCharacterLimit = 60_000

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 240
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config)
    }()

    static func send(_ body: Data, apiKey: String) async throws -> String {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 240
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw Failure(message: "You're offline. Summaries and action items need the internet.")
        } catch let error as URLError where error.code == .timedOut {
            throw Failure(message: "OpenAI took too long to answer. Try again.")
        }

        guard let http = response as? HTTPURLResponse else {
            throw Failure(message: "OpenAI sent an answer that couldn't be read.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Failure(message: errorMessage(status: http.statusCode, body: data))
        }

        struct Envelope: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
            }
            let choices: [Choice]
        }
        guard let content = try? JSONDecoder().decode(Envelope.self, from: data).choices.first?.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure(message: "OpenAI sent back an empty answer. Try again.")
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func errorMessage(status: Int, body: Data) -> String {
        let parsed = errorBody(body)
        if status == 401 { return "OpenAI didn't accept your API key. Check it in Settings." }
        if parsed?.code == "insufficient_quota" {
            return "Your OpenAI account is out of credit. Add credit, then try again."
        }
        if status == 429 { return "OpenAI is rate-limiting this key. Wait a moment and try again." }
        if let message = parsed?.message, !message.isEmpty { return "OpenAI: \(message)" }
        return "OpenAI returned an error (HTTP \(status))."
    }

    private struct ErrorEnvelope: Decodable {
        struct Body: Decodable {
            let message: String?
            let code: String?
        }
        let error: Body
    }

    private static func errorBody(_ data: Data) -> ErrorEnvelope.Body? {
        (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error
    }

    /// What checking a key found. Only `rejected` keeps a key from being saved.
    enum KeyCheck: Equatable, Sendable {
        /// The key works and can use `modelId`.
        case works
        /// OpenAI said the key itself is wrong.
        case rejected(String)
        /// The key is valid, but something will stop Summary and Action Items.
        case problem(String)
        /// The key couldn't be checked; it is saved as typed.
        case unchecked(String)
    }

    static let rejectedKeyMessage = "OpenAI didn't accept this key. Check that you copied all of it."

    /// Looks up `modelId` with the key: a request that spends no tokens but
    /// fails the way a summary would for a wrong key or a model the key can't
    /// use. Running out of credit only shows on a real request, so that is
    /// not caught here.
    static func checkKey(_ apiKey: String) async -> KeyCheck {
        var request = URLRequest(url: modelsEndpoint.appending(path: modelId))
        request.timeoutInterval = 20
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            return .unchecked("Saved without a check: you're offline.")
        } catch {
            return .unchecked("Saved without a check: OpenAI couldn't be reached.")
        }
        guard let http = response as? HTTPURLResponse else {
            return .unchecked("Saved without a check: OpenAI's answer couldn't be read.")
        }
        let status = http.statusCode
        if (200..<300).contains(status) { return .works }

        let body = errorBody(data)
        // A restricted key without the Models permission can still summarize;
        // OpenAI names the missing scope in its message.
        if status == 401 || status == 403, body?.message?.localizedCaseInsensitiveContains("scope") == true {
            return .unchecked("Saved. This key isn't allowed to look up models, so it couldn't be checked.")
        }
        switch status {
        case 401:
            return .rejected(rejectedKeyMessage)
        case 404:
            return .problem("This key can't use \(modelId), which Summary and Action Items need.")
        case 500...:
            return .unchecked("Saved without a check: OpenAI had a problem (HTTP \(status)).")
        default:
            return .problem(errorMessage(status: status, body: data))
        }
    }
}

@Observable
final class Insights {
    static let shared = Insights()

    nonisolated struct Job: Hashable, Sendable {
        let entryID: UUID
        let kind: InsightKind
    }

    /// The "Summarize new recordings" switch in Settings.
    static let autoSummarizeKey = "insights.summarizeNewRecordings"
    /// A take shorter than this is left alone: a test tap or a few words.
    static let autoSummarizeMinimumSeconds: Double = 60

    static var summarizesNewRecordings: Bool {
        UserDefaults.standard.bool(forKey: autoSummarizeKey)
    }

    private(set) var running: Set<Job> = []
    private(set) var failures: [Job: String] = [:]
    private(set) var progress: [Job: Transcriber.Progress] = [:]

    private init() {}

    func isRunning(_ id: UUID, _ kind: InsightKind) -> Bool {
        running.contains(Job(entryID: id, kind: kind))
    }

    func failure(_ id: UUID, _ kind: InsightKind) -> String? {
        failures[Job(entryID: id, kind: kind)]
    }

    func progress(_ id: UUID, _ kind: InsightKind) -> Transcriber.Progress? {
        progress[Job(entryID: id, kind: kind)]
    }

    /// Called when a recording gets its first transcript. With the switch on
    /// and a key saved, asks for the Summary and Action Items at once, so
    /// they are waiting when the recording is opened.
    func summarizeIfWanted(_ entryID: UUID) {
        guard Self.summarizesNewRecordings,
              OpenAIKeyStore.shared.hasKey,
              let entry = Library.shared.entry(id: entryID),
              !entry.transcriptIsPlaceholder,
              entry.durationSeconds >= Self.autoSummarizeMinimumSeconds else { return }
        for kind in InsightKind.builtIns where !entry.hasInsight(kind) {
            Task { await generate(entryID: entryID, kind: kind) }
        }
    }

    func generate(entryID: UUID, kind: InsightKind) async {
        let job = Job(entryID: entryID, kind: kind)
        guard !running.contains(job), let entry = Library.shared.entry(id: entryID) else { return }
        failures[job] = nil

        guard !entry.transcriptIsPlaceholder else {
            failures[job] = "This recording has no transcript yet."
            return
        }
        guard let apiKey = OpenAIKeychain.read() else {
            failures[job] = "Add your OpenAI API key in Settings first."
            return
        }
        let text = entry.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            failures[job] = "There is nothing to summarize yet."
            return
        }

        running.insert(job)
        defer {
            running.remove(job)
            progress[job] = nil
        }
        let digest = TranscriptDigest.of(entry.transcript)

        do {
            switch kind {
            case .summary:
                let summary = try await summarize(text, job: job, apiKey: apiKey)
                Library.shared.update(id: entryID) {
                    $0.updatingSummary(TranscriptSummary(
                        text: summary,
                        generatedAt: Date(),
                        modelId: OpenAIChat.modelId,
                        sourceDigest: digest
                    ))
                }
            case .actionItems:
                let parsed = try await extractItems(text, job: job, apiKey: apiKey)
                let fresh = TranscriptActionItems(
                    items: parsed.map { ActionItem(text: $0.text, owner: $0.owner, due: $0.due) },
                    generatedAt: Date(),
                    modelId: OpenAIChat.modelId,
                    sourceDigest: digest
                )
                Library.shared.update(id: entryID) {
                    $0.updatingActionItems(
                        TranscriptInsightRequest.carryingDoneFlags(from: $0.actionItems, onto: fresh)
                    )
                }
            case .custom:
                break
            }
        } catch {
            failures[job] = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func summarize(_ text: String, job: Job, apiKey: String) async throws -> String {
        let chunks = TranscriptChunker.chunks(of: text, maxCharacters: OpenAIChat.chunkCharacterLimit)
        guard chunks.count > 1 else {
            return try await OpenAIChat.send(
                TranscriptInsightRequest.makeRequestBody(kind: .summary, text: text, modelId: OpenAIChat.modelId),
                apiKey: apiKey
            )
        }
        var parts: [String] = []
        progress[job] = .init(done: 0, total: chunks.count)
        for (index, chunk) in chunks.enumerated() {
            let body = try TranscriptInsightRequest.makeRequestBody(
                kind: .summary,
                text: chunk,
                modelId: OpenAIChat.modelId,
                part: (index: index + 1, total: chunks.count)
            )
            parts.append(try await OpenAIChat.send(body, apiKey: apiKey))
            progress[job] = .init(done: index + 1, total: chunks.count)
        }
        return try await OpenAIChat.send(
            TranscriptInsightRequest.makeSummaryReduceBody(partialSummaries: parts, modelId: OpenAIChat.modelId),
            apiKey: apiKey
        )
    }

    private func extractItems(
        _ text: String,
        job: Job,
        apiKey: String
    ) async throws -> [TranscriptInsightRequest.ParsedActionItem] {
        let chunks = TranscriptChunker.chunks(of: text, maxCharacters: OpenAIChat.chunkCharacterLimit)
        var items: [TranscriptInsightRequest.ParsedActionItem] = []
        if chunks.count > 1 { progress[job] = .init(done: 0, total: chunks.count) }
        for (index, chunk) in chunks.enumerated() {
            let body = try TranscriptInsightRequest.makeRequestBody(
                kind: .actionItems,
                text: chunk,
                modelId: OpenAIChat.modelId,
                part: chunks.count > 1 ? (index: index + 1, total: chunks.count) : nil
            )
            let content = try await OpenAIChat.send(body, apiKey: apiKey)
            guard let parsed = TranscriptInsightRequest.parseActionItems(from: content) else {
                throw OpenAIChat.Failure(message: "OpenAI's answer couldn't be read as a list. Try again.")
            }
            items += parsed
            if chunks.count > 1 { progress[job] = .init(done: index + 1, total: chunks.count) }
        }
        return TranscriptInsightRequest.merging(items)
    }
}
