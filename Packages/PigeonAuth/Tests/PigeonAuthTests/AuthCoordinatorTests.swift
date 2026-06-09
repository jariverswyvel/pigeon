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

        // Run addAccount on a background task so we can intercept the authorize URL mid-flight
        let task = Task { try await coordinator.addAccount() }

        // Wait for the browser to be invoked.
        try await Task.sleep(nanoseconds: 500_000_000)  // 500ms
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
        http.enqueue(json: #"{"error": "invalid_grant"}"#, status: 400)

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
