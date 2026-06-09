# Pigeon MVP — Plan C: PigeonAuth (OAuth + PKCE + Keychain)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Populate `PigeonAuth` with the full OAuth 2.0 + PKCE flow for Gmail desktop clients: PKCE generation, URL-callback parsing, HTTP client wrappers, Keychain-backed refresh-token persistence, code-for-token exchange + refresh, Gmail `users.getProfile` fetch, and an `AuthCoordinator` facade that orchestrates the whole add-account flow. Result: `swift test --package-path Packages/PigeonAuth` passes; `AuthCoordinator.addAccount(...)` returns a populated `Account` ready to insert via `PigeonStorage`.

**Architecture:** Three layers:
1. **Primitives** — pure-Swift types and helpers: `AuthError`, `OAuthConfig`, `PKCE`, `URLCallbackParser`, `OAuthTokens`, `AccountInfo`.
2. **I/O abstractions** — protocols with concrete + fake implementations: `HTTPClient` (real `URLSessionHTTPClient`, test `FakeHTTPClient`), `TokenStore` (real `KeychainTokenStore`, test `InMemoryTokenStore`), `BrowserAuthSession` (real `ASWebAuthenticationBrowserSession`, test `FakeBrowserAuthSession`).
3. **Orchestration** — `TokenEndpoint` (code→tokens, refresh), `GmailProfileClient` (`users.getProfile`), and `AuthCoordinator` (the public facade tying everything together).

**Tech Stack:** Foundation (URLSession), CryptoKit (SHA-256 for PKCE), AuthenticationServices (`ASWebAuthenticationSession`), KeychainAccess 4.x (already declared in Plan A). Swift 6 strict concurrency.

**Spec reference:** `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` §6 (OAuth), §10 (errors), §11 (testing strategy — strict TDD for `PigeonAuth`).

---

## File Structure

By the end of this plan, `Packages/PigeonAuth/` contains:

```
Packages/PigeonAuth/
├── Package.swift                          (unchanged from Plan A)
├── Sources/PigeonAuth/
│   ├── AuthError.swift                    AuthError enum, conforms to PigeonError
│   ├── OAuthConfig.swift                  client ID, redirect URI, scopes (struct, DI-injected)
│   ├── PKCE.swift                         code_verifier + code_challenge generator (CryptoKit)
│   ├── URLCallbackParser.swift            parses pigeon://oauth-callback?code=&state=
│   ├── OAuthTokens.swift                  accessToken, refreshToken?, expiresAt
│   ├── AccountInfo.swift                  email + historyId from users.getProfile
│   ├── HTTPClient.swift                   protocol + URLSessionHTTPClient
│   ├── TokenStore.swift                   protocol + KeychainTokenStore (KeychainAccess)
│   ├── BrowserAuthSession.swift           protocol + ASWebAuthenticationBrowserSession
│   ├── TokenEndpoint.swift                exchangeCode(), refresh() against oauth2.googleapis.com
│   ├── GmailProfileClient.swift           getProfile() against gmail.googleapis.com
│   └── AuthCoordinator.swift              addAccount(), refresh(), accessToken(forAccount:) facade
└── Tests/PigeonAuthTests/
    ├── Helpers/
    │   ├── FakeHTTPClient.swift
    │   ├── InMemoryTokenStore.swift
    │   └── FakeBrowserAuthSession.swift
    ├── AuthErrorTests.swift
    ├── PKCETests.swift
    ├── URLCallbackParserTests.swift
    ├── OAuthTokensTests.swift
    ├── TokenEndpointTests.swift
    ├── GmailProfileClientTests.swift
    ├── KeychainTokenStoreTests.swift      (gated; in-memory fake is the default)
    └── AuthCoordinatorTests.swift         end-to-end with all fakes
```

The `_PigeonAuth.swift` placeholder from Plan A is deleted in Task 1.

**Layering rules:**

- Primitives (Errors, OAuthConfig, PKCE, URLCallbackParser, OAuthTokens, AccountInfo) depend only on `Foundation` / `CryptoKit`.
- I/O abstractions (`HTTPClient`, `TokenStore`, `BrowserAuthSession`) are protocols + one concrete + one fake each.
- Orchestration types (`TokenEndpoint`, `GmailProfileClient`, `AuthCoordinator`) depend on the abstractions, never the concrete implementations.
- The App target wires concrete implementations in Plan F's DI container.

**App-target Info.plist:** ASWebAuthenticationSession's `callbackURLScheme` parameter handles the callback automatically — no `CFBundleURLSchemes` registration needed in Plan C. (If we later want third-party apps to open Pigeon via a URL scheme, that's a separate concern.)

---

## Task 1: Remove placeholder, add AuthError

**Files:**
- Delete: `Packages/PigeonAuth/Sources/PigeonAuth/_PigeonAuth.swift`
- Delete: `Packages/PigeonAuth/Tests/PigeonAuthTests/_PigeonAuthTests.swift`
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/AuthError.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/AuthErrorTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonAuth/Tests/PigeonAuthTests/AuthErrorTests.swift`:

```swift
import XCTest
import PigeonCore
@testable import PigeonAuth

