import XCTest
import PigeonCore
@testable import PigeonGmail

final class MessagesGetEndpointTests: XCTestCase {
    private func sampleResponse(
        id: String = "msg-1",
        threadId: String = "thr-1",
        internalDate: String = "1700000000000"
    ) -> String {
        // text/plain body "Hello" = "SGVsbG8"
        return """
        {
          "id": "\(id)",
          "threadId": "\(threadId)",
          "labelIds": ["INBOX", "UNREAD"],
          "snippet": "Hello…",
          "historyId": "777",
          "internalDate": "\(internalDate)",
          "sizeEstimate": 1234,
          "payload": {
            "mimeType": "text/plain",
            "headers": [
              {"name": "From", "value": "Sender <s@example.com>"},
              {"name": "To", "value": "me@gmail.com"},
              {"name": "Subject", "value": "Greetings"}
            ],
            "body": {"size": 5, "data": "SGVsbG8"}
          }
        }
        """
    }

    func test_get_returnsDomainMessage() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: sampleResponse())
        let endpoint = MessagesGetEndpoint(http: http)

        let result = try await endpoint.get(
            accessToken: "t",
            accountId: AccountID("acc-1"),
            gmailMessageId: "msg-1"
        )

        XCTAssertEqual(result.message.id, MessageID("acc-1:msg-1"))
        XCTAssertEqual(result.message.accountId, AccountID("acc-1"))
        XCTAssertEqual(result.message.threadId, ThreadID("acc-1:thr-1"))
        XCTAssertEqual(result.message.gmailMessageId, "msg-1")
        XCTAssertEqual(result.message.subject, "Greetings")
        XCTAssertEqual(result.message.fromAddress, "s@example.com")
        XCTAssertEqual(result.message.fromName, "Sender")
        XCTAssertEqual(result.message.toAddresses, ["me@gmail.com"])
        XCTAssertEqual(result.message.bodyText, "Hello")
        XCTAssertEqual(result.message.snippet, "Hello…")
        XCTAssertEqual(result.message.rawSize, 1234)
        // internalDate "1700000000000" ms → 1_700_000_000 s
        XCTAssertEqual(result.message.receivedAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(result.attachments, [])
    }

    func test_get_setsIsReadFromLabels() async throws {
        // labelIds without UNREAD means message has been read.
        let json = """
        {
          "id": "msg-1",
          "threadId": "thr-1",
          "labelIds": ["INBOX"],
          "internalDate": "1700000000000",
          "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
        }
        """
        let http = FakeGmailHTTPClient()
        http.enqueue(json: json)
        let endpoint = MessagesGetEndpoint(http: http)
        let result = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")

        XCTAssertEqual(result.message.isRead, true)
    }

    func test_get_setsIsStarredFromLabels() async throws {
        let json = """
        {
          "id": "msg-1",
          "threadId": "thr-1",
          "labelIds": ["INBOX", "STARRED"],
          "internalDate": "1700000000000",
          "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
        }
        """
        let http = FakeGmailHTTPClient()
        http.enqueue(json: json)
        let endpoint = MessagesGetEndpoint(http: http)
        let result = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")
        XCTAssertEqual(result.message.isStarred, true)
    }

    func test_get_buildsURLWithFormatFull() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: sampleResponse())
        let endpoint = MessagesGetEndpoint(http: http)
        _ = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-9")

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(components.path, "/gmail/v1/users/me/messages/msg-9")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "format" })?.value, "full")
    }

    func test_get_returnsAttachmentsAsDomainEntities() async throws {
        let json = """
        {
          "id": "msg-1",
          "threadId": "thr-1",
          "labelIds": ["INBOX"],
          "internalDate": "1700000000000",
          "payload": {
            "mimeType": "multipart/mixed",
            "headers": [
              {"name": "Subject", "value": "With attachment"}
            ],
            "body": {"size": 0},
            "parts": [
              {"mimeType": "text/plain", "headers": [], "body": {"size": 2, "data": "SGk"}},
              {
                "mimeType": "application/pdf",
                "filename": "report.pdf",
                "headers": [],
                "body": {"size": 1024, "attachmentId": "att-xyz"}
              }
            ]
          }
        }
        """
        let http = FakeGmailHTTPClient()
        http.enqueue(json: json)
        let endpoint = MessagesGetEndpoint(http: http)
        let result = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")

        XCTAssertEqual(result.attachments.count, 1)
        let a = result.attachments[0]
        XCTAssertEqual(a.id, AttachmentID("acc-1:msg-1:att-xyz"))
        XCTAssertEqual(a.messageId, MessageID("acc-1:msg-1"))
        XCTAssertEqual(a.gmailAttachmentId, "att-xyz")
        XCTAssertEqual(a.filename, "report.pdf")
        XCTAssertEqual(a.mimeType, "application/pdf")
        XCTAssertEqual(a.sizeBytes, 1024)
        XCTAssertNil(a.localPath)
    }

    func test_get_throwsParseFailedOnMissingPayload() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"id": "msg-1", "threadId": "thr-1"}"#)
        let endpoint = MessagesGetEndpoint(http: http)

        do {
            _ = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")
            XCTFail()
        } catch let error as GmailError {
            guard case .parseFailed = error else { return XCTFail("got \(error)") }
        }
    }

    func test_get_throwsParseFailedOnMissingInternalDate() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
            }
            """)
        let endpoint = MessagesGetEndpoint(http: http)
        do {
            _ = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")
            XCTFail()
        } catch let error as GmailError {
            guard case .parseFailed = error else { return XCTFail("got \(error)") }
        }
    }
}
