import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class AccountSyncCoordinatorTests: XCTestCase {
    private func makeCoordinator(_ storage: TestStorage, _ http: FakeGmailHTTPClient, _ tokens: FakeAccessTokenProvider, accountId: AccountID) -> AccountSyncCoordinator {
        AccountSyncCoordinator(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
    }

    func test_runInitialIfNeeded_runsWhenSyncStateAbsent() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")
        http.enqueue(json: #"{"labels": []}"#)
        http.enqueue(json: #"{"messages": []}"#)

        let coordinator = makeCoordinator(storage, http, tokens, accountId: accountId)
        try await coordinator.runInitialIfNeeded()

        let state = try await storage.syncState.get(accountId: accountId)
        XCTAssertEqual(state?.lastHistoryId, "100")
    }

    func test_runInitialIfNeeded_isNoOpWhenSyncStateExists() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "200",
            lastSyncAt: Date(), lastSyncStatus: .success, lastSyncError: nil
        ))

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let coordinator = makeCoordinator(storage, http, tokens, accountId: accountId)
        try await coordinator.runInitialIfNeeded()

        XCTAssertEqual(http.requests.count, 0)
    }

    func test_syncNow_runsIncrementalAndPostsNewMessageEvents() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "100",
            lastSyncAt: nil, lastSyncStatus: .success, lastSyncError: nil
        ))
        try await storage.labels.upsert([Label(
            id: LabelID("acc-1:INBOX"), accountId: accountId,
            gmailLabelId: "INBOX", name: "Inbox", type: .system
        )])

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        http.enqueue(json: """
            {
              "history": [
                {"id": "101", "messagesAdded": [{"message": {"id": "msg-1", "threadId": "thr-1", "labelIds": ["INBOX"]}}]}
              ],
              "historyId": "200"
            }
            """)
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "labelIds": ["INBOX"],
              "internalDate": "1700000000000",
              "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
            }
            """)

        let center = NotificationCenter()
        let received = await withCheckedContinuation { (continuation: CheckedContinuation<NewMessagesArrived?, Never>) in
            let observer = center.addObserver(
                forName: .pigeonNewMessagesArrived,
                object: nil,
                queue: nil
            ) { notification in
                let payload = notification.userInfo?[SyncEvents.payloadKey] as? NewMessagesArrived
                continuation.resume(returning: payload)
            }
            Task {
                let coordinator = AccountSyncCoordinator(
                    accountId: accountId,
                    accountEmail: "u@gmail.com",
                    tokens: tokens,
                    gmail: GmailClient(http: http),
                    accounts: storage.accounts,
                    labels: storage.labels,
                    threads: storage.threads,
                    messages: storage.messages,
                    attachments: storage.attachments,
                    syncState: storage.syncState,
                    notificationCenter: center
                )
                try? await coordinator.syncNow()
            }
            _ = observer
        }

        XCTAssertEqual(received?.accountId, accountId)
        XCTAssertEqual(received?.messageIds.count, 1)
    }

    func test_syncNow_runsInitialOnHistoryExpired() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "100",
            lastSyncAt: nil, lastSyncStatus: .success, lastSyncError: nil
        ))

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        http.enqueue(json: "{}", status: 404)
        http.enqueue(json: #"{"labels": []}"#)
        http.enqueue(json: #"{"messages": []}"#)

        let coordinator = makeCoordinator(storage, http, tokens, accountId: accountId)
        try await coordinator.syncNow()

        XCTAssertEqual(http.requests.count, 3)
    }
}
