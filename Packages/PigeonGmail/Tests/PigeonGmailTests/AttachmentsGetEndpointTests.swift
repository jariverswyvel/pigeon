import XCTest
@testable import PigeonGmail

final class AttachmentsGetEndpointTests: XCTestCase {
    func test_get_returnsDecodedBytes() async throws {
        // "Hello PDF" base64url = "SGVsbG8gUERG"
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"size": 9, "data": "SGVsbG8gUERG"}"#)
        let endpoint = AttachmentsGetEndpoint(http: http)

        let data = try await endpoint.get(
            accessToken: "t",
            gmailMessageId: "msg-1",
            gmailAttachmentId: "att-xyz"
        )

        XCTAssertEqual(String(data: data, encoding: .utf8), "Hello PDF")
    }

    func test_get_buildsCorrectURL() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"size": 0, "data": ""}"#)
        let endpoint = AttachmentsGetEndpoint(http: http)
        _ = try await endpoint.get(accessToken: "t", gmailMessageId: "msg-1", gmailAttachmentId: "att-x")

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/msg-1/attachments/att-x")!)
    }

    func test_get_throwsParseFailedOnMissingData() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"size": 0}"#)
        let endpoint = AttachmentsGetEndpoint(http: http)

        do {
            _ = try await endpoint.get(accessToken: "t", gmailMessageId: "msg-1", gmailAttachmentId: "att-x")
            XCTFail()
        } catch let error as GmailError {
            guard case .parseFailed = error else { return XCTFail() }
        }
    }

    func test_get_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: "{}", status: 401)
        let endpoint = AttachmentsGetEndpoint(http: http)
        do {
            _ = try await endpoint.get(accessToken: "x", gmailMessageId: "msg-1", gmailAttachmentId: "att-x")
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
