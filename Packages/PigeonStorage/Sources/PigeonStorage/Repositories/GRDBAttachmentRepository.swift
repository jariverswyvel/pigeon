import Foundation
@preconcurrency import GRDB
import PigeonCore

public struct GRDBAttachmentRepository: AttachmentRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func list(messageId: MessageID) async throws -> [Attachment] {
        try await database.queue.read { db in
            try AttachmentRecord
                .filter(Column("message_id") == messageId.rawValue)
                .order(Column("filename"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func upsert(_ attachments: [Attachment]) async throws {
        try await database.queue.write { db in
            for a in attachments {
                try AttachmentRecord(from: a).upsert(db)
            }
        }
    }

    public func setLocalPath(id: AttachmentID, localPath: String?) async throws {
        try await database.queue.write { db in
            try db.execute(
                sql: "UPDATE attachments SET local_path = ? WHERE id = ?",
                arguments: [localPath, id.rawValue]
            )
        }
    }
}
