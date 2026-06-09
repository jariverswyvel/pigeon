import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class SyncManagerTests: XCTestCase {
    func test_registerAccount_createsCoordinatorReachableByAccountId() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
        await manager.registerAccount(accountId: accountId, email: "u@gmail.com")

        let coordinator = await manager.coordinator(forAccountId: accountId)
        XCTAssertNotNil(coordinator)
    }

    func test_unregisterAccount_stopsAndRemovesCoordinator() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
        await manager.registerAccount(accountId: accountId, email: "u@gmail.com")
        await manager.unregisterAccount(accountId: accountId)

        let coordinator = await manager.coordinator(forAccountId: accountId)
        XCTAssertNil(coordinator)
    }

    func test_syncNow_dispatchesToCoordinator() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "100",
            lastSyncAt: nil, lastSyncStatus: .success, lastSyncError: nil
        ))

        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"historyId": "100"}"#)

        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
        await manager.registerAccount(accountId: accountId, email: "u@gmail.com")
        try await manager.syncNow(accountId: accountId)

        XCTAssertEqual(http.requests.count, 1)
    }

    func test_syncNow_throwsConfigurationMissingForUnregisteredAccount() async throws {
        let storage = try TestStorage()
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        do {
            try await manager.syncNow(accountId: AccountID("does-not-exist"))
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .configurationMissing = error else { return XCTFail("expected .configurationMissing, got \(error)") }
        }
    }
}
