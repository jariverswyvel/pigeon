import Foundation
@preconcurrency import GRDB
import PigeonCore

public struct GRDBThreadRepository: ThreadRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func list(accountId: AccountID, labelId: LabelID, limit: Int) async throws -> [PigeonCore.Thread] {
        try await database.queue.read { db in
            try Self.listSQL(accountId: accountId, labelId: labelId, limit: limit, db: db)
        }
    }

    public func observe(accountId: AccountID, labelId: LabelID, limit: Int) -> AsyncStream<[PigeonCore.Thread]> {
        let observation = ValueObservation.tracking { db in
            try Self.listSQL(accountId: accountId, labelId: labelId, limit: limit, db: db)
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func get(id: ThreadID) async throws -> PigeonCore.Thread? {
        try await database.queue.read { db in
            try ThreadRecord.fetchOne(db, key: id.rawValue)?.toDomain()
        }
    }

    public func upsert(_ threads: [PigeonCore.Thread]) async throws {
        try await database.queue.write { db in
            for thread in threads {
                try ThreadRecord(from: thread).upsert(db)
            }
        }
    }

    public func delete(id: ThreadID) async throws {
        try await database.queue.write { db in
            _ = try ThreadRecord.deleteOne(db, key: id.rawValue)
        }
    }

    /// Threads that have at least one message in the given label,
    /// ordered by `last_message_at DESC`, limited to `limit`.
    private static func listSQL(accountId: AccountID, labelId: LabelID, limit: Int, db: GRDB.Database) throws -> [PigeonCore.Thread] {
        let sql = """
            SELECT t.* FROM threads t
            WHERE t.account_id = ?
              AND EXISTS (
                SELECT 1 FROM messages m
                JOIN message_labels ml ON ml.message_id = m.id
                WHERE m.thread_id = t.id AND ml.label_id = ?
              )
            ORDER BY t.last_message_at DESC
            LIMIT ?
            """
        return try ThreadRecord
            .fetchAll(db, sql: sql, arguments: [accountId.rawValue, labelId.rawValue, limit])
            .map { $0.toDomain() }
    }
}
