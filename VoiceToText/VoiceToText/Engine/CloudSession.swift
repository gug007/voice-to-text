import Foundation

/// The network session behind every request that carries an API key.
///
/// `URLSession.shared` and a plain default configuration save each request and
/// its answer to a database in the app's caches folder: the key and the
/// transcript, readable by anything that can read the user's files. A session
/// made here saves neither.
///
/// Foundation-only; `Tests/ScribeEngineHarness.swift` checks that nothing is
/// left behind.
nonisolated enum CloudSession {
    /// A new one each time, for the caller to set its time limits on.
    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return configuration
    }

    /// Stands in for `URLSession.shared`, with its time limits.
    static let shared = URLSession(configuration: configuration)

    /// Empties that database, where earlier versions left keys and
    /// transcripts. Done at every launch: it takes milliseconds, and the
    /// system finishes it in the background, so a quit can cut one short. The
    /// updater and the model downloads, which still use the database, only
    /// lose answers they can ask for again.
    static func removeSavedRequests() {
        Task.detached(priority: .utility) { URLCache.shared.removeAllCachedResponses() }
    }
}
