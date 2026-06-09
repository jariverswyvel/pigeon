import Foundation
@testable import PigeonAuth

/// Test double. Returns a pre-canned callback URL, or throws a pre-canned error.
final class FakeBrowserAuthSession: BrowserAuthSession, @unchecked Sendable {
    var nextResult: Result<URL, Error>?
    private(set) var lastAuthorizeURL: URL?
    private(set) var lastCallbackScheme: String?
    private let lock = NSLock()

    func authenticate(
        authorizeURL: URL,
        callbackURLScheme: String
    ) async throws -> URL {
        let result = lock.withLock { () -> Result<URL, Error>? in
            lastAuthorizeURL = authorizeURL
            lastCallbackScheme = callbackURLScheme
            return nextResult
        }
        guard let result = result else {
            fatalError("FakeBrowserAuthSession.nextResult not set")
        }
        switch result {
        case .success(let url): return url
        case .failure(let error): throw error
        }
    }
}
