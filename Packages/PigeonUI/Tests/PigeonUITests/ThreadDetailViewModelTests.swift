import XCTest
import PigeonCore
@testable import PigeonUI

final class ThreadDetailViewModelTests: XCTestCase {
    @MainActor
    func test_load_returnsMessagesAndAttachments() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        let threadId = ThreadID("acc-1:thr-1")
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "Hi", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1),
            messageCount: 1, isUnread: false
        )])
        let mid = MessageID("acc-1:msg-1")
        try await storage.messages.upsert([Message(
            id: mid, accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-1",
            fromAddress: "s@x.com", fromName: "Sender",
            toAddresses: ["me@x.com"], ccAddresses: [],
            subject: "Hi", snippet: "Hello",
            bodyText: "Hello", bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1),
            isRead: true, isStarred: false, rawSize: nil
        )])

        // Swift 6: @Sendable closure cannot mutate a captured var.
        final class BoolBox: @unchecked Sendable { var value = false }
        let markReadBox = BoolBox()
        let vm = ThreadDetailViewModel(
            messages: storage.messages,
            attachments: storage.attachments,
            markAsRead: { @Sendable _ in
                await MainActor.run { markReadBox.value = true }
            }
        )
        try await vm.load(threadId: threadId)

        XCTAssertEqual(vm.messages.count, 1)
        XCTAssertEqual(vm.messages.first?.subject, "Hi")
        XCTAssertEqual(vm.attachmentsByMessageId[mid], [])
        // markAsRead is called separately, not as part of load.
        XCTAssertFalse(markReadBox.value)
    }

    @MainActor
    func test_markAsRead_invokesClosureWithThreadId() async throws {
        let storage = try UITestStorage()

        // Swift 6: @Sendable closure cannot mutate a captured var.
        // Use a MainActor-isolated box so the capture is safe.
        final class Box: @unchecked Sendable {
            var value: ThreadID?
        }
        let box = Box()
        let vm = ThreadDetailViewModel(
            messages: storage.messages,
            attachments: storage.attachments,
            markAsRead: { @Sendable tid in
                await MainActor.run { box.value = tid }
            }
        )
        await vm.markAsReadOnAppear(threadId: ThreadID("acc-1:thr-1"))

        XCTAssertEqual(box.value, ThreadID("acc-1:thr-1"))
    }
}
