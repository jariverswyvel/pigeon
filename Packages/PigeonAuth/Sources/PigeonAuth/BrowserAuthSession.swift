import Foundation
@preconcurrency import AuthenticationServices

/// Wraps the system browser auth flow. The real implementation uses
/// `ASWebAuthenticationSession`; tests use `FakeBrowserAuthSession`.
public protocol BrowserAuthSession: Sendable {
    /// Open `authorizeURL` in the system browser, wait for the user to
    /// complete or cancel, return the callback URL (e.g.
    /// `com.verswyvel.Pigeon:/oauth-callback?code=...&state=...`).
    func authenticate(
        authorizeURL: URL,
        callbackURLScheme: String
    ) async throws -> URL
}

/// Production implementation using `ASWebAuthenticationSession`.
/// Requires a window scene; constructed lazily by the App target.
public final class ASWebAuthenticationBrowserSession: NSObject, BrowserAuthSession, ASWebAuthenticationPresentationContextProviding {
    @MainActor
    public override init() {
        super.init()
    }

    public func authenticate(
        authorizeURL: URL,
        callbackURLScheme: String
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
            // Declared OUTSIDE the Task { @MainActor in } scope so it does not
            // inherit MainActor isolation. ASWebAuthenticationSession invokes
            // this from an XPC reply queue under Swift 6; if the closure were
            // MainActor-isolated, the runtime executor check would trap.
            @Sendable func handleCallback(_ callbackURL: URL?, _ error: (any Error)?) {
                if let error = error {
                    if let asError = error as? ASWebAuthenticationSessionError,
                       asError.code == .canceledLogin {
                        continuation.resume(throwing: AuthError.userCancelled)
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                guard let callbackURL = callbackURL else {
                    continuation.resume(throwing: AuthError.missingCodeInCallback)
                    return
                }
                continuation.resume(returning: callbackURL)
            }
            Task { @MainActor in
                let session = ASWebAuthenticationSession(
                    url: authorizeURL,
                    callbackURLScheme: callbackURLScheme,
                    completionHandler: handleCallback
                )
                session.presentationContextProvider = self
                session.prefersEphemeralWebBrowserSession = false
                _ = session.start()
            }
        }
    }

    @MainActor
    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // On macOS, returning a key window is the standard pattern.
        NSApplication.shared.keyWindow ?? ASPresentationAnchor()
    }
}
