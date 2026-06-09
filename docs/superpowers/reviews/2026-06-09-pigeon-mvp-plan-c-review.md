# Review — Pigeon MVP Plan C (PigeonAuth: OAuth 2.0 desktop flow) — 2026-06-09

**Diff range:** `f6453a0..HEAD` (12 execution commits `2cc1498` → `d1eff6f` + 1 mid-task fix `7a8f747`)
**Files reviewed:** 12 implementation files (`AuthError.swift`, `OAuthConfig.swift`, `PKCE.swift`, `URLCallbackParser.swift`, `OAuthTokens.swift`, `AccountInfo.swift`, `HTTPClient.swift`, `TokenStore.swift`, `TokenEndpoint.swift`, `GmailProfileClient.swift`, `BrowserAuthSession.swift`, `AuthCoordinator.swift`) + 3 test helpers (`FakeHTTPClient.swift`, `InMemoryTokenStore.swift`, `FakeBrowserAuthSession.swift`) + 8 test files (`AuthErrorTests`, `PKCETests`, `URLCallbackParserTests`, `OAuthTokensTests`, `InMemoryTokenStoreTests`, `TokenEndpointTests`, `GmailProfileClientTests`, `AuthCoordinatorTests`) + `PigeonCore/Errors.swift` and `PigeonCore/Account.swift` for protocol contracts.
**Verdict:** APPROVE-WITH-NOTES

Plan C is a clean, security-conscious delivery of the entire OAuth 2.0 desktop flow into `PigeonAuth`. Every spec §6 requirement is present and correct: PKCE (S256 with 64-byte random verifier and SHA-256 challenge, the `code_challenge_method` constant pinned), correct authorize-URL parameters (`response_type=code`, `access_type=offline`, `prompt=consent`, scope joined by space), correct three scopes (`gmail.readonly` + `gmail.modify` + `gmail.send`), refresh-token-only Keychain persistence under `com.verswyvel.pigeon.oauth` keyed by email, in-memory access-token cache only, profile fetched via `gmail/v1/users/me/profile` rather than the OAuth2 userinfo endpoint, custom callback scheme `com.verswyvel.pigeon`, and 30-second expiry safety window. `AuthError` is exhaustive and `PigeonError`-conforming with the correct `.reauthenticate(accountId:)` recovery action for refresh failures. The protocol seams (`HTTPClient`, `TokenStore`, `BrowserAuthSession`) are minimal and complete; every test goes through one of the three fakes; no test touches a real socket, real Keychain, or `ASWebAuthenticationSession`. The test-only `_seedFreshAccessToken` seam is internal, narrow, and well-named.

No BLOCKING findings. Five ADVISORY notes follow: a soft mismatch between `AuthError.refreshFailed`'s `accountId` payload and `PigeonCore.AccountID` semantics, complete absence of `os.Logger` calls (spec §10 requires `.info` on auth state transitions and `.error` on failures), an underlying-error swallow inside `AuthCoordinator.refreshAccessToken`, an out-of-order check in `URLCallbackParser` (error vs state), and a small API-surface widening in `AuthCoordinator`.

## Findings

### [ADVISORY] `AuthError.refreshFailed(accountId:)` carries an email, not an `AccountID` (confidence: 85)

**File:** `Packages/PigeonAuth/Sources/PigeonAuth/AuthError.swift:9,44`; `Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift:76,83`

```swift
// AuthError.swift
case refreshFailed(accountId: String)
// ...
case .refreshFailed(let accountId):
    return UserFacingError(
        ...
        recoveryAction: .reauthenticate(accountId: AccountID(accountId))
    )

// AuthCoordinator.swift
throw AuthError.refreshFailed(accountId: email)
```

Every site that throws `.refreshFailed` passes the user's **email** (`email: String`), but the case is named `accountId` and the `UserFacing` projection wraps it directly in `AccountID(...)`. `PigeonCore.AccountID` is the typed-ID used as the primary key of `accounts.id` (see `Packages/PigeonStorage/Sources/PigeonStorage/Records/AccountRecord.swift:30,41`). The convention established by `AccountRecord` is that `Account.id.rawValue` is the row's `accounts.id` — not the email. So `AccountID(email)` is a fabricated ID that will NOT round-trip to any real account row in the database.

