import Foundation

/// OAuth 2.0 client configuration. Construct once in the app target
/// (using `Bundle.main.infoDictionary["OAUTH_CLIENT_ID"]` populated from
/// `Pigeon/OAuthClient.xcconfig`) and inject into `AuthCoordinator`.
public struct OAuthConfig: Sendable {
    public let clientId: String
    public let redirectURI: String
    public let scopes: [String]

    public init(clientId: String, redirectURI: String, scopes: [String]) {
        self.clientId = clientId
        self.redirectURI = redirectURI
        self.scopes = scopes
    }

    /// Default config for Pigeon's Gmail desktop OAuth.
    public static func pigeonGmail(clientId: String) -> OAuthConfig {
        OAuthConfig(
            clientId: clientId,
            redirectURI: "com.verswyvel.pigeon:/oauth-callback",
            scopes: [
                "https://www.googleapis.com/auth/gmail.readonly",
                "https://www.googleapis.com/auth/gmail.modify",
                "https://www.googleapis.com/auth/gmail.send"
            ]
        )
    }
}