final class AuthErrorTests: XCTestCase {
    func test_userCancelled_hasUserFacingProjection() {
        let err = AuthError.userCancelled
        XCTAssertEqual(err.userFacing.title, "Sign-in cancelled")
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_stateMismatch_hasUserFacingProjection() {
        let err = AuthError.stateMismatch
        XCTAssertEqual(err.userFacing.title, "Sign-in failed")
        XCTAssertTrue(err.userFacing.message.contains("security"))
    }

    func test_tokenExchangeFailed_carriesUnderlyingMessage() {
        let err = AuthError.tokenExchangeFailed(status: 400, body: "invalid_grant")
        XCTAssertEqual(err.userFacing.title, "Sign-in failed")
        XCTAssertTrue(err.userFacing.message.contains("400"))
    }

    func test_refreshFailed_suggestsReauth() {
        let err = AuthError.refreshFailed(accountId: "acc-1")
        if case .reauthenticate(let id) = err.userFacing.recoveryAction {
            XCTAssertEqual(id.rawValue, "acc-1")
        } else {
            XCTFail("expected .reauthenticate, got \(String(describing: err.userFacing.recoveryAction))")
        }
    }

    func test_keychainAccessFailed_hasUserFacingProjection() {
        let err = AuthError.keychainAccessFailed(detail: "errSecAuthFailed")
        XCTAssertEqual(err.userFacing.title, "Keychain error")
        XCTAssertTrue(err.userFacing.message.contains("errSecAuthFailed"))
    }

    func test_authError_isPigeonError() {
        let err: any PigeonError = AuthError.userCancelled
        XCTAssertEqual(err.userFacing.title, "Sign-in cancelled")
    }
}
```

Also delete the placeholder test:

```bash
rm Packages/PigeonAuth/Tests/PigeonAuthTests/_PigeonAuthTests.swift
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonAuth 2>&1 | tail -15
```
Expected: compile error `cannot find 'AuthError' in scope`.

- [ ] **Step 3: Delete placeholder, add AuthError**

```bash
rm Packages/PigeonAuth/Sources/PigeonAuth/_PigeonAuth.swift
```

Create `Packages/PigeonAuth/Sources/PigeonAuth/AuthError.swift`:

```swift
import Foundation
import PigeonCore

public enum AuthError: PigeonError {
    case userCancelled
    case stateMismatch
    case missingCodeInCallback
    case tokenExchangeFailed(status: Int, body: String)
    case refreshFailed(accountId: String)
    case keychainAccessFailed(detail: String)
    case profileFetchFailed(status: Int, body: String)
    case configurationMissing(reason: String)

