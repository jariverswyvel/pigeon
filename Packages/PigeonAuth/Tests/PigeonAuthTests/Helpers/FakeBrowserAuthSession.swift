import Foundation
@testable import PigeonAuth

/// Test double. Returns a pre-canned callback URL, or throws a pre-canned error.
/// If `nextResultProvider` is set, it's called with the authorize URL and used
/// to derive the result — useful when the test needs to echo back the random
/// state the coordinator generated. Otherwise falls back to `nextResult`.
final class FakeBrowserAuthSession: BrowserAuthSession, @unchecked Sendable {
    var nextResult: Result<URL, Error>?
    var nextResultProvider: (@Sendable (URL) -> Result<URL, Error>)?
    private(set) var lastAuthorizeURL: URL?
    private(set) var lastCallbackScheme: String?
    private let lock = NSLock()

    func authenticate(
        authorizeURL: URL,
        callbackURLScheme: String
    ) async throws -> URL {
        let (provider, fallback) = lock.withLock { () -> (((URL) -> Result<URL, Error>)?, Result<URL, Error>?) in
            lastAuthorizeURL = authorizeURL
            lastCallbackScheme = callbackURLScheme
            return (nextResultProvider, nextResult)
        }
        let result: Result<URL, Error>
        if let provider = provider {
            result = provider(authorizeURL)
        } else if let fallback = fallback {
            result = fallback
        } else {
            fatalError("FakeBrowserAuthSession: neither nextResult nor nextResultProvider was set")
        }
        switch result {
        case .success(let url): return url
        case .failure(let error): throw error
        }
    }
}
