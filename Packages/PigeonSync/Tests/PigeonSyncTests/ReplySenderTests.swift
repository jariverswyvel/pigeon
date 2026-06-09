import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class ReplySenderTests: XCTestCase {
    func test_send_buildsMIMEAndPostsAndUpserts() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "me@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "me@gmail.com")

        // messages.send response
        http.enqueue(json: """
            {
              "id": "msg-reply-1",
              "threadId": "thr-original",
              "labelIds": ["SENT"]
            }
            """)
        // messages.get for the sent message
        http.enqueue(json: """
            {
              "id": "msg-reply-1", "threadId": "thr-original",
              "labelIds": ["SENT"],
              "snippet": "Reply", "internalDate": "1700000300000",
              "payload": {
                "mimeType": "text/plain",
                "headers": [
                  {"name": "From", "value": "me@gmail.com"},
                  {"name": "To", "value": "other@gmail.com"},
                  {"name": "Subject", "value": "Re: Hi"}
                ],
                "body": {"size": 5, "data": "UmVwbHk"}
              }
            }
            """)

        let gmail = GmailClient(http: http)
        let result = try await ReplySender.send(
            accountId: accountId,
            accountEmail: "me@gmail.com",
            to: ["other@gmail.com"],
            cc: [],
            subject: "Re: Hi",
            body: "Reply",
            inReplyToMessageId: "<original@gmail.com>",
            references: ["<original@gmail.com>"],
            gmailThreadId: "thr-original",
            tokens: tokens,
            gmail: gmail,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments
        )

        XCTAssertEqual(result.messageId.rawValue, "acc-1:msg-reply-1")
        XCTAssertEqual(result.threadId.rawValue, "acc-1:thr-original")

        guard case .post(let url, _, let body) = http.requests.first else {
            return XCTFail("expected POST")
        }
        XCTAssertTrue(url.absoluteString.contains("/messages/send"))
        struct Body: Decodable {
            let raw: String
            let threadId: String?
        }
        let parsed = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertEqual(parsed.threadId, "thr-original")
        let decodedData = Data(base64Encoded: padBase64URL(parsed.raw))!
        let mime = String(data: decodedData, encoding: .utf8)!
        XCTAssertTrue(mime.contains("In-Reply-To: <original@gmail.com>"))
        XCTAssertTrue(mime.contains("References: <original@gmail.com>"))
        XCTAssertTrue(mime.contains("\r\n\r\nReply"))

        let stored = try await storage.messages.get(id: MessageID("acc-1:msg-reply-1"))
        XCTAssertEqual(stored?.bodyText, "Reply")
    }

    func test_send_throwsSendFailedOnApiError() async throws {
        let storage = try TestStorage()
        _ = try await storage.seedAccount(email: "me@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "me@gmail.com")
        http.enqueue(json: "{}", status: 500)

        let gmail = GmailClient(http: http)
        do {
            _ = try await ReplySender.send(
                accountId: AccountID("acc-1"),
                accountEmail: "me@gmail.com",
                to: ["x@y.com"], cc: [],
                subject: "Re: Hi", body: "body",
                inReplyToMessageId: "<m@x>", references: ["<m@x>"],
                gmailThreadId: "thr-x",
                tokens: tokens,
                gmail: gmail,
                threads: storage.threads,
                messages: storage.messages,
                attachments: storage.attachments
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .sendFailed = error else { return XCTFail("expected .sendFailed, got \(error)") }
        }
    }

    private func padBase64URL(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let r = t.count % 4
        if r > 0 { t.append(String(repeating: "=", count: 4 - r)) }
        return t
    }
}
