import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class MessageRepositoryTests: XCTestCase {
    private func seedAccountThreadAndLabels(_ database: Database) async throws -> (AccountID, ThreadID, LabelID, LabelID) {
        let accountId = AccountID("acc-1")
        let threadId = ThreadID("acc-1:thr-1")
        let inbox = LabelID("acc-1:INBOX")
        let starred = LabelID("acc-1:STARRED")

        try await GRDBAccountRepository(database: database).insert(Account(
            id: accountId, email: "u@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try await GRDBLabelRepository(database: database).upsert([
            Label(id: inbox, accountId: accountId, gmailLabelId: "INBOX", name: "Inbox", type: .system),
            Label(id: starred, accountId: accountId, gmailLabelId: "STARRED", name: "Starred", type: .system)
        ])
        try await GRDBThreadRepository(database: database).upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "Hi", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        return (accountId, threadId, inbox, starred)
    }

    private func sampleMessage(accountId: AccountID, threadId: ThreadID, suffix: String = "1") -> Message {
        Message(
            id: MessageID("\(accountId.rawValue):msg-\(suffix)"),
            accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-\(suffix)",
            fromAddress: "sender@example.com", fromName: "Sender",
            toAddresses: ["me@example.com"], ccAddresses: [],
            subject: "Hi", snippet: "Hello",
            bodyText: "Hello world", bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: 1234
        )
    }

    func test_upsertThenGet() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])

        let fetched = try await repo.get(id: m.id)
        XCTAssertEqual(fetched?.id, m.id)
        XCTAssertEqual(fetched?.bodyText, "Hello world")
    }

    func test_listByThread_returnsMessagesInReceivedOrder() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        var m1 = sampleMessage(accountId: accountId, threadId: threadId, suffix: "1")
        m1.receivedAt = Date(timeIntervalSince1970: 1_700_000_000)
        var m2 = sampleMessage(accountId: accountId, threadId: threadId, suffix: "2")
        m2.receivedAt = Date(timeIntervalSince1970: 1_700_000_100)
        try await repo.upsert([m2, m1])  // intentionally out of order

        let listed = try await repo.list(threadId: threadId)
        XCTAssertEqual(listed.map(\.id.rawValue), ["acc-1:msg-1", "acc-1:msg-2"])
    }

    func test_setRead_togglesIsRead() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        let initialRead = try await repo.get(id: m.id)?.isRead
        XCTAssertEqual(initialRead, false)

        try await repo.setRead(messageId: m.id, isRead: true)
        let afterTrue = try await repo.get(id: m.id)?.isRead
        XCTAssertEqual(afterTrue, true)

        try await repo.setRead(messageId: m.id, isRead: false)
        let afterFalse = try await repo.get(id: m.id)?.isRead
        XCTAssertEqual(afterFalse, false)
    }

    func test_addLabels_appendsToMessageLabels() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, inbox, starred) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])

        try await repo.addLabels(messageId: m.id, labelIds: [inbox])
        try await repo.addLabels(messageId: m.id, labelIds: [starred])

        let labels = try await database.queue.read { db in
            try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_id = ?", arguments: [m.id.rawValue]).sorted()
        }
        XCTAssertEqual(labels, [inbox.rawValue, starred.rawValue].sorted())
    }

    func test_removeLabels_removesFromMessageLabels() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, inbox, starred) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        try await repo.addLabels(messageId: m.id, labelIds: [inbox, starred])
        try await repo.removeLabels(messageId: m.id, labelIds: [starred])

        let labels = try await database.queue.read { db in
            try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_id = ?", arguments: [m.id.rawValue])
        }
        XCTAssertEqual(labels, [inbox.rawValue])
    }

    func test_setLabels_replacesExistingSet() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, inbox, starred) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        try await repo.addLabels(messageId: m.id, labelIds: [inbox])

        try await repo.setLabels(messageId: m.id, labelIds: [starred])

        let labels = try await database.queue.read { db in
            try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_id = ?", arguments: [m.id.rawValue])
        }
        XCTAssertEqual(labels, [starred.rawValue])
    }

    func test_delete_removesMessage() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        try await repo.delete(id: m.id)

        let fetched = try await repo.get(id: m.id)
        XCTAssertNil(fetched)
    }

    func test_observe_emitsInitialAndUpdates() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let stream = repo.observe(threadId: threadId)
        var iterator = stream.makeAsyncIterator()
        let initial = await iterator.next()
        XCTAssertEqual(initial, [])

        try await repo.upsert([sampleMessage(accountId: accountId, threadId: threadId)])
        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
    }
}
