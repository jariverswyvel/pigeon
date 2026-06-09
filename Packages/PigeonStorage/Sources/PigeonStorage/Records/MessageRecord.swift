import Foundation
@preconcurrency import GRDB
import PigeonCore

struct MessageRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "messages"

    var id: String
    var accountId: String
    var threadId: String
    var gmailMessageId: String
    var fromAddress: String?
    var fromName: String?
    var toAddresses: String?     // JSON array
    var ccAddresses: String?     // JSON array
    var subject: String?
    var snippet: String?
    var bodyText: String?
    var bodyHtml: String?
    var receivedAt: Int64
    var isRead: Int
    var isStarred: Int
    var rawSize: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case accountId = "account_id"
        case threadId = "thread_id"
        case gmailMessageId = "gmail_message_id"
        case fromAddress = "from_address"
        case fromName = "from_name"
        case toAddresses = "to_addresses"
        case ccAddresses = "cc_addresses"
        case subject
        case snippet
        case bodyText = "body_text"
        case bodyHtml = "body_html"
        case receivedAt = "received_at"
        case isRead = "is_read"
        case isStarred = "is_starred"
        case rawSize = "raw_size"
    }

    init(from message: Message) {
        self.id = message.id.rawValue
        self.accountId = message.accountId.rawValue
        self.threadId = message.threadId.rawValue
        self.gmailMessageId = message.gmailMessageId
        self.fromAddress = message.fromAddress
        self.fromName = message.fromName
        self.toAddresses = Self.encodeAddresses(message.toAddresses)
        self.ccAddresses = Self.encodeAddresses(message.ccAddresses)
        self.subject = message.subject
        self.snippet = message.snippet
        self.bodyText = message.bodyText
        self.bodyHtml = message.bodyHtml
        self.receivedAt = Int64(message.receivedAt.timeIntervalSince1970)
        self.isRead = message.isRead ? 1 : 0
        self.isStarred = message.isStarred ? 1 : 0
        self.rawSize = message.rawSize
    }

    func toDomain() -> Message {
        Message(
            id: MessageID(id),
            accountId: AccountID(accountId),
            threadId: ThreadID(threadId),
            gmailMessageId: gmailMessageId,
            fromAddress: fromAddress,
            fromName: fromName,
            toAddresses: Self.decodeAddresses(toAddresses),
            ccAddresses: Self.decodeAddresses(ccAddresses),
            subject: subject,
            snippet: snippet,
            bodyText: bodyText,
            bodyHtml: bodyHtml,
            receivedAt: Date(timeIntervalSince1970: TimeInterval(receivedAt)),
            isRead: isRead != 0,
            isStarred: isStarred != 0,
            rawSize: rawSize
        )
    }

    private static func encodeAddresses(_ addresses: [String]) -> String? {
        guard let data = try? JSONEncoder().encode(addresses) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeAddresses(_ raw: String?) -> [String] {
        guard let raw = raw, let data = raw.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
}
