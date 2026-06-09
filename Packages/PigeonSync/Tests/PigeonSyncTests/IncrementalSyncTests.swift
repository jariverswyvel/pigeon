import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class IncrementalSyncTests: XCTestCase {
    private func setup(currentHistoryId: String = "100") async throws -> (TestStorage, FakeGmailHTTPClient, FakeAccessTokenProvider, AccountID) {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: currentHistoryId)
        try await storage.syncState.upsert(SyncState(
            accountId: accountId,
            lastHistoryId: currentHistoryId,
            lastSyncAt: nil,
            lastSyncStatus: .success,
            lastSyncError: nil
        ))
        try await storage.labels.upsert([Label(
            id: LabelID("acc-1:INBOX"),
            accountId: accountId,
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )])
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "u@gmail.com")
        return (storage, http, tokens, accountId)
    }

    func test_run_appliesMessagesAdded() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "101",
                  "messagesAdded": [
                    {"message": {"id": "msg-new", "threadId": "thr-new", "labelIds": ["INBOX"]}}
                  ]
                }
              ],
              "historyId": "200"
            }
            """)
        http.enqueue(json: """
            {
              "id": "msg-new", "threadId": "thr-new",
              "labelIds": ["INBOX", "UNREAD"],
              "snippet": "New", "internalDate": "1700000200000",
              "payload": {"mimeType": "text/plain", "headers": [{"name": "Subject", "value": "New mail"}], "body": {"size": 0}}
            }
            """)

        let gmail = GmailClient(http: http)
        let result = try await IncrementalSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        XCTAssertEqual(result.newMessageIds.count, 1)
        XCTAssertEqual(result.newMessageIds.first, MessageID("acc-1:msg-new"))

        let fetched = try await storage.messages.get(id: MessageID("acc-1:msg-new"))
        XCTAssertEqual(fetched?.subject, "New mail")

        let state = try await storage.syncState.get(accountId: accountId)
        XCTAssertEqual(state?.lastHistoryId, "200")
    }

    func test_run_appliesMessagesDeleted() async throws {
        let (storage, http, tokens, accountId) = try await setup()

        let threadId = ThreadID("acc-1:thr-1")
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "Old", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        try await storage.messages.upsert([Message(
            id: MessageID("acc-1:msg-toDelete"),
            accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-toDelete",
            fromAddress: nil, fromName: nil, toAddresses: [], ccAddresses: [],
            subject: "Old", snippet: nil, bodyText: nil, bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: nil
        )])

        http.enqueue(json: """
            {
              "history": [
                {"id": "101", "messagesDeleted": [{"message": {"id": "msg-toDelete", "threadId": "thr-1"}}]}
              ],
              "historyId": "201"
            }
            """)

        let gmail = GmailClient(http: http)
        _ = try await IncrementalSync.run(
            accountId: accountId, accountEmail: "u@gmail.com",
            tokens: tokens, gmail: gmail,
            labels: storage.labels, threads: storage.threads, messages: storage.messages,
            attachments: storage.attachments, syncState: storage.syncState
        )

        let fetched = try await storage.messages.get(id: MessageID("acc-1:msg-toDelete"))
        XCTAssertNil(fetched)
    }

    func test_run_appliesLabelsAddedAndRemoved() async throws {
        let (storage, http, tokens, accountId) = try await setup()

        try await storage.labels.upsert([Label(
            id: LabelID("acc-1:STARRED"), accountId: accountId,
            gmailLabelId: "STARRED", name: "Starred", type: .system
        )])
        let threadId = ThreadID("acc-1:thr-1")
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "x", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        let messageId = MessageID("acc-1:msg-1")
        try await storage.messages.upsert([Message(
            id: messageId, accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-1",
            fromAddress: nil, fromName: nil, toAddresses: [], ccAddresses: [],
            subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: nil
        )])
        try await storage.messages.addLabels(messageId: messageId, labelIds: [LabelID("acc-1:INBOX")])

        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "101",
                  "labelsAdded": [{"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["STARRED"]}],
                  "labelsRemoved": [{"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["INBOX"]}]
                }
              ],
              "historyId": "300"
            }
            """)

        let gmail = GmailClient(http: http)
        _ = try await IncrementalSync.run(
            accountId: accountId, accountEmail: "u@gmail.com",
            tokens: tokens, gmail: gmail,
            labels: storage.labels, threads: storage.threads, messages: storage.messages,
            attachments: storage.attachments, syncState: storage.syncState
        )

        let inboxThreads = try await storage.threads.list(accountId: accountId, labelId: LabelID("acc-1:INBOX"), limit: 10)
        let starredThreads = try await storage.threads.list(accountId: accountId, labelId: LabelID("acc-1:STARRED"), limit: 10)
        XCTAssertEqual(inboxThreads.count, 0)
        XCTAssertEqual(starredThreads.count, 1)
    }

    func test_run_returnsEmptyResultWhenNoHistory() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"historyId": "100"}"#)

        let gmail = GmailClient(http: http)
        let result = try await IncrementalSync.run(
            accountId: accountId, accountEmail: "u@gmail.com",
            tokens: tokens, gmail: gmail,
            labels: storage.labels, threads: storage.threads, messages: storage.messages,
            attachments: storage.attachments, syncState: storage.syncState
        )

        XCTAssertEqual(result.newMessageIds, [])
    }

    func test_run_translatesGmailHistoryExpiredToSyncHistoryExpired() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: "{}", status: 404)

        let gmail = GmailClient(http: http)
        do {
            _ = try await IncrementalSync.run(
                accountId: accountId, accountEmail: "u@gmail.com",
                tokens: tokens, gmail: gmail,
                labels: storage.labels, threads: storage.threads, messages: storage.messages,
                attachments: storage.attachments, syncState: storage.syncState
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .historyExpired(let id) = error else { return XCTFail("expected .historyExpired, got \(error)") }
            XCTAssertEqual(id, accountId)
        }
    }
}
