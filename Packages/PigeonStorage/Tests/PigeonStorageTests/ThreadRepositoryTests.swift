import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class ThreadRepositoryTests: XCTestCase {
    private func setupAccountWithInboxLabel(_ database: Database, id: String = "acc-1") async throws -> (AccountID, LabelID) {
        let accountRepo = GRDBAccountRepository(database: database)
        let labelRepo = GRDBLabelRepository(database: database)
        let accountId = AccountID(id)
        let labelId = LabelID("\(id):INBOX")
        try await accountRepo.insert(Account(
            id: accountId, email: "\(id)@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try await labelRepo.upsert([Label(
            id: labelId, accountId: accountId,
            gmailLabelId: "INBOX", name: "Inbox", type: .system
        )])
        return (accountId, labelId)
    }

    private func thread(account: AccountID, suffix: String, at seconds: TimeInterval) -> PigeonCore.Thread {
        PigeonCore.Thread(
            id: ThreadID("\(account.rawValue):thr-\(suffix)"),
            accountId: account,
            gmailThreadId: "thr-\(suffix)",
            subject: "Subject \(suffix)",
            snippet: "Snippet \(suffix)",
            lastMessageAt: Date(timeIntervalSince1970: seconds),
            messageCount: 1,
            isUnread: false
        )
    }

    func test_upsertThenGet() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, _) = try await setupAccountWithInboxLabel(database)
        let repo = GRDBThreadRepository(database: database)

        let t = thread(account: accountId, suffix: "1", at: 1_700_000_000)
        try await repo.upsert([t])

        let fetched = try await repo.get(id: t.id)
        XCTAssertEqual(fetched, t)
    }

    func test_listSortsByLastMessageAtDescending() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, labelId) = try await setupAccountWithInboxLabel(database)
        let repo = GRDBThreadRepository(database: database)
        let messageRepo = GRDBMessageRepository(database: database)

        let t1 = thread(account: accountId, suffix: "1", at: 1_700_000_000)
        let t2 = thread(account: accountId, suffix: "2", at: 1_700_000_100)
        let t3 = thread(account: accountId, suffix: "3", at: 1_700_000_050)
        try await repo.upsert([t1, t2, t3])

        // Add a message in each thread, attached to the INBOX label.
        let messages = [t1, t2, t3].map { t in
            Message(
                id: MessageID("\(accountId.rawValue):msg-\(t.gmailThreadId)"),
                accountId: accountId,
                threadId: t.id,
                gmailMessageId: "msg-\(t.gmailThreadId)",
                fromAddress: nil, fromName: nil,
                toAddresses: [], ccAddresses: [],
                subject: t.subject, snippet: t.snippet,
                bodyText: nil, bodyHtml: nil,
                receivedAt: t.lastMessageAt,
                isRead: false, isStarred: false, rawSize: nil
            )
        }
        try await messageRepo.upsert(messages)
        for m in messages {
            try await messageRepo.addLabels(messageId: m.id, labelIds: [labelId])
        }

        let listed = try await repo.list(accountId: accountId, labelId: labelId, limit: 10)
        XCTAssertEqual(listed.map(\.gmailThreadId), ["thr-2", "thr-3", "thr-1"])
    }

    func test_listRespectsLimit() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, labelId) = try await setupAccountWithInboxLabel(database)
        let threadRepo = GRDBThreadRepository(database: database)
        let messageRepo = GRDBMessageRepository(database: database)

        for i in 0..<5 {
            let t = thread(account: accountId, suffix: "\(i)", at: TimeInterval(1_700_000_000 + i))
            try await threadRepo.upsert([t])
            let m = Message(
                id: MessageID("\(accountId.rawValue):msg-\(i)"),
                accountId: accountId, threadId: t.id,
                gmailMessageId: "msg-\(i)",
                fromAddress: nil, fromName: nil,
                toAddresses: [], ccAddresses: [],
                subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
                receivedAt: t.lastMessageAt,
                isRead: false, isStarred: false, rawSize: nil
            )
            try await messageRepo.upsert([m])
            try await messageRepo.addLabels(messageId: m.id, labelIds: [labelId])
        }

        let listed = try await threadRepo.list(accountId: accountId, labelId: labelId, limit: 3)
        XCTAssertEqual(listed.count, 3)
    }

    func test_delete_removesThread() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, _) = try await setupAccountWithInboxLabel(database)
        let repo = GRDBThreadRepository(database: database)

        let t = thread(account: accountId, suffix: "1", at: 1_700_000_000)
        try await repo.upsert([t])
        try await repo.delete(id: t.id)

        let fetched = try await repo.get(id: t.id)
        XCTAssertNil(fetched)
    }
}
