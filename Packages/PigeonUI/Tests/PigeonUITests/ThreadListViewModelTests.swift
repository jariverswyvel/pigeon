import XCTest
import PigeonCore
@testable import PigeonUI

final class ThreadListViewModelTests: XCTestCase {
    @MainActor
    func test_loadsThreadsForSelection() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        let labelId = try await storage.seedInboxLabel(forAccount: accountId)

        // Insert two messages in two threads, both attached to INBOX.
        let threadIds = [ThreadID("acc-1:thr-1"), ThreadID("acc-1:thr-2")]
        for (i, tid) in threadIds.enumerated() {
            try await storage.threads.upsert([PigeonCore.Thread(
                id: tid, accountId: accountId, gmailThreadId: "thr-\(i + 1)",
                subject: "subject \(i)", snippet: "snippet \(i)",
                lastMessageAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + i)),
                messageCount: 1, isUnread: false
            )])
            let mid = MessageID("acc-1:msg-\(i)")
            try await storage.messages.upsert([Message(
                id: mid, accountId: accountId, threadId: tid,
                gmailMessageId: "msg-\(i)",
                fromAddress: nil, fromName: nil, toAddresses: [], ccAddresses: [],
                subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
                receivedAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + i)),
                isRead: false, isStarred: false, rawSize: nil
            )])
            try await storage.messages.addLabels(messageId: mid, labelIds: [labelId])
        }

        let vm = ThreadListViewModel(threads: storage.threads)
        try await vm.load(accountId: accountId, labelId: labelId)

        XCTAssertEqual(vm.threads.count, 2)
        // Sorted by last_message_at DESC — thread index 1 came later.
        XCTAssertEqual(vm.threads.first?.gmailThreadId, "thr-2")
    }

    @MainActor
    func test_load_returnsEmptyForEmptyInbox() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        let labelId = try await storage.seedInboxLabel(forAccount: accountId)

        let vm = ThreadListViewModel(threads: storage.threads)
        try await vm.load(accountId: accountId, labelId: labelId)

        XCTAssertEqual(vm.threads, [])
    }
}
