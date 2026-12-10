import Foundation
import Observation

/// Searching a Mac's conversations the way the Mac searches them: whole
/// transcripts and insights, asked of the Mac once typing pauses. One for the
/// home screen; a search's results stay up while the next one loads.
@Observable
final class MacSearch {
    enum Phase: Equatable {
        case idle
        case searching
        case done
        case failed(String)
    }

    /// The text the hits are for: the query's terms, one space apart.
    private(set) var query = ""
    private(set) var phase: Phase = .idle
    private var found: [RemoteSearchHit] = []
    private var linkID: String?

    /// Long enough that a fast typist's next letter cancels the request
    /// before it is sent.
    static let debounce: Duration = .milliseconds(300)
    /// Far more than anyone types into a search field, and well inside what
    /// the Mac reads of a request's headers.
    static let maxLength = 200

    /// The conversations found, newest first; none while they are another
    /// Mac's.
    func hits(on link: MacLink) -> [RemoteSearchHit] {
        link.id == linkID ? found : []
    }

    /// Asks `link` for `text` a moment after the last change, or `now`. Made
    /// for `.task(id:)`, which cancels it when the text changes again; a
    /// cancelled run leaves the last results up. A Mac without full-text
    /// search, or blank text, clears them.
    func run(_ text: String, on link: MacLink, now: Bool = false) async {
        let wanted = String(HistorySearch.terms(in: text).joined(separator: " ").prefix(Self.maxLength))
        guard !wanted.isEmpty, link.searchesFullText else { return reset() }
        if link.id != linkID {
            linkID = link.id
            found = []
            query = ""
        }
        if !now, wanted == query, phase == .done { return }
        phase = .searching
        if !now {
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
        }
        do {
            let results = try await link.search(wanted)
            guard !Task.isCancelled else { return }
            query = wanted
            found = results.hits
            phase = .done
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(MacRemote.message(for: error))
        }
    }

    func reset() {
        query = ""
        found = []
        phase = .idle
    }

    /// What a hit opens: its conversation, with the search that found it.
    func route(for hit: RemoteSearchHit, on macID: String) -> HomeRoute {
        .macConversation(macID, hit.id, SearchFocus(query: query, field: hit.field))
    }
}
