import Foundation
@preconcurrency import GRDB
import PigeonCore

public struct GRDBAccountRepository: AccountRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func all() async throws -> [Account] {
        try await database.queue.read { db in
            try AccountRecord.fetchAll(db).map { $0.toDomain() }
        }
    }

    public func observe() -> AsyncStream<[Account]> {
        let observation = ValueObservation.tracking { db in
            try AccountRecord.fetchAll(db).map { $0.toDomain() }
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func get(id: AccountID) async throws -> Account? {
        try await database.queue.read { db in
            try AccountRecord.fetchOne(db, key: id.rawValue)?.toDomain()
        }
    }

    public func insert(_ account: Account) async throws {
        try await database.queue.write { db in
            try AccountRecord(from: account).insert(db)
        }
    }

    public func update(_ account: Account) async throws {
        try await database.queue.write { db in
            try AccountRecord(from: account).update(db)
        }
    }

    public func delete(id: AccountID) async throws {
        try await database.queue.write { db in
            _ = try AccountRecord.deleteOne(db, key: id.rawValue)
        }
    }
}
