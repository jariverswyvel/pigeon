import Foundation
@preconcurrency import GRDB
import PigeonCore

struct SyncStateRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "sync_state"

    var accountId: String
    var lastHistoryId: String?
    var lastSyncAt: Int64?
    var lastSyncStatus: String?
    var lastSyncError: String?

    enum CodingKeys: String, CodingKey {
        case accountId = "account_id"
        case lastHistoryId = "last_history_id"
        case lastSyncAt = "last_sync_at"
        case lastSyncStatus = "last_sync_status"
        case lastSyncError = "last_sync_error"
    }

    init(from state: SyncState) {
        self.accountId = state.accountId.rawValue
        self.lastHistoryId = state.lastHistoryId
        self.lastSyncAt = state.lastSyncAt.map { Int64($0.timeIntervalSince1970) }
        self.lastSyncStatus = state.lastSyncStatus?.rawValue
        self.lastSyncError = state.lastSyncError
    }

    func toDomain() -> SyncState {
        SyncState(
            accountId: AccountID(accountId),
            lastHistoryId: lastHistoryId,
            lastSyncAt: lastSyncAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            lastSyncStatus: lastSyncStatus.flatMap { SyncState.Status(rawValue: $0) },
            lastSyncError: lastSyncError
        )
    }
}
