import Foundation

/// Wraps `oauth2.googleapis.com/token` for code exchange and refresh.
public struct TokenEndpoint: Sendable {
    private let http: any HTTPClient
    private let config: OAuthConfig
    private let now: @Sendable () -> Date

    /// Inject `now` for deterministic expiry computation in tests.
    public init(http: any HTTPClient, config: OAuthConfig, now: @escaping @Sendable () -> Date = Date.init) {
        self.http = http
        self.config = config
        self.now = now
    }

    /// Exchange an authorization code (from the callback URL) for tokens.
    public func exchangeCode(_ code: String, codeVerifier: String) async throws -> OAuthTokens {
        let body: [String: String] = [
            "grant_type": "authorization_code",
            "code": code,
            "code_verifier": codeVerifier,
            "client_id": config.clientId,
            "redirect_uri": config.redirectURI
        ]
        return try await postAndParse(body: body)
    }

    /// Refresh an expired access token.
    public func refresh(refreshToken: String) async throws -> OAuthTokens {
        let body: [String: String] = [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": config.clientId
        ]
        return try await postAndParse(body: body)
    }

    private func postAndParse(body: [String: String]) async throws -> OAuthTokens {
        let url = URL(string: "https://oauth2.googleapis.com/token")!
        let (data, response) = try await http.post(url: url, formBody: body, headers: [:])

        guard response.statusCode == 200 else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw AuthError.tokenExchangeFailed(status: response.statusCode, body: bodyText)
        }

        let parsed = try JSONDecoder().decode(TokenResponse.self, from: data)
        return OAuthTokens(
            accessToken: parsed.access_token,
            refreshToken: parsed.refresh_token,
            expiresAt: now().addingTimeInterval(TimeInterval(parsed.expires_in))
        )
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }
}
