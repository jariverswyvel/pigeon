import Foundation
@preconcurrency import GRDB
import PigeonCore

struct ThreadRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "threads"

    var id: String
    var accountId: String
    var gmailThreadId: String
    var subject: String?
    var snippet: String?
    var lastMessageAt: Int64
    var messageCount: Int
    var isUnread: Int  // SQLite has no bool; store as 0/1

    enum CodingKeys: String, CodingKey {
        case id
        case accountId = "account_id"
        case gmailThreadId = "gmail_thread_id"
        case subject
        case snippet
        case lastMessageAt = "last_message_at"
        case messageCount = "message_count"
        case isUnread = "is_unread"
    }

    init(from thread: PigeonCore.Thread) {
        self.id = thread.id.rawValue
        self.accountId = thread.accountId.rawValue
        self.gmailThreadId = thread.gmailThreadId
        self.subject = thread.subject
        self.snippet = thread.snippet
        self.lastMessageAt = Int64(thread.lastMessageAt.timeIntervalSince1970)
        self.messageCount = thread.messageCount
        self.isUnread = thread.isUnread ? 1 : 0
    }

    func toDomain() -> PigeonCore.Thread {
        PigeonCore.Thread(
            id: ThreadID(id),
            accountId: AccountID(accountId),
            gmailThreadId: gmailThreadId,
            subject: subject,
            snippet: snippet,
            lastMessageAt: Date(timeIntervalSince1970: TimeInterval(lastMessageAt)),
            messageCount: messageCount,
            isUnread: isUnread != 0
        )
    }
}