    public var userFacing: UserFacingError {
        switch self {
        case .userCancelled:
            return UserFacingError(
                title: "Sign-in cancelled",
                message: "You cancelled the sign-in flow.",
                recoveryAction: nil
            )
        case .stateMismatch:
            return UserFacingError(
                title: "Sign-in failed",
                message: "The sign-in response failed a security check. Please try again.",
                recoveryAction: .retry
            )
        case .missingCodeInCallback:
            return UserFacingError(
                title: "Sign-in failed",
                message: "The sign-in response was malformed. Please try again.",
                recoveryAction: .retry
            )
        case .tokenExchangeFailed(let status, _):
            return UserFacingError(
                title: "Sign-in failed",
                message: "Google rejected the sign-in (HTTP \(status)). Please try again.",
                recoveryAction: .retry
            )
        case .refreshFailed(let accountId):
            return UserFacingError(
                title: "Re-authentication required",
                message: "Your Gmail session expired. Please sign in again.",
                recoveryAction: .reauthenticate(accountId: AccountID(accountId))
            )
        case .keychainAccessFailed(let detail):
            return UserFacingError(
                title: "Keychain error",
                message: "Could not access the Keychain (\(detail)).",
                recoveryAction: nil
            )
        case .profileFetchFailed(let status, _):
            return UserFacingError(
                title: "Couldn't load account info",
                message: "Google returned HTTP \(status) when fetching your profile.",
                recoveryAction: .retry
            )
        case .configurationMissing(let reason):
            return UserFacingError(
                title: "Configuration error",
                message: "Sign-in is not configured: \(reason).",
                recoveryAction: .openSettings
            )
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
swift test --package-path Packages/PigeonAuth 2>&1 | tail -10
```
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonAuth
git commit -m "auth: add AuthError enum conforming to PigeonError"
```

---

## Task 2: OAuthConfig

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/OAuthConfig.swift`

(No tests — trivial struct holding three fields.)

- [ ] **Step 1: Write `OAuthConfig.swift`**

```swift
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
```

- [ ] **Step 2: Verify the package still builds**

```bash
swift build --package-path Packages/PigeonAuth 2>&1 | tail -5
```
Expected: no errors.

- [ ] **Step 3: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/OAuthConfig.swift
git commit -m "auth: add OAuthConfig with Gmail desktop defaults"
```

---

## Task 3: PKCE generator

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/PKCE.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/PKCETests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import CryptoKit
@testable import PigeonAuth

final class PKCETests: XCTestCase {
    func test_generate_producesVerifierWithLegalLengthAndAlphabet() {
        let pair = PKCE.generate()
        XCTAssertGreaterThanOrEqual(pair.verifier.count, 43)
        XCTAssertLessThanOrEqual(pair.verifier.count, 128)
        let legal = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(pair.verifier.unicodeScalars.allSatisfy { legal.contains($0) },
                      "Verifier contains characters outside RFC 7636 alphabet")
    }

    func test_generate_producesChallengeAsBase64URL_SHA256OfVerifier() {
        let pair = PKCE.generate()
        let data = Data(pair.verifier.utf8)
        let hash = SHA256.hash(data: data)
        let expected = Data(hash).base64URLEncodedString()
        XCTAssertEqual(pair.challenge, expected)
    }

    func test_generate_isRandom() {
        // 100 generations should produce 100 distinct verifiers with overwhelming probability.
        let pairs = (0..<100).map { _ in PKCE.generate() }
        let distinct = Set(pairs.map(\.verifier))
        XCTAssertEqual(distinct.count, 100)
    }

    func test_challengeMethod_isS256() {
        XCTAssertEqual(PKCE.challengeMethod, "S256")
    }

    func test_base64URLEncodedString_dropsPaddingAndReplacesChars() {
        // Verify the base64url helper used internally.
        let raw = Data([0xff, 0xfe, 0xfd, 0x00])  // would produce '/' and '+' in regular base64
        let encoded = raw.base64URLEncodedString()
        XCTAssertFalse(encoded.contains("="))
        XCTAssertFalse(encoded.contains("/"))
        XCTAssertFalse(encoded.contains("+"))
    }
}
```

Save as `Packages/PigeonAuth/Tests/PigeonAuthTests/PKCETests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonAuth --filter PKCETests 2>&1 | tail -10
```
Expected: compile error `cannot find 'PKCE' in scope`.

- [ ] **Step 3: Implement PKCE.swift**

```swift
import Foundation
import CryptoKit

/// Proof Key for Code Exchange (RFC 7636) generator.
/// Pigeon always uses S256 challenge method.
public enum PKCE {
    public struct Pair: Sendable {
        public let verifier: String
        public let challenge: String
    }

    public static let challengeMethod = "S256"

    /// Generate a fresh verifier/challenge pair.
    /// Verifier is 64 random bytes encoded as base64url (yields 86 chars,
    /// well within RFC 7636's 43–128 range).
    public static func generate() -> Pair {
        var bytes = Data(count: 64)
        let result = bytes.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, 64, $0.baseAddress!)
        }
        precondition(result == errSecSuccess, "SecRandomCopyBytes failed")
        let verifier = bytes.base64URLEncodedString()
        let hash = SHA256.hash(data: Data(verifier.utf8))
        let challenge = Data(hash).base64URLEncodedString()
        return Pair(verifier: verifier, challenge: challenge)
    }
}

extension Data {
    /// Base64URL without padding, per RFC 4648 §5.
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
swift test --package-path Packages/PigeonAuth --filter PKCETests 2>&1 | tail -10
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/PKCE.swift Packages/PigeonAuth/Tests/PigeonAuthTests/PKCETests.swift
git commit -m "auth: add PKCE generator (S256) and base64url encoder"
```

---

## Task 4: URLCallbackParser

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/URLCallbackParser.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/URLCallbackParserTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonAuth

final class URLCallbackParserTests: XCTestCase {
    func test_parse_returnsCodeAndStateOnSuccess() throws {
        let url = URL(string: "com.verswyvel.pigeon:/oauth-callback?code=abc123&state=xyz")!
        let result = try URLCallbackParser.parse(url, expectedState: "xyz")
        XCTAssertEqual(result, "abc123")
    }

    func test_parse_throwsStateMismatch_whenStateDiffers() {
        let url = URL(string: "com.verswyvel.pigeon:/oauth-callback?code=abc123&state=wrong")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.stateMismatch = error else {
                return XCTFail("expected .stateMismatch, got \(error)")
            }
        }
    }

    func test_parse_throwsMissingCode_whenCodeAbsent() {
        let url = URL(string: "com.verswyvel.pigeon:/oauth-callback?state=xyz")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.missingCodeInCallback = error else {
                return XCTFail("expected .missingCodeInCallback, got \(error)")
            }
        }
    }

    func test_parse_throwsUserCancelled_whenErrorIsAccessDenied() {
        // Google returns ?error=access_denied when the user cancels the consent screen.
        let url = URL(string: "com.verswyvel.pigeon:/oauth-callback?error=access_denied&state=xyz")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.userCancelled = error else {
                return XCTFail("expected .userCancelled, got \(error)")
            }
        }
    }

    func test_parse_otherErrorFallsThroughAsMissingCode() {
        // Any other ?error= value still ends up as missingCodeInCallback (we treat it as malformed).
        let url = URL(string: "com.verswyvel.pigeon:/oauth-callback?error=invalid_request&state=xyz")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.missingCodeInCallback = error else {
                return XCTFail("expected .missingCodeInCallback, got \(error)")
            }
        }
    }
}
```

Save as `Packages/PigeonAuth/Tests/PigeonAuthTests/URLCallbackParserTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonAuth --filter URLCallbackParserTests 2>&1 | tail -10
```
Expected: compile error `cannot find 'URLCallbackParser' in scope`.

- [ ] **Step 3: Implement URLCallbackParser.swift**

```swift
import Foundation

/// Parses the OAuth callback URL (e.g. `com.verswyvel.pigeon:/oauth-callback?code=...&state=...`).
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
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
swift test --package-path Packages/PigeonAuth --filter URLCallbackParserTests 2>&1 | tail -10
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/URLCallbackParser.swift Packages/PigeonAuth/Tests/PigeonAuthTests/URLCallbackParserTests.swift
git commit -m "auth: add URLCallbackParser for OAuth redirect URLs"
```

---

## Task 5: OAuthTokens + AccountInfo value types

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/OAuthTokens.swift`
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/AccountInfo.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/OAuthTokensTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonAuth

final class OAuthTokensTests: XCTestCase {
    func test_oauthTokens_isValueType() {
        let t1 = OAuthTokens(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 1))
        let t2 = OAuthTokens(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(t1, t2)
    }

    func test_oauthTokens_codableRoundTrip() throws {
        let t = OAuthTokens(
            accessToken: "ya29.foo",
            refreshToken: "1//xx",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let data = try JSONEncoder().encode(t)
        let decoded = try JSONDecoder().decode(OAuthTokens.self, from: data)
        XCTAssertEqual(decoded, t)
    }

    func test_oauthTokens_refreshTokenIsOptional() {
        let t = OAuthTokens(accessToken: "a", refreshToken: nil, expiresAt: Date(timeIntervalSince1970: 0))
        XCTAssertNil(t.refreshToken)
    }

    func test_oauthTokens_isExpired_returnsTrueWhenPast() {
        let pastTokens = OAuthTokens(
            accessToken: "a",
            refreshToken: nil,
            expiresAt: Date(timeIntervalSince1970: 0)
        )
        XCTAssertTrue(pastTokens.isExpired(now: Date(timeIntervalSince1970: 1)))
    }

    func test_oauthTokens_isExpired_returnsTrueWithinSafetyWindow() {
        // 30-second skew window: treat tokens as expired if they expire within 30s.
        let nearExpiry = OAuthTokens(
            accessToken: "a",
            refreshToken: nil,
            expiresAt: Date(timeIntervalSince1970: 100)
        )
        XCTAssertTrue(nearExpiry.isExpired(now: Date(timeIntervalSince1970: 80)))   // 20s before, but within 30s window
        XCTAssertFalse(nearExpiry.isExpired(now: Date(timeIntervalSince1970: 50))) // 50s before, outside window
    }

    func test_accountInfo_codableRoundTrip() throws {
        let info = AccountInfo(email: "user@gmail.com", historyId: "1234567")
        let data = try JSONEncoder().encode(info)
        let decoded = try JSONDecoder().decode(AccountInfo.self, from: data)
        XCTAssertEqual(decoded, info)
    }
}
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonAuth --filter OAuthTokensTests 2>&1 | tail -10
```
Expected: compile error `cannot find 'OAuthTokens' in scope`.

- [ ] **Step 3: Implement OAuthTokens.swift**

```swift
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
```

- [ ] **Step 4: Implement AccountInfo.swift**

```swift
import Foundation

/// A subset of Gmail's `users.getProfile` response we care about.
public struct AccountInfo: Codable, Hashable, Sendable {
    public let email: String
    public let historyId: String

    public init(email: String, historyId: String) {
        self.email = email
        self.historyId = historyId
    }
}
```

- [ ] **Step 5: Run tests**

```bash
swift test --package-path Packages/PigeonAuth --filter OAuthTokensTests 2>&1 | tail -10
```
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/OAuthTokens.swift Packages/PigeonAuth/Sources/PigeonAuth/AccountInfo.swift Packages/PigeonAuth/Tests/PigeonAuthTests/OAuthTokensTests.swift
git commit -m "auth: add OAuthTokens and AccountInfo value types"
```

---

## Task 6: HTTPClient protocol + URLSessionHTTPClient + FakeHTTPClient

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/HTTPClient.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/FakeHTTPClient.swift`

(No dedicated tests for the URLSession concrete impl — it's a thin wrapper. Behavior is tested through `TokenEndpointTests` and `GmailProfileClientTests` using the fake.)

- [ ] **Step 1: Create the Helpers directory**

```bash
mkdir -p Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers
```

- [ ] **Step 2: Implement HTTPClient.swift**

```swift
import Foundation

/// Minimal HTTP abstraction over URLSession, scoped to what PigeonAuth needs.
/// Methods return raw bytes; callers deserialize.
public protocol HTTPClient: Sendable {
    func post(
        url: URL,
        formBody: [String: String],
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse)

    func get(
        url: URL,
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func post(
        url: URL,
        formBody: [String: String],
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = Self.encodeForm(formBody).data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }

    public func get(
        url: URL,
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }

    /// application/x-www-form-urlencoded encoding per RFC 3986.
    static func encodeForm(_ body: [String: String]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        return body
            .sorted { $0.key < $1.key }
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
    }
}
```

- [ ] **Step 3: Implement FakeHTTPClient.swift**

```swift
import Foundation
@testable import PigeonAuth

/// Records every request and returns canned responses in order.
/// Use from any test that needs to exercise HTTP-dependent code without network.
final class FakeHTTPClient: HTTPClient, @unchecked Sendable {
    enum Recorded: Equatable {
        case post(url: URL, formBody: [String: String], headers: [String: String])
        case get(url: URL, headers: [String: String])
    }

    /// Canned responses are consumed in FIFO order.
    /// Each entry is the response to return for the next request.
    var responses: [(Data, HTTPURLResponse)] = []

    /// All requests issued, in order.
    private(set) var requests: [Recorded] = []

    private let lock = NSLock()

    func enqueue(json: String, status: Int = 200, url: URL = URL(string: "https://example.com")!) {
        let data = Data(json.utf8)
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        lock.lock()
        responses.append((data, response))
        lock.unlock()
    }

    func enqueueRaw(_ data: Data, status: Int = 200, url: URL = URL(string: "https://example.com")!) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        lock.lock()
        responses.append((data, response))
        lock.unlock()
    }

    func post(
        url: URL,
        formBody: [String: String],
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse) {
        lock.lock()
        requests.append(.post(url: url, formBody: formBody, headers: headers))
        precondition(!responses.isEmpty, "FakeHTTPClient ran out of canned responses for POST \(url)")
        let next = responses.removeFirst()
        lock.unlock()
        return next
    }

    func get(
        url: URL,
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse) {
        lock.lock()
        requests.append(.get(url: url, headers: headers))
        precondition(!responses.isEmpty, "FakeHTTPClient ran out of canned responses for GET \(url)")
        let next = responses.removeFirst()
        lock.unlock()
        return next
    }
}
```

- [ ] **Step 4: Verify the package builds**

```bash
swift build --package-path Packages/PigeonAuth 2>&1 | tail -5
```
Expected: no errors. If Swift 6 strict concurrency complains about `URLSession.shared` not being Sendable, apply `@preconcurrency import` or rely on the fact that `URLSession.shared` is documented as thread-safe and use `nonisolated`/`Sendable` casts as needed. If a compile error blocks you, report DONE_WITH_CONCERNS with the error.

- [ ] **Step 5: Verify the full suite still passes**

```bash
swift test --package-path Packages/PigeonAuth 2>&1 | tail -5
```
Expected: all prior tests still pass; no new tests added by this task.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/HTTPClient.swift Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/FakeHTTPClient.swift
git commit -m "auth: add HTTPClient protocol with URLSession and Fake implementations"
```

---

## Task 7: TokenStore protocol + KeychainTokenStore + InMemoryTokenStore

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/TokenStore.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/InMemoryTokenStore.swift`

- [ ] **Step 1: Write `TokenStore.swift` with the protocol and KeychainAccess implementation**

```swift
import Foundation
import KeychainAccess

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
```

- [ ] **Step 2: Implement `InMemoryTokenStore.swift` (test helper)**

```swift
import Foundation
@testable import PigeonAuth

/// In-memory TokenStore for unit tests. Thread-safe via NSLock.
final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private var storage: [String: String] = [:]
    private let lock = NSLock()

    func saveRefreshToken(_ token: String, forEmail email: String) async throws {
        lock.lock(); defer { lock.unlock() }
        storage[email] = token
    }

    func readRefreshToken(forEmail email: String) async throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return storage[email]
    }

    func deleteRefreshToken(forEmail email: String) async throws {
        lock.lock(); defer { lock.unlock() }
        storage.removeValue(forKey: email)
    }
}
```

- [ ] **Step 3: Verify the package builds**

```bash
swift build --package-path Packages/PigeonAuth 2>&1 | tail -5
```
Expected: no errors. If KeychainAccess 4.x raises Swift 6 concurrency warnings on import, apply `@preconcurrency import KeychainAccess`.

- [ ] **Step 4: Write a smoke test for `InMemoryTokenStore`**

Create `Packages/PigeonAuth/Tests/PigeonAuthTests/InMemoryTokenStoreTests.swift`:

```swift
import XCTest
@testable import PigeonAuth

final class InMemoryTokenStoreTests: XCTestCase {
    func test_saveAndRead() async throws {
        let store = InMemoryTokenStore()
        try await store.saveRefreshToken("rt-1", forEmail: "user@example.com")
        let read = try await store.readRefreshToken(forEmail: "user@example.com")
        XCTAssertEqual(read, "rt-1")
    }

    func test_readMissingReturnsNil() async throws {
        let store = InMemoryTokenStore()
        let read = try await store.readRefreshToken(forEmail: "absent@example.com")
        XCTAssertNil(read)
    }

    func test_saveOverwrites() async throws {
        let store = InMemoryTokenStore()
        try await store.saveRefreshToken("rt-1", forEmail: "u@x.com")
        try await store.saveRefreshToken("rt-2", forEmail: "u@x.com")
        let read = try await store.readRefreshToken(forEmail: "u@x.com")
        XCTAssertEqual(read, "rt-2")
    }

    func test_deleteRemovesEntry() async throws {
        let store = InMemoryTokenStore()
        try await store.saveRefreshToken("rt", forEmail: "u@x.com")
        try await store.deleteRefreshToken(forEmail: "u@x.com")
        let read = try await store.readRefreshToken(forEmail: "u@x.com")
        XCTAssertNil(read)
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

```bash
swift test --package-path Packages/PigeonAuth --filter InMemoryTokenStoreTests 2>&1 | tail -10
```
Expected: `Executed 4 tests, with 0 failures`.

We intentionally do NOT write tests for `KeychainTokenStore` itself — the macOS Keychain isn't reliably available in unit-test contexts, and the wrapper is a thin pass-through to KeychainAccess. End-to-end Keychain behavior is exercised by manual smoke tests in Plan F.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonAuth
git commit -m "auth: add TokenStore protocol, KeychainTokenStore, InMemoryTokenStore"
```

---

## Task 8: TokenEndpoint — exchangeCode + refresh

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/TokenEndpoint.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/TokenEndpointTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonAuth

final class TokenEndpointTests: XCTestCase {
    private let config = OAuthConfig.pigeonGmail(clientId: "test-client-id")

    func test_exchangeCode_postsExpectedFormAndParsesTokens() async throws {
        let http = FakeHTTPClient()
        http.enqueue(json: """
            {
              "access_token": "ya29.abc",
              "expires_in": 3599,
              "refresh_token": "1//rt",
              "scope": "https://mail.google.com/",
              "token_type": "Bearer"
            }
            """)
        let endpoint = TokenEndpoint(http: http, config: config, now: { Date(timeIntervalSince1970: 1_700_000_000) })

        let tokens = try await endpoint.exchangeCode("auth-code-xyz", codeVerifier: "verifier-abc")

        XCTAssertEqual(tokens.accessToken, "ya29.abc")
        XCTAssertEqual(tokens.refreshToken, "1//rt")
        XCTAssertEqual(tokens.expiresAt, Date(timeIntervalSince1970: 1_700_000_000 + 3599))

        guard case .post(let url, let body, _) = http.requests.first else {
            return XCTFail("expected a POST request")
        }
        XCTAssertEqual(url, URL(string: "https://oauth2.googleapis.com/token")!)
        XCTAssertEqual(body["grant_type"], "authorization_code")
        XCTAssertEqual(body["code"], "auth-code-xyz")
        XCTAssertEqual(body["code_verifier"], "verifier-abc")
        XCTAssertEqual(body["client_id"], "test-client-id")
        XCTAssertEqual(body["redirect_uri"], "com.verswyvel.pigeon:/oauth-callback")
    }

    func test_exchangeCode_throwsOnNon200() async throws {
        let http = FakeHTTPClient()
        http.enqueue(json: """
            {"error": "invalid_grant", "error_description": "Bad code"}
            """, status: 400)
        let endpoint = TokenEndpoint(http: http, config: config, now: { Date() })

        do {
            _ = try await endpoint.exchangeCode("bad", codeVerifier: "v")
            XCTFail("expected throw")
        } catch let error as AuthError {
            guard case .tokenExchangeFailed(let status, _) = error else {
                return XCTFail("expected .tokenExchangeFailed, got \(error)")
            }
            XCTAssertEqual(status, 400)
        }
    }

    func test_refresh_postsExpectedFormAndParsesTokens() async throws {
        let http = FakeHTTPClient()
        http.enqueue(json: """
            {
              "access_token": "ya29.new",
              "expires_in": 3599,
              "scope": "https://mail.google.com/",
              "token_type": "Bearer"
            }
            """)
        let endpoint = TokenEndpoint(http: http, config: config, now: { Date(timeIntervalSince1970: 1_700_000_000) })

        let tokens = try await endpoint.refresh(refreshToken: "old-refresh")

        XCTAssertEqual(tokens.accessToken, "ya29.new")
        // Refresh response often omits refresh_token; we keep nil and let caller preserve the old one.
        XCTAssertNil(tokens.refreshToken)
        XCTAssertEqual(tokens.expiresAt, Date(timeIntervalSince1970: 1_700_000_000 + 3599))

        guard case .post(_, let body, _) = http.requests.first else {
            return XCTFail("expected a POST")
        }
        XCTAssertEqual(body["grant_type"], "refresh_token")
        XCTAssertEqual(body["refresh_token"], "old-refresh")
        XCTAssertEqual(body["client_id"], "test-client-id")
    }

    func test_refresh_preservesProvidedRefreshTokenIfReturned() async throws {
        let http = FakeHTTPClient()
        http.enqueue(json: """
            {
              "access_token": "ya29.new",
              "expires_in": 3599,
              "refresh_token": "rotated",
              "token_type": "Bearer"
            }
            """)
        let endpoint = TokenEndpoint(http: http, config: config, now: { Date(timeIntervalSince1970: 0) })

        let tokens = try await endpoint.refresh(refreshToken: "old")
        XCTAssertEqual(tokens.refreshToken, "rotated")
    }

    func test_refresh_throwsOnNon200() async throws {
        let http = FakeHTTPClient()
        http.enqueue(json: """
            {"error": "invalid_grant"}
            """, status: 400)
        let endpoint = TokenEndpoint(http: http, config: config, now: { Date() })

        do {
            _ = try await endpoint.refresh(refreshToken: "bad")
            XCTFail("expected throw")
        } catch let error as AuthError {
            guard case .tokenExchangeFailed(let status, _) = error else {
                return XCTFail("expected .tokenExchangeFailed, got \(error)")
            }
            XCTAssertEqual(status, 400)
        }
    }
}
```

Save as `Packages/PigeonAuth/Tests/PigeonAuthTests/TokenEndpointTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonAuth --filter TokenEndpointTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement TokenEndpoint.swift**

```swift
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
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonAuth --filter TokenEndpointTests 2>&1 | tail -10
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/TokenEndpoint.swift Packages/PigeonAuth/Tests/PigeonAuthTests/TokenEndpointTests.swift
git commit -m "auth: add TokenEndpoint for code exchange and token refresh"
```

---

## Task 9: GmailProfileClient

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/GmailProfileClient.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/GmailProfileClientTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonAuth

final class GmailProfileClientTests: XCTestCase {
    func test_getProfile_returnsParsedAccountInfo() async throws {
        let http = FakeHTTPClient()
        http.enqueue(json: """
            {
              "emailAddress": "user@gmail.com",
              "messagesTotal": 12345,
              "threadsTotal": 678,
              "historyId": "9876543"
            }
            """)
        let client = GmailProfileClient(http: http)

        let info = try await client.getProfile(accessToken: "ya29.test")

        XCTAssertEqual(info.email, "user@gmail.com")
        XCTAssertEqual(info.historyId, "9876543")

        guard case .get(let url, let headers) = http.requests.first else {
            return XCTFail("expected GET request")
        }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!)
        XCTAssertEqual(headers["Authorization"], "Bearer ya29.test")
    }

    func test_getProfile_throwsOnNon200() async throws {
        let http = FakeHTTPClient()
        http.enqueue(json: """{"error": {"code": 401, "message": "Invalid Credentials"}}""", status: 401)
        let client = GmailProfileClient(http: http)

        do {
            _ = try await client.getProfile(accessToken: "bad-token")
            XCTFail("expected throw")
        } catch let error as AuthError {
            guard case .profileFetchFailed(let status, _) = error else {
                return XCTFail("expected .profileFetchFailed, got \(error)")
            }
            XCTAssertEqual(status, 401)
        }
    }
}
```

Save as `Packages/PigeonAuth/Tests/PigeonAuthTests/GmailProfileClientTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonAuth --filter GmailProfileClientTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement GmailProfileClient.swift**

```swift
import Foundation

/// Fetches `users.getProfile` from Gmail. Returns the email + historyId we
/// need to create a Pigeon `Account` row.
public struct GmailProfileClient: Sendable {
    private let http: any HTTPClient

    public init(http: any HTTPClient) {
        self.http = http
    }

    public func getProfile(accessToken: String) async throws -> AccountInfo {
        let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!
        let (data, response) = try await http.get(
            url: url,
            headers: ["Authorization": "Bearer \(accessToken)"]
        )

        guard response.statusCode == 200 else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw AuthError.profileFetchFailed(status: response.statusCode, body: bodyText)
        }

        let parsed = try JSONDecoder().decode(ProfileResponse.self, from: data)
        return AccountInfo(email: parsed.emailAddress, historyId: parsed.historyId)
    }

    private struct ProfileResponse: Decodable {
        let emailAddress: String
        let historyId: String
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonAuth --filter GmailProfileClientTests 2>&1 | tail -10
```
Expected: `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/GmailProfileClient.swift Packages/PigeonAuth/Tests/PigeonAuthTests/GmailProfileClientTests.swift
git commit -m "auth: add GmailProfileClient for users.getProfile"
```

---

## Task 10: BrowserAuthSession protocol + ASWebAuth implementation + FakeBrowserAuthSession

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/BrowserAuthSession.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/FakeBrowserAuthSession.swift`

(No tests for the concrete ASWebAuthenticationSession wrapper — it requires an active app + browser interaction. Manual smoke testing in Plan F.)

- [ ] **Step 1: Implement `BrowserAuthSession.swift`**

```swift
import Foundation
import AuthenticationServices

/// Wraps the system browser auth flow. The real implementation uses
/// `ASWebAuthenticationSession`; tests use `FakeBrowserAuthSession`.
public protocol BrowserAuthSession: Sendable {
    /// Open `authorizeURL` in the system browser, wait for the user to
    /// complete or cancel, return the callback URL (e.g.
    /// `com.verswyvel.pigeon:/oauth-callback?code=...&state=...`).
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
        try await withCheckedThrowingContinuation { continuation in
            Task { @MainActor in
                let session = ASWebAuthenticationSession(
                    url: authorizeURL,
                    callbackURLScheme: callbackURLScheme
                ) { callbackURL, error in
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
```

- [ ] **Step 2: Implement `FakeBrowserAuthSession.swift`**

```swift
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
        lock.lock()
        lastAuthorizeURL = authorizeURL
        lastCallbackScheme = callbackURLScheme
        let result = nextResult
        lock.unlock()

        guard let result = result else {
            fatalError("FakeBrowserAuthSession.nextResult not set")
        }
        switch result {
        case .success(let url): return url
        case .failure(let error): throw error
        }
    }
}
```

- [ ] **Step 3: Verify the package builds**

```bash
swift build --package-path Packages/PigeonAuth 2>&1 | tail -10
```
Expected: no errors. `AuthenticationServices` is a system framework; should resolve without dependency tweaks.

If Swift 6 strict concurrency complains about `NSApplication.shared.keyWindow` or `ASWebAuthenticationSession`: those are platform APIs not yet fully annotated. Use `@preconcurrency` or `MainActor.assumeIsolated` workarounds as needed. Report DONE_WITH_CONCERNS if you have to deviate from the listed code.

- [ ] **Step 4: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/BrowserAuthSession.swift Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/FakeBrowserAuthSession.swift
git commit -m "auth: add BrowserAuthSession protocol with ASWebAuth and Fake implementations"
```

---

## Task 11: AuthCoordinator — the public facade

This is the orchestrator that ties Tasks 1–10 together. End-to-end TDD with all fakes.

**Files:**
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/AuthCoordinatorTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonAuth

final class AuthCoordinatorTests: XCTestCase {
    private let config = OAuthConfig.pigeonGmail(clientId: "test-client-id")

    private func makeCoordinator() -> (AuthCoordinator, FakeHTTPClient, InMemoryTokenStore, FakeBrowserAuthSession) {
        let http = FakeHTTPClient()
        let store = InMemoryTokenStore()
        let browser = FakeBrowserAuthSession()
        let coordinator = AuthCoordinator(
            config: config,
            http: http,
            tokenStore: store,
            browser: browser,
            now: { Date(timeIntervalSince1970: 1_700_000_000) }
        )
        return (coordinator, http, store, browser)
    }

    func test_addAccount_happyPath_returnsAccountInfoAndPersistsRefreshToken() async throws {
        let (coordinator, http, store, browser) = makeCoordinator()

        // Configure browser to return a valid callback. AuthCoordinator generates state internally,
        // so we route the browser to echo the state it receives via the authorize URL.
        browser.nextResult = .success(URL(string: "com.verswyvel.pigeon:/oauth-callback?code=auth-code&state=PLACEHOLDER")!)

        // We can't predict the random state, so use the trick: intercept the authorizeURL,
        // extract the state param, then update the browser to return that state.
        // To keep this simple in tests, we override the browser AFTER the first call attempt.
        let task = Task { try await coordinator.addAccount() }

        // Wait for the browser to be invoked.
        try await Task.sleep(nanoseconds: 100_000_000)  // 100ms
        let authorizeURL = browser.lastAuthorizeURL!
        let state = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)!
            .queryItems!
            .first(where: { $0.name == "state" })!.value!
        browser.nextResult = .success(URL(string: "com.verswyvel.pigeon:/oauth-callback?code=auth-code&state=\(state)")!)

        // Enqueue token + profile responses.
        http.enqueue(json: """
            {"access_token": "ya29.x", "expires_in": 3599, "refresh_token": "1//rt", "token_type": "Bearer"}
            """)
        http.enqueue(json: """
            {"emailAddress": "user@gmail.com", "historyId": "777", "messagesTotal": 0, "threadsTotal": 0}
            """)

        let info = try await task.value

        XCTAssertEqual(info.email, "user@gmail.com")
        XCTAssertEqual(info.historyId, "777")
        let stored = try await store.readRefreshToken(forEmail: "user@gmail.com")
        XCTAssertEqual(stored, "1//rt")
    }
    // Note: the above test is fragile due to the state-handshake dance. We add a
    // simpler factory-based test below for the critical paths.

    func test_accessToken_returnsFreshTokenWhenNotExpired() async throws {
        let (coordinator, _, _, _) = makeCoordinator()

        // Manually inject a fresh access token via the test-only seedAccessToken hook.
        coordinator._seedFreshAccessToken(
            email: "user@gmail.com",
            accessToken: "ya29.fresh",
            expiresAt: Date(timeIntervalSince1970: 1_700_010_000)  // 10 000 s in the future
        )

        let token = try await coordinator.accessToken(forEmail: "user@gmail.com")
        XCTAssertEqual(token, "ya29.fresh")
    }

    func test_accessToken_refreshesWhenExpired() async throws {
        let (coordinator, http, store, _) = makeCoordinator()

        // Stage refresh token in the store.
        try await store.saveRefreshToken("old-rt", forEmail: "user@gmail.com")

        // Seed an EXPIRED in-memory access token.
        coordinator._seedFreshAccessToken(
            email: "user@gmail.com",
            accessToken: "ya29.expired",
            expiresAt: Date(timeIntervalSince1970: 1_000_000_000)  // far in the past
        )

        // Enqueue refresh response.
        http.enqueue(json: """
            {"access_token": "ya29.new", "expires_in": 3599, "token_type": "Bearer"}
            """)

        let token = try await coordinator.accessToken(forEmail: "user@gmail.com")
        XCTAssertEqual(token, "ya29.new")

        guard case .post(_, let body, _) = http.requests.first else {
            return XCTFail("expected refresh POST")
        }
        XCTAssertEqual(body["grant_type"], "refresh_token")
        XCTAssertEqual(body["refresh_token"], "old-rt")
    }

    func test_accessToken_throwsRefreshFailed_when401() async throws {
        let (coordinator, http, store, _) = makeCoordinator()
        try await store.saveRefreshToken("old-rt", forEmail: "user@gmail.com")
        coordinator._seedFreshAccessToken(
            email: "user@gmail.com",
            accessToken: "ya29.expired",
            expiresAt: Date(timeIntervalSince1970: 1_000_000_000)
        )
        http.enqueue(json: """{"error": "invalid_grant"}""", status: 400)

        do {
            _ = try await coordinator.accessToken(forEmail: "user@gmail.com")
            XCTFail("expected throw")
        } catch let error as AuthError {
            // Implementation translates token endpoint failure to refreshFailed for accountId surfaces.
            guard case .refreshFailed = error else {
                return XCTFail("expected .refreshFailed, got \(error)")
            }
        }
    }

    func test_removeAccount_deletesRefreshToken() async throws {
        let (coordinator, _, store, _) = makeCoordinator()
        try await store.saveRefreshToken("rt", forEmail: "user@gmail.com")

        try await coordinator.removeAccount(email: "user@gmail.com")

        let read = try await store.readRefreshToken(forEmail: "user@gmail.com")
        XCTAssertNil(read)
    }
}
```

Save as `Packages/PigeonAuth/Tests/PigeonAuthTests/AuthCoordinatorTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonAuth --filter AuthCoordinatorTests 2>&1 | tail -15
```
Expected: compile error — `AuthCoordinator` doesn't exist.

- [ ] **Step 3: Implement AuthCoordinator.swift**

```swift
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
            callbackURLScheme: "com.verswyvel.pigeon"
        )

