import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class LabelRepositoryTests: XCTestCase {
    private func makeAccount(in database: Database, id: String = "acc-1") async throws -> AccountID {
        let repo = GRDBAccountRepository(database: database)
        let account = Account(
            id: AccountID(id),
            email: "\(id)@example.com",
            displayName: nil,
            provider: .gmail,
            historyId: nil,
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try await repo.insert(account)
        return account.id
    }

    private func inboxLabel(account: AccountID) -> Label {
        Label(
            id: LabelID("\(account.rawValue):INBOX"),
            accountId: account,
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )
    }

    private func customLabel(account: AccountID, suffix: String) -> Label {
        Label(
            id: LabelID("\(account.rawValue):\(suffix)"),
            accountId: account,
            gmailLabelId: suffix,
            name: "Custom \(suffix)",
            type: .user
        )
    }

    func test_upsertThenAll_returnsLabelsForAccount() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        try await repo.upsert([
            inboxLabel(account: accountId),
            customLabel(account: accountId, suffix: "Travel")
        ])

        let labels = try await repo.all(accountId: accountId)
        XCTAssertEqual(labels.count, 2)
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "INBOX" }))
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "Travel" }))
    }

    func test_upsertOverwritesExistingLabel() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        var label = inboxLabel(account: accountId)
        try await repo.upsert([label])

        label.name = "Renamed Inbox"
        try await repo.upsert([label])

        let labels = try await repo.all(accountId: accountId)
        XCTAssertEqual(labels.count, 1)
        XCTAssertEqual(labels.first?.name, "Renamed Inbox")
    }

    func test_all_scopedToAccount() async throws {
        let database = try TestDatabase.migrated()
        let acc1 = try await makeAccount(in: database, id: "acc-1")
        let acc2 = try await makeAccount(in: database, id: "acc-2")
        let repo = GRDBLabelRepository(database: database)

        try await repo.upsert([inboxLabel(account: acc1)])
        try await repo.upsert([inboxLabel(account: acc2), customLabel(account: acc2, suffix: "T")])

        let labels1 = try await repo.all(accountId: acc1)
        let labels2 = try await repo.all(accountId: acc2)
        XCTAssertEqual(labels1.count, 1)
        XCTAssertEqual(labels2.count, 2)
    }

    func test_deleteAll_clearsLabelsForAccount() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        try await repo.upsert([
            inboxLabel(account: accountId),
            customLabel(account: accountId, suffix: "Travel")
        ])
        try await repo.deleteAll(accountId: accountId)

        let labels = try await repo.all(accountId: accountId)
        XCTAssertEqual(labels, [])
    }

    func test_observe_emitsUpdatesForAccount() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        let stream = repo.observe(accountId: accountId)
        var iterator = stream.makeAsyncIterator()

        let initial = await iterator.next()
        XCTAssertEqual(initial, [])

        try await repo.upsert([inboxLabel(account: accountId)])
        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
    }
}
