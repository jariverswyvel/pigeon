import XCTest
@testable import PigeonGmail

final class HistoryListEndpointTests: XCTestCase {
    func test_list_parsesMessagesAdded() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "1000",
                  "messages": [{"id": "msg-1", "threadId": "thr-1"}],
                  "messagesAdded": [
                    {"message": {"id": "msg-1", "threadId": "thr-1", "labelIds": ["INBOX"]}}
                  ]
                }
              ],
              "historyId": "1001"
            }
            """)
        let endpoint = HistoryListEndpoint(http: http)

        let page = try await endpoint.list(accessToken: "t", startHistoryId: "999", pageToken: nil)

        XCTAssertEqual(page.historyId, "1001")
        XCTAssertEqual(page.deltas.count, 1)
        guard case .messageAdded(let id, let threadId, let labelIds) = page.deltas[0] else {
            return XCTFail("expected .messageAdded, got \(page.deltas[0])")
        }
        XCTAssertEqual(id, "msg-1")
        XCTAssertEqual(threadId, "thr-1")
        XCTAssertEqual(labelIds, ["INBOX"])
    }

    func test_list_parsesMessagesDeleted() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "1000",
                  "messagesDeleted": [
                    {"message": {"id": "msg-deleted", "threadId": "thr-x"}}
                  ]
                }
              ],
              "historyId": "1001"
            }
            """)
        let endpoint = HistoryListEndpoint(http: http)
        let page = try await endpoint.list(accessToken: "t", startHistoryId: "999", pageToken: nil)

        XCTAssertEqual(page.deltas.count, 1)
        guard case .messageDeleted(let id) = page.deltas[0] else { return XCTFail() }
        XCTAssertEqual(id, "msg-deleted")
    }

    func test_list_parsesLabelsAddedAndRemoved() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "1000",
                  "labelsAdded": [
                    {"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["STARRED"]}
                  ],
                  "labelsRemoved": [
                    {"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["UNREAD"]}
                  ]
                }
              ],
              "historyId": "1001"
            }
            """)
        let endpoint = HistoryListEndpoint(http: http)
        let page = try await endpoint.list(accessToken: "t", startHistoryId: "999", pageToken: nil)

        XCTAssertEqual(page.deltas.count, 2)
        guard case .labelsAdded(let addedId, let added) = page.deltas[0] else { return XCTFail() }
        XCTAssertEqual(addedId, "msg-1")
        XCTAssertEqual(added, ["STARRED"])

        guard case .labelsRemoved(let removedId, let removed) = page.deltas[1] else { return XCTFail() }
        XCTAssertEqual(removedId, "msg-1")
        XCTAssertEqual(removed, ["UNREAD"])
    }

    func test_list_404_throwsHistoryExpired() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"error": {"code": 404, "message": "Requested entity was not found."}}"#, status: 404)
        let endpoint = HistoryListEndpoint(http: http)

        do {
            _ = try await endpoint.list(accessToken: "t", startHistoryId: "old", pageToken: nil)
            XCTFail("expected throw")
        } catch let error as GmailError {
            guard case .historyExpired = error else { return XCTFail("expected .historyExpired, got \(error)") }
        }
    }

    func test_list_includesStartHistoryIdInURL() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"historyId": "1"}"#)
        let endpoint = HistoryListEndpoint(http: http)
        _ = try await endpoint.list(accessToken: "t", startHistoryId: "12345", pageToken: nil)

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "startHistoryId" })?.value, "12345")
    }
}
