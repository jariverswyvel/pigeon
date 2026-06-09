import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class AccountRepositoryTests: XCTestCase {
    private func sampleAccount(id: String = "acc-1") -> Account {
        Account(
            id: AccountID(id),
            email: "\(id)@example.com",
            displayName: "User \(id)",
            provider: .gmail,
            historyId: "1000",
            lastFullSyncAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdAt: Date(timeIntervalSince1970: 1_690_000_000)
        )
    }

    func test_insertThenGet_returnsAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        let a = sampleAccount()
        try await repo.insert(a)

        let fetched = try await repo.get(id: a.id)
        XCTAssertEqual(fetched, a)
    }

    func test_get_returnsNilForMissingAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)
        let fetched = try await repo.get(id: AccountID("does-not-exist"))
        XCTAssertNil(fetched)
    }

    func test_all_returnsAllAccountsInCreationOrder() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        try await repo.insert(sampleAccount(id: "acc-1"))
        try await repo.insert(sampleAccount(id: "acc-2"))
        try await repo.insert(sampleAccount(id: "acc-3"))

        let accounts = try await repo.all()
        XCTAssertEqual(accounts.map(\.id.rawValue).sorted(), ["acc-1", "acc-2", "acc-3"])
    }

    func test_update_mutatesPersistedAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        let original = sampleAccount()
        try await repo.insert(original)

        var modified = original
        modified.displayName = "Renamed"
        modified.historyId = "9999"
        try await repo.update(modified)

        let fetched = try await repo.get(id: original.id)
        XCTAssertEqual(fetched?.displayName, "Renamed")
        XCTAssertEqual(fetched?.historyId, "9999")
    }

    func test_delete_removesAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        let a = sampleAccount()
        try await repo.insert(a)
        try await repo.delete(id: a.id)

        let fetched = try await repo.get(id: a.id)
        XCTAssertNil(fetched)
    }

    func test_observe_emitsInitialEmptyArray() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)
        let stream = repo.observe()
        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first, [])
    }

    func test_observe_emitsAfterInsert() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)
        let stream = repo.observe()
        var iterator = stream.makeAsyncIterator()

        let initial = await iterator.next()
        XCTAssertEqual(initial, [])

        try await repo.insert(sampleAccount())
        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
        XCTAssertEqual(next?.first?.id, AccountID("acc-1"))
    }
}
