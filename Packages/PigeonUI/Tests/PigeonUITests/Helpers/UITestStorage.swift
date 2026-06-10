import Foundation
import PigeonCore
import PigeonStorage

/// One-call helper for PigeonUI view-model tests. Returns a migrated in-memory
/// Database plus pre-built repository instances that conform to the PigeonCore
/// protocols the view models depend on.
struct UITestStorage {
    let database: Database
    let accounts: any AccountRepository
    let labels: any LabelRepository
    let threads: any ThreadRepository
    let messages: any MessageRepository
    let attachments: any AttachmentRepository
    let syncState: any SyncStateRepository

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

    @discardableResult
    func seedAccount(
        email: String = "user@gmail.com",
        id: String = "acc-1"
    ) async throws -> AccountID {
        let accountId = AccountID(id)
        try await accounts.insert(Account(
            id: accountId,
            email: email,
            displayName: nil,
            provider: .gmail,
            historyId: "100",
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        return accountId
    }

    @discardableResult
    func seedInboxLabel(forAccount accountId: AccountID) async throws -> LabelID {
        let labelId = LabelID("\(accountId.rawValue):INBOX")
        try await labels.upsert([Label(
            id: labelId,
            accountId: accountId,
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )])
        return labelId
    }
}