The UI's downstream `.reauthenticate(accountId:)` handler (Plan F) will receive `AccountID("user@gmail.com")` and almost certainly try to use it to look up the account — which will miss. Either the lookup will need a side-channel `lookupAccount(byEmail:)` fallback, or the badge / re-auth flow will silently no-op.

**Recommendation:** Change the case signature to `case refreshFailed(accountId: AccountID)` (import `PigeonCore`) and have `AuthCoordinator` accept the real `AccountID` at the call boundary — i.e. `accessToken(forAccount: Account)` or `accessToken(forEmail email: String, accountId: AccountID)`. The UI/sync layer already holds the `Account` row when it asks for a token (it just resolved which account's inbox to fetch). At minimum, rename the associated value to `email` and accept the rename downstream in Plan F — but the typed-ID variant is the cheaper long-term fix because `RecoveryAction.reauthenticate` is already strongly typed.

---

### [ADVISORY] No `os.Logger` calls anywhere in `PigeonAuth` — spec §10 logging policy not yet implemented (confidence: 85)

**File:** `Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift` (entire file); `TokenEndpoint.swift`; `BrowserAuthSession.swift`; `URLCallbackParser.swift`; `TokenStore.swift` (`KeychainTokenStore`)

Spec §10 is explicit: "Sync events log at `.debug`. Errors at `.error`. Auth state transitions at `.info`." A `grep` across `Packages/PigeonAuth/Sources` for `Logger`, `os.Logger`, or `import os` returns zero matches. The result is that every interesting auth state transition is invisible from Console.app and from a captured `os_log` archive:

- `AuthCoordinator.addAccount` doesn't log "add account flow started for email …".
- `AuthCoordinator.refreshAccessToken` doesn't log "refreshing token for …" or "refresh failed for …" (the underlying error is discarded — see next finding).
- `URLCallbackParser` doesn't log `userCancelled` vs `stateMismatch` distinctions, both of which are user-actionable signals.
- `KeychainTokenStore` doesn't log Keychain access failures — only re-throws as `AuthError.keychainAccessFailed(detail:)`.
- `ASWebAuthenticationBrowserSession` doesn't log the start/end of the system browser session.

Spec §10 also requires that emails be masked (`j***@example.com`) before logging — so the gap is double: the logger isn't there, and once it is, the masking helper needs to exist too.

The constraints for this review say not to flag the absence of `KeychainTokenStore` unit tests — but logging is a separate concern from testing and is explicit in the spec. None of this needs to be fixed before Plan D ships (PigeonGmail's sync engine doesn't read these logs), but it should land before the app is run by a human in Plan F, otherwise the field-diagnostic path is dead on arrival.

**Recommendation:** Add a small `internal` `Logger` factory in `PigeonAuth` — e.g. a one-liner in `AuthCoordinator.swift`:

```swift
import os
private let logger = Logger(subsystem: "com.verswyvel.pigeon", category: "auth")
```

Plus an `internal func maskEmail(_ email: String) -> String` helper (e.g. `j***@example.com`). Then log at `.info` on `addAccount` start/end, at `.info` on `refresh` start, at `.error` on every `throw AuthError.*` site. Defer the actual masking utility to a `PigeonCore` extension in Plan D so it's reused by `PigeonGmail` and `PigeonSync`.

---

### [ADVISORY] `AuthCoordinator.refreshAccessToken` collapses every underlying error into `.refreshFailed`, with no signal preserved (confidence: 80)

**File:** `Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift:74-84`

```swift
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
    ...
}
```

The plan's self-review explicitly flagged this as intentional: "refresh fall back to .refreshFailed regardless of underlying error". It matches the spec's policy that the *UI* should see `.reauthenticate` regardless of the underlying network/HTTP cause. But the `catch` discards the original `Error` entirely — neither stored nor logged. Distinguishing between:

- A **transient** network error during refresh (DNS failure, captive portal, server 500), which a retry-after-30s would resolve, and
- A **terminal** `invalid_grant` from Google indicating the refresh token has been revoked,

is impossible from outside this function. PigeonSync (Plan E) will be unable to implement the spec §6 "Two consecutive 401s after refresh → mark account `last_sync_status = "error"`" rule because it cannot tell whether the first refresh failure was transient or terminal.

Additionally, the `tokenStore.readRefreshToken` line a few lines above can itself throw `AuthError.keychainAccessFailed(detail:)` (via `KeychainTokenStore`). That throw is not caught by this `do/catch`, so it will propagate as `.keychainAccessFailed` rather than `.refreshFailed`. That mismatch with the function's "always throws .refreshFailed" contract is at minimum a documentation gap.

**Recommendation:** Either (a) add an associated `underlying: AuthError` (or `underlying: Error`) to `.refreshFailed` and store the wrapped error, then log it at `.error` (paired with the previous finding) — `case refreshFailed(accountId: AccountID, underlying: Error?)`; or (b) keep the case shape but log the underlying error at `.error` before re-throwing, so the diagnostic survives. Option (a) is preferable because PigeonSync will need to read it to implement the 2x-401 escalation rule. Either way, also catch the `readRefreshToken` throw and translate it consistently (or document that `keychainAccessFailed` is a permissible alternative throw from `accessToken(forEmail:)`).

---

### [ADVISORY] `URLCallbackParser` checks `error=…` before validating `state` (confidence: 75)

**File:** `Packages/PigeonAuth/Sources/PigeonAuth/URLCallbackParser.swift:12-23`

```swift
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
```

OAuth's CSRF protection (the `state` parameter) is designed to make sure the callback came from the same browser session that initiated the request. The current ordering means the parser will trust the `error=access_denied` query parameter **before** confirming the callback even belongs to this session. In practice the macOS attack surface here is tiny — `ASWebAuthenticationSession` only delivers callbacks for the exact `callbackURLScheme` we registered, and a hostile process forging a URL into our own URL handler is a much bigger security problem than this — but the spec calls for verifying state on every callback, and the conventional ordering is: parse → verify state → branch on error/code.

The user-visible effect today is benign: an attacker who somehow injected `?error=access_denied&state=anything` would only trigger a `userCancelled` toast in the UI. But once Plan F wires the app's `CFBundleURLTypes` handler to route external `com.verswyvel.pigeon://...` URLs into the same parser (which is the documented eventual use, per spec §6: "The app delegate routes incoming `com.verswyvel.pigeon:/oauth-callback?...` URLs to `PigeonAuth`"), the trust boundary moves outward and ordering matters more.

**Recommendation:** Swap the two blocks — verify `state` first, then branch on `error` vs `code`. Add a test for `state=wrong&error=access_denied` that asserts `.stateMismatch` (not `.userCancelled`). The current test suite has `test_parse_throwsUserCancelled_whenErrorIsAccessDenied` but does not exercise the "error parameter + wrong state" combination.

---

### [ADVISORY] `AuthCoordinator._seedFreshAccessToken` is `internal` test scaffolding but lives on the production class (confidence: 70)

**File:** `Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift:145-149`

```swift
// MARK: - Test-only seam

/// Test helper. Seeds the in-memory access-token cache so tests can drive
/// the `accessToken(forEmail:)` and refresh-on-expiry paths without running
/// the full add-account flow.
func _seedFreshAccessToken(email: String, accessToken: String, expiresAt: Date) {
    lock.withLock {
        accessTokenCache[email] = OAuthTokens(accessToken: accessToken, refreshToken: nil, expiresAt: expiresAt)
    }
}
```

The seam is correctly `internal` (default access) and only reachable via `@testable import PigeonAuth`, which is the right approach. The naming (underscore prefix + "Test-only seam" comment) is also good. The mild concern is that the symbol still ships in the production module's binary, and a future engineer porting `AuthCoordinator` to a different storage strategy (e.g. a small JSON cache on disk so a process restart doesn't force a refresh) could accidentally invoke this seam outside tests via `@testable` boundary leakage.