        let code = try URLCallbackParser.parse(callbackURL, expectedState: state)
        let tokens = try await endpoint.exchangeCode(code, codeVerifier: pkce.verifier)
        let info = try await profileClient.getProfile(accessToken: tokens.accessToken)

        if let refreshToken = tokens.refreshToken {
            try await tokenStore.saveRefreshToken(refreshToken, forEmail: info.email)
        }
        // Cache the fresh access token so the very next operation doesn't refresh.
        lock.lock()
        accessTokenCache[info.email] = tokens
        lock.unlock()

        return info
    }

    // MARK: - Access token (cached + refreshed on demand)

    /// Return a valid access token for `email`, refreshing if needed.
    public func accessToken(forEmail email: String) async throws -> String {
        lock.lock()
        let cached = accessTokenCache[email]
        lock.unlock()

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

        // Cache the access token (carry over the existing refresh token).
        let merged = OAuthTokens(
            accessToken: refreshed.accessToken,
            refreshToken: refreshed.refreshToken ?? refreshToken,
            expiresAt: refreshed.expiresAt
        )
        lock.lock()
        accessTokenCache[email] = merged
        lock.unlock()

        return refreshed.accessToken
    }

    // MARK: - Remove

    /// Forget the account: delete its refresh token + clear cached access token.
    public func removeAccount(email: String) async throws {
        try await tokenStore.deleteRefreshToken(forEmail: email)
        lock.lock()
        accessTokenCache.removeValue(forKey: email)
        lock.unlock()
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
        lock.lock()
        accessTokenCache[email] = OAuthTokens(accessToken: accessToken, refreshToken: nil, expiresAt: expiresAt)
        lock.unlock()
    }
}
```

- [ ] **Step 4: Run the tests**

```bash
swift test --package-path Packages/PigeonAuth --filter AuthCoordinatorTests 2>&1 | tail -15
```
Expected: `Executed 5 tests, with 0 failures`.

The `test_addAccount_happyPath_...` test uses a small dance to peek the random state, since the coordinator generates it internally. If this test is flaky on slow machines, increase the sleep from 100ms to 500ms. If it fails reproducibly, report DONE_WITH_CONCERNS — the alternative is exposing `state` generation as an injectable seam, which we don't want in production code.

- [ ] **Step 5: Verify full suite**

```bash
swift test --package-path Packages/PigeonAuth 2>&1 | tail -5
```
Expected: all tests pass. Approximate count: 6 (AuthError) + 5 (PKCE) + 5 (URLCallback) + 6 (OAuthTokens) + 5 (TokenEndpoint) + 2 (GmailProfile) + 4 (InMemoryTokenStore) + 5 (AuthCoordinator) = 38 tests.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift Packages/PigeonAuth/Tests/PigeonAuthTests/AuthCoordinatorTests.swift
git commit -m "auth: add AuthCoordinator orchestrating PKCE, browser, token exchange, Keychain"
```

---

## Task 12: Final verification — full suite + app build + inventory

**Files:** none modified.

- [ ] **Step 1: Run the full PigeonAuth test suite**

```bash
swift test --package-path Packages/PigeonAuth 2>&1 | tail -10
```
Expected: ~38 tests, 0 failures.

- [ ] **Step 2: Verify the app still builds**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`. (The app target doesn't import PigeonAuth yet — that wiring lands in Plan F — but the package must still resolve cleanly via the Xcode workspace.)

- [ ] **Step 3: Inventory check**

```bash
for f in \
  Packages/PigeonAuth/Sources/PigeonAuth/AuthError.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/OAuthConfig.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/PKCE.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/URLCallbackParser.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/OAuthTokens.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/AccountInfo.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/HTTPClient.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/TokenStore.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/BrowserAuthSession.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/TokenEndpoint.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/GmailProfileClient.swift \
  Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift \
  Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/FakeHTTPClient.swift \
  Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/InMemoryTokenStore.swift \
  Packages/PigeonAuth/Tests/PigeonAuthTests/Helpers/FakeBrowserAuthSession.swift; do
  test -f "$f" && echo "OK $f" || echo "MISSING $f"
done
```
Expected: 15 lines of `OK ...`.

- [ ] **Step 4: Confirm placeholder removed**

```bash
test ! -f Packages/PigeonAuth/Sources/PigeonAuth/_PigeonAuth.swift && echo "OK source placeholder gone" || echo "FAIL"
test ! -f Packages/PigeonAuth/Tests/PigeonAuthTests/_PigeonAuthTests.swift && echo "OK test placeholder gone" || echo "FAIL"
```

- [ ] **Step 5: Verify working tree is clean**

```bash
git status --porcelain
```
Expected: empty.

- [ ] **Step 6: Report back**

Report: "Plan C complete. PigeonAuth has full OAuth 2.0 + PKCE flow, Keychain-backed token persistence, ASWebAuthenticationSession integration, and ~38 unit tests against fakes. Ready for Plan D (PigeonGmail)."

---

## Self-Review Notes

- **Spec §6 coverage:** PKCE (Task 3), URL callback parsing (Task 4), token exchange + refresh (Task 8), profile fetch + AccountInfo (Tasks 5, 9), Keychain refresh-token store (Task 7), ASWebAuthenticationSession wrapper (Task 10), AuthCoordinator facade (Task 11). The scope `gmail.readonly + gmail.modify + gmail.send` matches spec §6 step 3.
- **Spec §10 errors:** `AuthError` (Task 1) conforms to `PigeonError`, with `recoveryAction: .reauthenticate(...)` for the refresh-failed case as the spec specifies.
- **Spec §11 testing:** strict TDD per task. All HTTP interactions stubbed via `FakeHTTPClient`, all Keychain interactions stubbed via `InMemoryTokenStore`, all browser interactions stubbed via `FakeBrowserAuthSession`. Live API integration tests are NOT in Plan C (they belong to a manual smoke test in Plan F or future plan).
- **Type consistency:** `OAuthTokens` uses `accessToken/refreshToken/expiresAt` consistently. `AccountInfo` uses `email/historyId`. PKCE pair uses `verifier/challenge`. `TokenEndpoint.exchangeCode` and `.refresh` both return `OAuthTokens`.
- **Security non-negotiables (spec §6 + agent workflow):** refresh tokens NEVER live anywhere except Keychain (or the in-memory test fake). Access tokens NEVER persist — they only sit in `AuthCoordinator.accessTokenCache` and are dropped on process exit. No tokens are logged anywhere. PKCE S256 is mandatory.
- **One thing I deliberately punted:** `KeychainTokenStore` itself has no unit tests because the macOS Keychain doesn't behave predictably in unit-test contexts (especially without a logged-in user). End-to-end coverage of that path is a Plan F manual smoke item.
- **One known fragility:** `AuthCoordinatorTests.test_addAccount_happyPath_...` uses a 100ms sleep to let the coordinator generate the OAuth state before snatching it from the captured `authorizeURL`. If this becomes flaky we have two escape hatches: increase the sleep, or expose a deterministic state-generator seam. Both are documented in Task 11 Step 4.
- **No placeholders:** scanned for TBD/TODO/"fill in" — none present.
- **Deliberately deferred:** account-add UI sheet (Plan F), URL scheme registration in Info.plist (not needed for ASWebAuth callback per `callbackURLScheme:` parameter — only needed if other apps deep-link into Pigeon), live Gmail API integration tests gated by `PIGEON_RUN_LIVE_TESTS=1` (future).
