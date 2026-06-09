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
