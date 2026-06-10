import Foundation
import CryptoKit

/// Public facade for Pigeon's auth subsystem.
/// Owns the OAuth flow end-to-end: PKCE, browser, token exchange, Keychain persistence, refresh.
public final class AuthCoordinator: @unchecked Sendable {
    private let config: OAuthConfig
    private let endpoint: TokenEndpoint
    private let profileClient: GmailProfileClient
    private let tokenStore: any TokenStore
    private let browser: any BrowserAuthSession
    private let now: @Sendable () -> Date

    /// Cache of fresh access tokens (lost on app restart by design).
    /// Keyed by email; protected by `lock`.
    private var accessTokenCache: [String: OAuthTokens] = [:]
    private let lock = NSLock()

    public init(
        config: OAuthConfig,
        http: any HTTPClient,
        tokenStore: any TokenStore,
        browser: any BrowserAuthSession,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.config = config
        self.endpoint = TokenEndpoint(http: http, config: config, now: now)
        self.profileClient = GmailProfileClient(http: http)
        self.tokenStore = tokenStore
        self.browser = browser
        self.now = now
    }

    // MARK: - Add account

    /// Run the full add-account flow.
    /// Returns `AccountInfo` (email + historyId) on success; the caller (UI/sync) is
    /// responsible for creating the `Account` row in the database.
    public func addAccount() async throws -> AccountInfo {
        let pkce = PKCE.generate()
        let state = Self.makeRandomState()

        let authorizeURL = try buildAuthorizeURL(state: state, codeChallenge: pkce.challenge)
        let callbackURL = try await browser.authenticate(
            authorizeURL: authorizeURL,
            callbackURLScheme: "com.verswyvel.Pigeon"
        )

        let code = try URLCallbackParser.parse(callbackURL, expectedState: state)
        let tokens = try await endpoint.exchangeCode(code, codeVerifier: pkce.verifier)
        let info = try await profileClient.getProfile(accessToken: tokens.accessToken)

        if let refreshToken = tokens.refreshToken {
            try await tokenStore.saveRefreshToken(refreshToken, forEmail: info.email)
        }
        // Cache the fresh access token so the very next operation doesn't refresh.
        lock.withLock { accessTokenCache[info.email] = tokens }

        return info
    }

    // MARK: - Access token (cached + refreshed on demand)

    /// Return a valid access token for `email`, refreshing if needed.
    public func accessToken(forEmail email: String) async throws -> String {
        let cached = lock.withLock { accessTokenCache[email] }

        if let cached = cached, !cached.isExpired(now: now()) {
            return cached.accessToken
        }
        return try await refreshAccessToken(forEmail: email)
    }

    private func refreshAccessToken(forEmail email: String) async throws -> String {
        guard let refreshToken = try await tokenStore.readRefreshToken(forEmail: email) else {
            throw AuthError.refreshFailed(accountId: email)
        }

        let refreshed: OAuthTokens
        do {
            refreshed = try await endpoint.refresh(refreshToken: refreshToken)
        } catch {
            throw AuthError.refreshFailed(accountId: email)
        }

        // Persist a rotated refresh token if the server returned one.
        if let newRefresh = refreshed.refreshToken {
            try await tokenStore.saveRefreshToken(newRefresh, forEmail: email)
        }

        // Cache the access token (carry over the existing refresh token if not rotated).
        let merged = OAuthTokens(
            accessToken: refreshed.accessToken,
            refreshToken: refreshed.refreshToken ?? refreshToken,
            expiresAt: refreshed.expiresAt
        )
        lock.withLock { accessTokenCache[email] = merged }

        return refreshed.accessToken
    }

    // MARK: - Remove

    /// Forget the account: delete its refresh token + clear cached access token.
    public func removeAccount(email: String) async throws {
        try await tokenStore.deleteRefreshToken(forEmail: email)
        lock.withLock { _ = accessTokenCache.removeValue(forKey: email) }
    }

    // MARK: - Internals

    private func buildAuthorizeURL(state: String, codeChallenge: String) throws -> URL {
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientId),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: config.scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: PKCE.challengeMethod),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]
        guard let url = components.url else {
            throw AuthError.configurationMissing(reason: "Could not build authorize URL")
        }
        return url
    }

    private static func makeRandomState() -> String {
        var bytes = Data(count: 32)
        let result = bytes.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!)
        }
        precondition(result == errSecSuccess)
        return bytes.base64URLEncodedString()
    }

    // MARK: - Test-only seam

    /// Test helper. Seeds the in-memory access-token cache so tests can drive
    /// the `accessToken(forEmail:)` and refresh-on-expiry paths without running
    /// the full add-account flow.
    func _seedFreshAccessToken(email: String, accessToken: String, expiresAt: Date) {
        lock.withLock {
            accessTokenCache[email] = OAuthTokens(accessToken: accessToken, refreshToken: nil, expiresAt: expiresAt)
        }
    }
}
