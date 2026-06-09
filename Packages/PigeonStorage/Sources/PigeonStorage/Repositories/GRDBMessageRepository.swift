import Foundation
@preconcurrency import GRDB
import PigeonCore

public struct GRDBMessageRepository: MessageRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func list(threadId: ThreadID) async throws -> [Message] {
        try await database.queue.read { db in
            try MessageRecord
                .filter(Column("thread_id") == threadId.rawValue)
                .order(Column("received_at"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func observe(threadId: ThreadID) -> AsyncStream<[Message]> {
        let key = threadId.rawValue
        let observation = ValueObservation.tracking { db in
            try MessageRecord
                .filter(Column("thread_id") == key)
                .order(Column("received_at"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func get(id: MessageID) async throws -> Message? {
        try await database.queue.read { db in
            try MessageRecord.fetchOne(db, key: id.rawValue)?.toDomain()
        }
    }

    public func upsert(_ messages: [Message]) async throws {
        try await database.queue.write { db in
            for m in messages {
                try MessageRecord(from: m).upsert(db)
            }
        }
    }

    public func setRead(messageId: MessageID, isRead: Bool) async throws {
        try await database.queue.write { db in
            try db.execute(
                sql: "UPDATE messages SET is_read = ? WHERE id = ?",
                arguments: [isRead ? 1 : 0, messageId.rawValue]
            )
        }
    }

    public func setLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws {
        try await database.queue.write { db in
            try db.execute(
                sql: "DELETE FROM message_labels WHERE message_id = ?",
                arguments: [messageId.rawValue]
            )
            for labelId in labelIds {
                try MessageLabelRecord(messageId: messageId.rawValue, labelId: labelId.rawValue).insert(db)
            }
        }
    }

    public func addLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws {
        try await database.queue.write { db in
            for labelId in labelIds {
                let record = MessageLabelRecord(messageId: messageId.rawValue, labelId: labelId.rawValue)
                try record.upsert(db)
            }
        }
    }

    public func removeLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws {
        try await database.queue.write { db in
            for labelId in labelIds {
                try db.execute(
                    sql: "DELETE FROM message_labels WHERE message_id = ? AND label_id = ?",
                    arguments: [messageId.rawValue, labelId.rawValue]
                )
            }
        }
    }

    public func delete(id: MessageID) async throws {
        try await database.queue.write { db in
            _ = try MessageRecord.deleteOne(db, key: id.rawValue)
        }
    }
}
