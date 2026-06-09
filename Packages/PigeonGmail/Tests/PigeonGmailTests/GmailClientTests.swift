import XCTest
@testable import PigeonGmail

final class GmailClientTests: XCTestCase {
    func test_init_exposesAllEndpoints() {
        let http = FakeGmailHTTPClient()
        let client = GmailClient(http: http)
        // Smoke test: each endpoint accessor is reachable.
        _ = client.labels
        _ = client.messagesList
        _ = client.messagesGet
        _ = client.messagesModify
        _ = client.messagesSend
        _ = client.historyList
        _ = client.attachmentsGet
        XCTAssertTrue(true)
    }

    func test_facade_dispatchesThroughGivenHTTPClient() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"labels": []}"#)
        let client = GmailClient(http: http)

        _ = try await client.labels.list(accessToken: "t", accountId: .init("acc-1"))

        XCTAssertEqual(http.requests.count, 1)
    }
}
