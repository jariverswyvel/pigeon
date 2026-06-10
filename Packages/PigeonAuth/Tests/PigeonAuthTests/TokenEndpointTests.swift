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
        XCTAssertEqual(body["redirect_uri"], "com.verswyvel.Pigeon:/oauth-callback")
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
