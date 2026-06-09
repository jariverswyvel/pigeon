import Foundation
@preconcurrency import GRDB
import PigeonCore

public struct GRDBSyncStateRepository: SyncStateRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func get(accountId: AccountID) async throws -> SyncState? {
        try await database.queue.read { db in
            try SyncStateRecord.fetchOne(db, key: accountId.rawValue)?.toDomain()
        }
    }

    public func upsert(_ state: SyncState) async throws {
        try await database.queue.write { db in
            try SyncStateRecord(from: state).upsert(db)
        }
    }
}
