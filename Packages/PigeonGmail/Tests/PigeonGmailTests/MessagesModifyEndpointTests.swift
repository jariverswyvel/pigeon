import XCTest
@testable import PigeonGmail

final class MessagesModifyEndpointTests: XCTestCase {
    func test_modify_postsExpectedBody() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"id": "msg-1", "threadId": "thr-1", "labelIds": ["INBOX"]}"#)
        let endpoint = MessagesModifyEndpoint(http: http)

        try await endpoint.modify(
            accessToken: "t",
            gmailMessageId: "msg-1",
            addLabelIds: ["STARRED"],
            removeLabelIds: ["UNREAD"]
        )

        guard case .post(let url, _, let body) = http.requests.first else {
            return XCTFail("expected POST")
        }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/msg-1/modify")!)

        struct Body: Decodable {
            let addLabelIds: [String]?
            let removeLabelIds: [String]?
        }
        let parsedBody = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertEqual(parsedBody.addLabelIds, ["STARRED"])
        XCTAssertEqual(parsedBody.removeLabelIds, ["UNREAD"])
    }

    func test_modify_omitsEmptyArrays() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"id": "msg-1"}"#)
        let endpoint = MessagesModifyEndpoint(http: http)

        try await endpoint.modify(
            accessToken: "t",
            gmailMessageId: "msg-1",
            addLabelIds: [],
            removeLabelIds: ["UNREAD"]
        )

        guard case .post(_, _, let body) = http.requests.first else { return XCTFail() }
        struct Body: Decodable {
            let addLabelIds: [String]?
            let removeLabelIds: [String]?
        }
        let parsedBody = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertNil(parsedBody.addLabelIds)
        XCTAssertEqual(parsedBody.removeLabelIds, ["UNREAD"])
    }

    func test_modify_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: "{}", status: 401)
        let endpoint = MessagesModifyEndpoint(http: http)
        do {
            try await endpoint.modify(accessToken: "x", gmailMessageId: "msg-1", addLabelIds: [], removeLabelIds: ["UNREAD"])
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
