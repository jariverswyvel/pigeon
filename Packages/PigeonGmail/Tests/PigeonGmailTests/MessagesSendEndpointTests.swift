import XCTest
@testable import PigeonGmail

final class MessagesSendEndpointTests: XCTestCase {
    func test_send_postsBase64UrlEncodedRaw() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"id": "msg-sent-1", "threadId": "thr-9", "labelIds": ["SENT"]}"#)
        let endpoint = MessagesSendEndpoint(http: http)

        let mime = "From: me@x\r\nTo: you@x\r\n\r\nHi"
        let result = try await endpoint.send(
            accessToken: "t",
            rawMime: mime,
            threadId: "thr-9"
        )

        XCTAssertEqual(result.id, "msg-sent-1")
        XCTAssertEqual(result.threadId, "thr-9")
        XCTAssertEqual(result.labelIds, ["SENT"])

        guard case .post(let url, _, let body) = http.requests.first else {
            return XCTFail("expected POST")
        }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/send")!)

        struct Body: Decodable {
            let raw: String
            let threadId: String?
        }
        let parsed = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertEqual(parsed.threadId, "thr-9")
        XCTAssertEqual(parsed.raw, MIMEBuilder.encodeBase64URL(mime))
    }

    func test_send_omitsThreadIdWhenNil() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"id": "msg-1", "threadId": "thr-1", "labelIds": ["SENT"]}"#)
        let endpoint = MessagesSendEndpoint(http: http)

        _ = try await endpoint.send(accessToken: "t", rawMime: "x", threadId: nil)

        guard case .post(_, _, let body) = http.requests.first else { return XCTFail() }
        struct Body: Decodable {
            let raw: String
            let threadId: String?
        }
        let parsed = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertNil(parsed.threadId)
    }

    func test_send_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: "{}", status: 401)
        let endpoint = MessagesSendEndpoint(http: http)
        do {
            _ = try await endpoint.send(accessToken: "x", rawMime: "x", threadId: nil)
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
