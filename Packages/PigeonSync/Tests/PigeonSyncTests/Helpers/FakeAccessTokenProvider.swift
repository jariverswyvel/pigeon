import Foundation
@testable import PigeonSync

/// Test double. Returns a pre-canned token or throws a pre-canned error.
final class FakeAccessTokenProvider: AccessTokenProvider, @unchecked Sendable {
    var tokensByEmail: [String: String] = [:]
    var errorToThrow: Error?
    private(set) var lookups: [String] = []
    private let lock = NSLock()

    func setToken(_ token: String, forEmail email: String) {
        lock.withLock { tokensByEmail[email] = token }
    }

    func setError(_ error: Error) {
        lock.withLock { errorToThrow = error }
    }

    func accessToken(forEmail email: String) async throws -> String {
        try lock.withLock {
            lookups.append(email)
            if let error = errorToThrow { throw error }
            guard let token = tokensByEmail[email] else {
                fatalError("FakeAccessTokenProvider: no token set for email \(email)")
            }
            return token
        }
    }
}
