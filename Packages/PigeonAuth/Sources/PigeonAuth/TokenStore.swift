import Foundation
@preconcurrency import KeychainAccess

/// Persists refresh tokens. Implementations MUST never store access tokens
/// (those live in memory only).
public protocol TokenStore: Sendable {
    /// Store the refresh token for an account email. Overwrites if present.
    func saveRefreshToken(_ token: String, forEmail email: String) async throws
    /// Read the refresh token, or nil if none stored.
    func readRefreshToken(forEmail email: String) async throws -> String?
    /// Remove the refresh token for an account (called on account removal).
    func deleteRefreshToken(forEmail email: String) async throws
}

/// Production implementation backed by the macOS Keychain via KeychainAccess.
public struct KeychainTokenStore: TokenStore {
    private let keychain: Keychain

    public init(service: String = "com.verswyvel.pigeon.oauth") {
        self.keychain = Keychain(service: service)
    }

    public func saveRefreshToken(_ token: String, forEmail email: String) async throws {
        do {
            try keychain.set(token, key: email)
        } catch {
            throw AuthError.keychainAccessFailed(detail: "\(error)")
        }
    }

    public func readRefreshToken(forEmail email: String) async throws -> String? {
        do {
            return try keychain.getString(email)
        } catch {
            throw AuthError.keychainAccessFailed(detail: "\(error)")
        }
    }

    public func deleteRefreshToken(forEmail email: String) async throws {
        do {
            try keychain.remove(email)
        } catch {
            throw AuthError.keychainAccessFailed(detail: "\(error)")
        }
    }
}
