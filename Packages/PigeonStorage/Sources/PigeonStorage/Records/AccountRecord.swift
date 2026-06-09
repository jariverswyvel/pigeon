import Foundation
@preconcurrency import GRDB
import PigeonCore

/// GRDB persistence shape for the `accounts` table.
/// Use `init(from:)` to lift a domain `Account` into a record,
/// and `toDomain()` to project back.
struct AccountRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "accounts"

    var id: String
    var email: String
    var displayName: String?
    var provider: String
    var historyId: String?
    var lastFullSyncAt: Int64?
    var createdAt: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case email
        case displayName = "display_name"
        case provider
        case historyId = "history_id"
        case lastFullSyncAt = "last_full_sync_at"
        case createdAt = "created_at"
    }

    init(from account: Account) {
        self.id = account.id.rawValue
        self.email = account.email
        self.displayName = account.displayName
        self.provider = account.provider.rawValue
        self.historyId = account.historyId
        self.lastFullSyncAt = account.lastFullSyncAt.map { Int64($0.timeIntervalSince1970) }
        self.createdAt = Int64(account.createdAt.timeIntervalSince1970)
    }

    func toDomain() -> Account {
        Account(
            id: AccountID(id),
            email: email,
            displayName: displayName,
            provider: Provider(rawValue: provider) ?? .gmail,
            historyId: historyId,
            lastFullSyncAt: lastFullSyncAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            createdAt: Date(timeIntervalSince1970: TimeInterval(createdAt))
        )
    }
}
