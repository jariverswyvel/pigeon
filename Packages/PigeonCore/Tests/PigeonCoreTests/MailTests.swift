import XCTest
@testable import PigeonCore

final class MailTests: XCTestCase {
    func test_label_codableRoundTrip() throws {
        let l = Label(
            id: LabelID("acc-1:INBOX"),
            accountId: AccountID("acc-1"),
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )
        let data = try JSONEncoder().encode(l)
        let decoded = try JSONDecoder().decode(Label.self, from: data)
        XCTAssertEqual(decoded, l)
    }

    func test_thread_codableRoundTrip() throws {
        let t = Thread(
            id: ThreadID("acc-1:thr-9"),
            accountId: AccountID("acc-1"),
            gmailThreadId: "thr-9",
            subject: "Hi",
            snippet: "Hello world",
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 3,
            isUnread: true
        )
        let data = try JSONEncoder().encode(t)
        let decoded = try JSONDecoder().decode(Thread.self, from: data)
        XCTAssertEqual(decoded, t)
    }

    func test_message_codableRoundTrip() throws {
        let m = Message(
            id: MessageID("acc-1:msg-7"),
            accountId: AccountID("acc-1"),
            threadId: ThreadID("acc-1:thr-9"),
            gmailMessageId: "msg-7",
            fromAddress: "sender@example.com",
            fromName: "Sender",
            toAddresses: ["me@example.com"],
            ccAddresses: [],
            subject: "Hi",
            snippet: "Hello",
            bodyText: "Hello world",
            bodyHtml: "<p>Hello world</p>",
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false,
            isStarred: false,
            rawSize: 1234
        )
        let data = try JSONEncoder().encode(m)
        let decoded = try JSONDecoder().decode(Message.self, from: data)
        XCTAssertEqual(decoded, m)
    }

    func test_attachment_codableRoundTrip() throws {
        let a = Attachment(
            id: AttachmentID("acc-1:msg-7:att-2"),
            messageId: MessageID("acc-1:msg-7"),
            gmailAttachmentId: "att-2",
            filename: "report.pdf",
            mimeType: "application/pdf",
            sizeBytes: 4096,
            localPath: nil
        )
        let data = try JSONEncoder().encode(a)
        let decoded = try JSONDecoder().decode(Attachment.self, from: data)
        XCTAssertEqual(decoded, a)
    }

    func test_label_typeRawValuesStable() {
        // Persisted strings — changing breaks existing databases.
        XCTAssertEqual(Label.LabelType.system.rawValue, "system")
        XCTAssertEqual(Label.LabelType.user.rawValue, "user")
    }
}
