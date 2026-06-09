import XCTest
import PigeonCore
@testable import PigeonGmail

final class LabelsEndpointTests: XCTestCase {
    func test_list_parsesSystemAndUserLabels() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "labels": [
                {"id": "INBOX", "name": "INBOX", "type": "system"},
                {"id": "STARRED", "name": "STARRED", "type": "system"},
                {"id": "Label_123", "name": "Travel", "type": "user"}
              ]
            }
            """)
        let endpoint = LabelsEndpoint(http: http)

        let labels = try await endpoint.list(accessToken: "ya29.x", accountId: AccountID("acc-1"))

        XCTAssertEqual(labels.count, 3)
        XCTAssertEqual(labels[0].id, LabelID("acc-1:INBOX"))
        XCTAssertEqual(labels[0].gmailLabelId, "INBOX")
        XCTAssertEqual(labels[0].type, .system)
        XCTAssertEqual(labels[2].id, LabelID("acc-1:Label_123"))
        XCTAssertEqual(labels[2].name, "Travel")
        XCTAssertEqual(labels[2].type, .user)
    }

    func test_list_buildsCorrectURLAndAuth() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"labels": []}"#)
        let endpoint = LabelsEndpoint(http: http)
        _ = try await endpoint.list(accessToken: "ya29.test", accountId: AccountID("acc-1"))

        guard case .get(let url, let token) = http.requests.first else {
            return XCTFail("expected GET")
        }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/labels")!)
        XCTAssertEqual(token, "ya29.test")
    }

    func test_list_throwsUnauthorizedOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"error": {"code": 401}}"#, status: 401)
        let endpoint = LabelsEndpoint(http: http)

        do {
            _ = try await endpoint.list(accessToken: "bad", accountId: AccountID("acc-1"))
            XCTFail("expected throw")
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail("expected .unauthorized, got \(error)") }
        }
    }

    func test_list_throwsHttpErrorOnOther4xx() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"error": {"code": 403}}"#, status: 403)
        let endpoint = LabelsEndpoint(http: http)

        do {
            _ = try await endpoint.list(accessToken: "x", accountId: AccountID("acc-1"))
            XCTFail("expected throw")
        } catch let error as GmailError {
            guard case .httpError(let status, _) = error else { return XCTFail("expected .httpError, got \(error)") }
            XCTAssertEqual(status, 403)
        }
    }
}
