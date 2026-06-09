import Foundation
import PigeonCore
import PigeonStorage

/// One-call factory for sync tests. Returns a migrated in-memory `Database`
/// plus repository instances for every storage protocol PigeonSync uses.
struct TestStorage {
    let database: Database
    let accounts: GRDBAccountRepository
    let labels: GRDBLabelRepository
    let threads: GRDBThreadRepository
    let messages: GRDBMessageRepository
    let attachments: GRDBAttachmentRepository
    let syncState: GRDBSyncStateRepository

    init() throws {
        let database = try Database.inMemory()
        try database.runMigrations()
        self.database = database
        self.accounts = GRDBAccountRepository(database: database)
        self.labels = GRDBLabelRepository(database: database)
        self.threads = GRDBThreadRepository(database: database)
        self.messages = GRDBMessageRepository(database: database)
        self.attachments = GRDBAttachmentRepository(database: database)
        self.syncState = GRDBSyncStateRepository(database: database)
    }

    /// Insert a default test account and return its ID.
    @discardableResult
    func seedAccount(
        email: String = "user@gmail.com",
        historyId: String? = nil,
        id: String = "acc-1"
    ) async throws -> AccountID {
        let accountId = AccountID(id)
        try await accounts.insert(Account(
            id: accountId,
            email: email,
            displayName: nil,
            provider: .gmail,
            historyId: historyId,
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        return accountId
    }
}
