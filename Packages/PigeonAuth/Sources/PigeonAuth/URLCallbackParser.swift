import Foundation

/// Parses the OAuth callback URL (e.g. `com.verswyvel.Pigeon:/oauth-callback?code=...&state=...`).
/// Returns the authorization code on success; throws `AuthError` on any failure mode.
public enum URLCallbackParser {
    public static func parse(_ url: URL, expectedState: String) throws -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw AuthError.missingCodeInCallback
        }
        let items = components.queryItems ?? []

        // Detect explicit error from Google first.
        if let errorValue = items.first(where: { $0.name == "error" })?.value {
            if errorValue == "access_denied" {
                throw AuthError.userCancelled
            }
            throw AuthError.missingCodeInCallback
        }

        // Verify state matches.
        let stateValue = items.first(where: { $0.name == "state" })?.value
        guard stateValue == expectedState else {
            throw AuthError.stateMismatch
        }

        // Extract code.
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw AuthError.missingCodeInCallback
        }

        return code
    }
}
