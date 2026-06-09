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
        http.enqueue(json: #"{"error": {"code": 401, "message": "Invalid Credentials"}}"#, status: 401)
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
