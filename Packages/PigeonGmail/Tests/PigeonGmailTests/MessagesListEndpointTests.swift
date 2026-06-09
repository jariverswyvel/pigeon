import XCTest
@testable import PigeonGmail

final class MessagesListEndpointTests: XCTestCase {
    func test_list_returnsReferencesAndPageToken() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "messages": [
                {"id": "msg-1", "threadId": "thr-1"},
                {"id": "msg-2", "threadId": "thr-2"}
              ],
              "nextPageToken": "ptoken-xyz",
              "resultSizeEstimate": 2
            }
            """)
        let endpoint = MessagesListEndpoint(http: http)

        let page = try await endpoint.list(
            accessToken: "ya29.x",
            query: "in:inbox",
            pageToken: nil,
            maxResults: 100
        )

        XCTAssertEqual(page.references.map(\.id), ["msg-1", "msg-2"])
        XCTAssertEqual(page.references.map(\.threadId), ["thr-1", "thr-2"])
        XCTAssertEqual(page.nextPageToken, "ptoken-xyz")
    }

    func test_list_buildsURLWithQueryAndMaxResults() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"messages": [], "resultSizeEstimate": 0}"#)
        let endpoint = MessagesListEndpoint(http: http)
        _ = try await endpoint.list(
            accessToken: "t",
            query: "in:inbox",
            pageToken: nil,
            maxResults: 50
        )

        guard case .get(let url, _) = http.requests.first else {
            return XCTFail("expected GET")
        }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(components.path, "/gmail/v1/users/me/messages")
        let items = components.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "q" })?.value, "in:inbox")
        XCTAssertEqual(items.first(where: { $0.name == "maxResults" })?.value, "50")
        XCTAssertNil(items.first(where: { $0.name == "pageToken" }))
    }

    func test_list_includesPageTokenWhenProvided() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"messages": []}"#)
        let endpoint = MessagesListEndpoint(http: http)
        _ = try await endpoint.list(
            accessToken: "t",
            query: "in:inbox",
            pageToken: "ptoken-abc",
            maxResults: 100
        )

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "pageToken" })?.value, "ptoken-abc")
    }

    func test_list_emptyResponse_returnsEmptyReferences() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"resultSizeEstimate": 0}"#)
        let endpoint = MessagesListEndpoint(http: http)

        let page = try await endpoint.list(accessToken: "t", query: "in:inbox", pageToken: nil, maxResults: 100)

        XCTAssertEqual(page.references, [])
        XCTAssertNil(page.nextPageToken)
    }

    func test_list_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: "{}", status: 401)
        let endpoint = MessagesListEndpoint(http: http)
        do {
            _ = try await endpoint.list(accessToken: "x", query: "in:inbox", pageToken: nil, maxResults: 100)
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
