import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class SyncStateRepositoryTests: XCTestCase {
    private func seedAccount(_ database: Database, id: String = "acc-1") async throws -> AccountID {
        let accountId = AccountID(id)
        try await GRDBAccountRepository(database: database).insert(Account(
            id: accountId, email: "\(id)@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        return accountId
    }

    func test_get_returnsNilWhenNoState() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await seedAccount(database)
        let repo = GRDBSyncStateRepository(database: database)

        let fetched = try await repo.get(accountId: accountId)
        XCTAssertNil(fetched)
    }

    func test_upsertThenGet_roundTripsAllFields() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await seedAccount(database)
        let repo = GRDBSyncStateRepository(database: database)

        let state = SyncState(
            accountId: accountId,
            lastHistoryId: "12345",
            lastSyncAt: Date(timeIntervalSince1970: 1_700_000_100),
            lastSyncStatus: .success,
            lastSyncError: nil
        )
        try await repo.upsert(state)

        let fetched = try await repo.get(accountId: accountId)
        XCTAssertEqual(fetched, state)
    }

    func test_upsertOverwrites() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await seedAccount(database)
        let repo = GRDBSyncStateRepository(database: database)

        try await repo.upsert(SyncState(
            accountId: accountId, lastHistoryId: "1",
            lastSyncAt: Date(timeIntervalSince1970: 1), lastSyncStatus: .success, lastSyncError: nil
        ))
        try await repo.upsert(SyncState(
            accountId: accountId, lastHistoryId: "2",
            lastSyncAt: Date(timeIntervalSince1970: 2), lastSyncStatus: .error, lastSyncError: "boom"
        ))

        let fetched = try await repo.get(accountId: accountId)
        XCTAssertEqual(fetched?.lastHistoryId, "2")
        XCTAssertEqual(fetched?.lastSyncStatus, .error)
        XCTAssertEqual(fetched?.lastSyncError, "boom")
    }
}
