import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class InitialSyncTests: XCTestCase {
    private func setup() async throws -> (TestStorage, FakeGmailHTTPClient, FakeAccessTokenProvider, AccountID) {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "u@gmail.com")
        return (storage, http, tokens, accountId)
    }

    func test_run_fetchesLabelsAndInsertsThem() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: """
            {"labels": [
              {"id": "INBOX", "name": "Inbox", "type": "system"},
              {"id": "STARRED", "name": "Starred", "type": "system"}
            ]}
            """)
        http.enqueue(json: #"{"messages": [], "resultSizeEstimate": 0}"#)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            seedHistoryId: "100",
            tokens: tokens,
            gmail: gmail,
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        let labels = try await storage.labels.all(accountId: accountId)
        XCTAssertEqual(labels.count, 2)
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "INBOX" }))
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "STARRED" }))
    }

    func test_run_fetchesMessagesAndUpsertsThreadsAndMessages() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": [{"id": "INBOX", "name": "Inbox", "type": "system"}]}"#)
        http.enqueue(json: """
            {"messages": [
              {"id": "msg-1", "threadId": "thr-1"},
              {"id": "msg-2", "threadId": "thr-2"}
            ], "resultSizeEstimate": 2}
            """)
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "labelIds": ["INBOX", "UNREAD"],
              "snippet": "Hello",
              "internalDate": "1700000000000",
              "payload": {
                "mimeType": "text/plain",
                "headers": [
                  {"name": "From", "value": "Sender <s@example.com>"},
                  {"name": "Subject", "value": "Hi 1"}
                ],
                "body": {"size": 5, "data": "SGVsbG8"}
              }
            }
            """)
        http.enqueue(json: """
            {
              "id": "msg-2", "threadId": "thr-2",
              "labelIds": ["INBOX"],
              "snippet": "World",
              "internalDate": "1700000100000",
              "payload": {
                "mimeType": "text/plain",
                "headers": [{"name": "Subject", "value": "Hi 2"}],
                "body": {"size": 5, "data": "V29ybGQ"}
              }
            }
            """)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId, accountEmail: "u@gmail.com", seedHistoryId: "100",
            tokens: tokens, gmail: gmail,
            accounts: storage.accounts, labels: storage.labels, threads: storage.threads,
            messages: storage.messages, attachments: storage.attachments, syncState: storage.syncState
        )

        let m1 = try await storage.messages.get(id: MessageID("acc-1:msg-1"))
        let m2 = try await storage.messages.get(id: MessageID("acc-1:msg-2"))
        XCTAssertEqual(m1?.subject, "Hi 1")
        XCTAssertEqual(m1?.bodyText, "Hello")
        XCTAssertEqual(m1?.isRead, false)
        XCTAssertEqual(m2?.subject, "Hi 2")
        XCTAssertEqual(m2?.isRead, true)

        let t1 = try await storage.threads.get(id: ThreadID("acc-1:thr-1"))
        XCTAssertNotNil(t1)
        XCTAssertEqual(t1?.gmailThreadId, "thr-1")
    }

    func test_run_attachesMessagesToLabelsViaJunction() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": [{"id": "INBOX", "name": "Inbox", "type": "system"}]}"#)
        http.enqueue(json: #"{"messages": [{"id": "msg-1", "threadId": "thr-1"}]}"#)
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "labelIds": ["INBOX"],
              "internalDate": "1700000000000",
              "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
            }
            """)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId, accountEmail: "u@gmail.com", seedHistoryId: "100",
            tokens: tokens, gmail: gmail,
            accounts: storage.accounts, labels: storage.labels, threads: storage.threads,
            messages: storage.messages, attachments: storage.attachments, syncState: storage.syncState
        )

        let listed = try await storage.threads.list(
            accountId: accountId, labelId: LabelID("acc-1:INBOX"), limit: 10
        )
        XCTAssertEqual(listed.count, 1)
        XCTAssertEqual(listed.first?.gmailThreadId, "thr-1")
    }

    func test_run_handlesMultiplePagesInMessagesList() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": [{"id": "INBOX", "name": "Inbox", "type": "system"}]}"#)
        http.enqueue(json: """
            {"messages": [{"id": "msg-1", "threadId": "thr-1"}], "nextPageToken": "ptoken"}
            """)
        http.enqueue(json: """
            {"messages": [{"id": "msg-2", "threadId": "thr-2"}]}
            """)
        for (i, id) in ["msg-1", "msg-2"].enumerated() {
            http.enqueue(json: """
                {
                  "id": "\(id)", "threadId": "thr-\(i + 1)",
                  "labelIds": ["INBOX"],
                  "internalDate": "1700000000000",
                  "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
                }
                """)
        }

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId, accountEmail: "u@gmail.com", seedHistoryId: "100",
            tokens: tokens, gmail: gmail,
            accounts: storage.accounts, labels: storage.labels, threads: storage.threads,
            messages: storage.messages, attachments: storage.attachments, syncState: storage.syncState
        )

        let allMessages = try await storage.messages.list(threadId: ThreadID("acc-1:thr-1"))
        XCTAssertEqual(allMessages.count, 1)
        let m2 = try await storage.messages.get(id: MessageID("acc-1:msg-2"))
        XCTAssertNotNil(m2)
    }

    func test_run_storesSeedHistoryIdInSyncState() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": []}"#)
        http.enqueue(json: #"{"messages": []}"#)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId, accountEmail: "u@gmail.com", seedHistoryId: "12345",
            tokens: tokens, gmail: gmail,
            accounts: storage.accounts, labels: storage.labels, threads: storage.threads,
            messages: storage.messages, attachments: storage.attachments, syncState: storage.syncState
        )

        let state = try await storage.syncState.get(accountId: accountId)
        XCTAssertEqual(state?.lastHistoryId, "12345")
        XCTAssertEqual(state?.lastSyncStatus, .success)
    }

    func test_run_wrapsGmailErrorsAsApiError() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: "{}", status: 500)

        let gmail = GmailClient(http: http)
        do {
            try await InitialSync.run(
                accountId: accountId, accountEmail: "u@gmail.com", seedHistoryId: "100",
                tokens: tokens, gmail: gmail,
                accounts: storage.accounts, labels: storage.labels, threads: storage.threads,
                messages: storage.messages, attachments: storage.attachments, syncState: storage.syncState
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .apiError = error else { return XCTFail("expected .apiError, got \(error)") }
        }
    }
}
