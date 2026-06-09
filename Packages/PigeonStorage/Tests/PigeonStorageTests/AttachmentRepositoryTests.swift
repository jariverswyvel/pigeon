import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class AttachmentRepositoryTests: XCTestCase {
    private func seedAccountThreadMessage(_ database: Database) async throws -> MessageID {
        let accountId = AccountID("acc-1")
        let threadId = ThreadID("acc-1:thr-1")
        let messageId = MessageID("acc-1:msg-1")
        try await GRDBAccountRepository(database: database).insert(Account(
            id: accountId, email: "u@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try await GRDBThreadRepository(database: database).upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: nil, snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        try await GRDBMessageRepository(database: database).upsert([Message(
            id: messageId, accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-1",
            fromAddress: nil, fromName: nil,
            toAddresses: [], ccAddresses: [],
            subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: nil
        )])
        return messageId
    }

    private func attachment(messageId: MessageID, suffix: String = "1") -> Attachment {
        Attachment(
            id: AttachmentID("\(messageId.rawValue):att-\(suffix)"),
            messageId: messageId,
            gmailAttachmentId: "att-\(suffix)",
            filename: "file\(suffix).pdf",
            mimeType: "application/pdf",
            sizeBytes: 1024,
            localPath: nil
        )
    }

    func test_upsertThenList() async throws {
        let database = try TestDatabase.migrated()
        let messageId = try await seedAccountThreadMessage(database)
        let repo = GRDBAttachmentRepository(database: database)

        try await repo.upsert([
            attachment(messageId: messageId, suffix: "1"),
            attachment(messageId: messageId, suffix: "2")
        ])

        let list = try await repo.list(messageId: messageId)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list.compactMap(\.filename).sorted(), ["file1.pdf", "file2.pdf"])
    }

    func test_setLocalPath_updatesPersistedAttachment() async throws {
        let database = try TestDatabase.migrated()
        let messageId = try await seedAccountThreadMessage(database)
        let repo = GRDBAttachmentRepository(database: database)

        let a = attachment(messageId: messageId)
        try await repo.upsert([a])

        try await repo.setLocalPath(id: a.id, localPath: "/tmp/file1.pdf")
        let list1 = try await repo.list(messageId: messageId)
        XCTAssertEqual(list1.first?.localPath, "/tmp/file1.pdf")

        try await repo.setLocalPath(id: a.id, localPath: nil)
        let list2 = try await repo.list(messageId: messageId)
        XCTAssertNil(list2.first?.localPath)
    }

    func test_upsert_isIdempotent() async throws {
        let database = try TestDatabase.migrated()
        let messageId = try await seedAccountThreadMessage(database)
        let repo = GRDBAttachmentRepository(database: database)

        let a = attachment(messageId: messageId)
        try await repo.upsert([a])
        try await repo.upsert([a])  // second call must not throw
        try await repo.upsert([a])

        let list = try await repo.list(messageId: messageId)
        XCTAssertEqual(list.count, 1)
    }
}