A more disciplined alternative is to factor the cache into a `protocol AccessTokenCache: Sendable { ... }` with `InMemoryAccessTokenCache` / a fake test impl, and inject — same pattern already used for `HTTPClient`, `TokenStore`, `BrowserAuthSession`. Then no test-only seam exists on the production class at all. This is consistent with the rest of the architecture and would also let Plan E reuse the cache abstraction if `PigeonSync` needs a shared token cache across coordinators.

This is the lowest-priority finding; the current seam is acceptable for MVP. Worth flagging only because Plan C otherwise consistently uses protocol-injection for every other replaceable behavior.

**Recommendation:** Leave as-is for MVP. If `PigeonSync` (Plan E) needs to share the access-token cache across multiple components, revisit and extract a `protocol AccessTokenCache`. Otherwise no change required in Plan C.

---

## Praise

- **Spec §6 fidelity.** The authorize URL in `AuthCoordinator.buildAuthorizeURL` (`AuthCoordinator.swift:112-124`) is a near-perfect transcription of spec §6 step 3: client_id, redirect_uri, response_type=code, scope (space-joined), state, code_challenge, code_challenge_method=S256, access_type=offline, prompt=consent. The `PKCE.challengeMethod` constant is pinned to S256 and used by both the URL builder and the test. No drift between spec and code.
- **Security non-negotiables held.** Refresh tokens go through `TokenStore.saveRefreshToken` only — there is no code path in any of the 12 source files that writes a refresh token to a file, `UserDefaults`, or a log. Access tokens live in `AuthCoordinator.accessTokenCache` only and are dropped on process exit by construction (no persistence layer). PKCE is mandatory: the only entry to a token exchange is `TokenEndpoint.exchangeCode(_:codeVerifier:)`, which takes a non-optional verifier. No test or production code path even simulates skipping PKCE.
- **Protocol-injection discipline.** Every external boundary is a `Sendable` protocol with a real impl and a fake: `HTTPClient` → `URLSessionHTTPClient` + `FakeHTTPClient`; `TokenStore` → `KeychainTokenStore` + `InMemoryTokenStore`; `BrowserAuthSession` → `ASWebAuthenticationBrowserSession` + `FakeBrowserAuthSession`. The `AuthCoordinator` initialiser takes all three as `any <Protocol>` — clean DI, no global state, no defaulted singletons. This is exactly the shape spec §11 prescribes.
- **`now` injection in `TokenEndpoint` and `AuthCoordinator`.** Expiry computation goes through an injected `@Sendable () -> Date` rather than `Date()` directly. `TokenEndpointTests.test_exchangeCode_postsExpectedFormAndParsesTokens` and the `_seedFreshAccessToken`-based tests can therefore assert exact `expiresAt` values against fixed epochs, removing all wall-clock flakiness.
- **`OAuthTokens.isExpired(now:)` safety window.** The 30-second safety window (`OAuthTokens.swift:16-19`) is a well-documented choice and the test (`OAuthTokensTests.test_oauthTokens_isExpired_returnsTrueWithinSafetyWindow`) exercises both sides of the boundary. Prevents the classic "token expires mid-request" race.
- **Form encoding is conservative.** `URLSessionHTTPClient.encodeForm` (`HTTPClient.swift:62-73`) removes `+&=` from `urlQueryAllowed` and sorts keys before joining. The sort makes `FakeHTTPClient` recordings stable and the encoding correctly handles any verifier/code/refresh-token that happens to contain a `+` or `&` (both common in base64 strings). The implementation is small enough to verify by eye.
- **Mid-task fix `7a8f747` was clean.** The original happy-path test relied on a `100ms sleep` to snatch the OAuth state out of the captured `authorizeURL` — flagged in the plan's self-review as a known fragility. The follow-up commit eliminated the sleep by adding `FakeBrowserAuthSession.nextResultProvider`, a closure that receives the authorize URL and returns the callback, letting the fake echo the real state back deterministically. This is exactly the "deterministic seam" escape hatch the plan listed as a fallback — and the engineer reached for it instead of papering over the flake with a longer sleep.
- **Test inventory matches plan §1865.** 38 tests across 8 test files. Every protocol with a fake has at least one fake-driven happy-path test plus error-path tests (`tokenExchangeFailed` 400, `profileFetchFailed` 401, `stateMismatch`, `userCancelled`, `missingCodeInCallback`, refresh-fail → `.refreshFailed`). The fakes themselves are minimal and use `lock.withLock` correctly.
