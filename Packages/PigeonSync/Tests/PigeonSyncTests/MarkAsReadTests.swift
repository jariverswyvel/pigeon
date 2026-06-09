import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class MarkAsReadTests: XCTestCase {
    private func setup() async throws -> (TestStorage, FakeGmailHTTPClient, FakeAccessTokenProvider, AccountID, ThreadID) {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com")
        let threadId = ThreadID("acc-1:thr-1")

        try await storage.labels.upsert([
            Label(id: LabelID("acc-1:INBOX"), accountId: accountId, gmailLabelId: "INBOX", name: "Inbox", type: .system),
            Label(id: LabelID("acc-1:UNREAD"), accountId: accountId, gmailLabelId: "UNREAD", name: "Unread", type: .system)
        ])
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: nil, snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 2, isUnread: true
        )])
        try await storage.messages.upsert([
            Message(id: MessageID("acc-1:msg-1"), accountId: accountId, threadId: threadId,
                    gmailMessageId: "msg-1", fromAddress: nil, fromName: nil,
                    toAddresses: [], ccAddresses: [], subject: nil, snippet: nil,
                    bodyText: nil, bodyHtml: nil, receivedAt: Date(timeIntervalSince1970: 1),
                    isRead: false, isStarred: false, rawSize: nil),
            Message(id: MessageID("acc-1:msg-2"), accountId: accountId, threadId: threadId,
                    gmailMessageId: "msg-2", fromAddress: nil, fromName: nil,
                    toAddresses: [], ccAddresses: [], subject: nil, snippet: nil,
                    bodyText: nil, bodyHtml: nil, receivedAt: Date(timeIntervalSince1970: 2),
                    isRead: false, isStarred: false, rawSize: nil),
            Message(id: MessageID("acc-1:msg-3"), accountId: accountId, threadId: threadId,
                    gmailMessageId: "msg-3", fromAddress: nil, fromName: nil,
                    toAddresses: [], ccAddresses: [], subject: nil, snippet: nil,
                    bodyText: nil, bodyHtml: nil, receivedAt: Date(timeIntervalSince1970: 3),
                    isRead: true, isStarred: false, rawSize: nil)
        ])

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "u@gmail.com")
        return (storage, http, tokens, accountId, threadId)
    }

    func test_run_modifiesOnlyUnreadMessagesAndSetsIsRead() async throws {
        let (storage, http, tokens, _, threadId) = try await setup()
        http.enqueue(json: #"{"id": "msg-1"}"#)
        http.enqueue(json: #"{"id": "msg-2"}"#)

        let gmail = GmailClient(http: http)
        try await MarkAsRead.run(
            threadId: threadId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            messages: storage.messages
        )

        let m1 = try await storage.messages.get(id: MessageID("acc-1:msg-1"))
        let m2 = try await storage.messages.get(id: MessageID("acc-1:msg-2"))
        let m3 = try await storage.messages.get(id: MessageID("acc-1:msg-3"))
        XCTAssertEqual(m1?.isRead, true)
        XCTAssertEqual(m2?.isRead, true)
        XCTAssertEqual(m3?.isRead, true)

        XCTAssertEqual(http.requests.count, 2)
    }

    func test_run_isNoOpWhenAllMessagesAlreadyRead() async throws {
        let (storage, _, tokens, _, threadId) = try await setup()
        try await storage.messages.setRead(messageId: MessageID("acc-1:msg-1"), isRead: true)
        try await storage.messages.setRead(messageId: MessageID("acc-1:msg-2"), isRead: true)

        let http = FakeGmailHTTPClient()
        let gmail = GmailClient(http: http)
        try await MarkAsRead.run(
            threadId: threadId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            messages: storage.messages
        )

        XCTAssertEqual(http.requests.count, 0)
    }

    func test_run_throwsMarkAsReadFailedOnApiError() async throws {
        let (storage, http, tokens, _, threadId) = try await setup()
        http.enqueue(json: "{}", status: 500)

        let gmail = GmailClient(http: http)
        do {
            try await MarkAsRead.run(
                threadId: threadId,
                accountEmail: "u@gmail.com",
                tokens: tokens,
                gmail: gmail,
                messages: storage.messages
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .markAsReadFailed = error else { return XCTFail("expected .markAsReadFailed, got \(error)") }
        }
    }
}
