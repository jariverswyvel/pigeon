import Foundation

public struct OAuthTokens: Codable, Hashable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date

    public init(accessToken: String, refreshToken: String?, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// Whether the access token is expired or within a 30-second safety window
    /// of expiring. Use this to decide whether to refresh before issuing a request.
    public func isExpired(now: Date = Date()) -> Bool {
        let safetyWindow: TimeInterval = 30
        return expiresAt.timeIntervalSince(now) <= safetyWindow
    }
}
