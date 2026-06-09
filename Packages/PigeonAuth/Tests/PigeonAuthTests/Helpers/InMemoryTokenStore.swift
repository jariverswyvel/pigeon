import Foundation
@testable import PigeonAuth

/// In-memory TokenStore for unit tests. Thread-safe via NSLock.
final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private var storage: [String: String] = [:]
    private let lock = NSLock()

    func saveRefreshToken(_ token: String, forEmail email: String) async throws {
        lock.withLock { storage[email] = token }
    }

    func readRefreshToken(forEmail email: String) async throws -> String? {
        lock.withLock { storage[email] }
    }

    func deleteRefreshToken(forEmail email: String) async throws {
        lock.withLock { _ = storage.removeValue(forKey: email) }
    }
}
