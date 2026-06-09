import Foundation
@preconcurrency import GRDB
import PigeonCore

public struct GRDBLabelRepository: LabelRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func all(accountId: AccountID) async throws -> [Label] {
        try await database.queue.read { db in
            try LabelRecord
                .filter(Column("account_id") == accountId.rawValue)
                .order(Column("name"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func observe(accountId: AccountID) -> AsyncStream<[Label]> {
        let accountKey = accountId.rawValue
        let observation = ValueObservation.tracking { db in
            try LabelRecord
                .filter(Column("account_id") == accountKey)
                .order(Column("name"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func upsert(_ labels: [Label]) async throws {
        try await database.queue.write { db in
            for label in labels {
                try LabelRecord(from: label).upsert(db)
            }
        }
    }

    public func deleteAll(accountId: AccountID) async throws {
        try await database.queue.write { db in
            _ = try LabelRecord
                .filter(Column("account_id") == accountId.rawValue)
                .deleteAll(db)
        }
    }
}
