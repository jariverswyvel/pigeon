import Foundation

public struct Label: Codable, Hashable, Sendable, Identifiable {
    public enum LabelType: String, Codable, Hashable, Sendable {
        case system
        case user
    }

    public let id: LabelID
    public var accountId: AccountID
    public var gmailLabelId: String
    public var name: String
    public var type: LabelType

    public init(
        id: LabelID,
        accountId: AccountID,
        gmailLabelId: String,
        name: String,
        type: LabelType
    ) {
        self.id = id
        self.accountId = accountId
        self.gmailLabelId = gmailLabelId
        self.name = name
        self.type = type
    }
}

public struct Thread: Codable, Hashable, Sendable, Identifiable {
    public let id: ThreadID
    public var accountId: AccountID
    public var gmailThreadId: String
    public var subject: String?
    public var snippet: String?
    public var lastMessageAt: Date
    public var messageCount: Int
    public var isUnread: Bool

    public init(
        id: ThreadID,
        accountId: AccountID,
        gmailThreadId: String,
        subject: String?,
        snippet: String?,
        lastMessageAt: Date,
        messageCount: Int,
        isUnread: Bool
    ) {
        self.id = id
        self.accountId = accountId
        self.gmailThreadId = gmailThreadId
        self.subject = subject
        self.snippet = snippet
        self.lastMessageAt = lastMessageAt
        self.messageCount = messageCount
        self.isUnread = isUnread
    }
}

public struct Message: Codable, Hashable, Sendable, Identifiable {
    public let id: MessageID
    public var accountId: AccountID
    public var threadId: ThreadID
    public var gmailMessageId: String
    public var fromAddress: String?
    public var fromName: String?
    public var toAddresses: [String]
    public var ccAddresses: [String]
    public var subject: String?
    public var snippet: String?
    public var bodyText: String?
    public var bodyHtml: String?
    public var receivedAt: Date
    public var isRead: Bool
    public var isStarred: Bool
    public var rawSize: Int?

    public init(
        id: MessageID,
        accountId: AccountID,
        threadId: ThreadID,
        gmailMessageId: String,
        fromAddress: String?,
        fromName: String?,
        toAddresses: [String],
        ccAddresses: [String],
        subject: String?,
        snippet: String?,
        bodyText: String?,
        bodyHtml: String?,
        receivedAt: Date,
        isRead: Bool,
        isStarred: Bool,
        rawSize: Int?
    ) {
        self.id = id
        self.accountId = accountId
        self.threadId = threadId
        self.gmailMessageId = gmailMessageId
        self.fromAddress = fromAddress
        self.fromName = fromName
        self.toAddresses = toAddresses
        self.ccAddresses = ccAddresses
        self.subject = subject
        self.snippet = snippet
        self.bodyText = bodyText
        self.bodyHtml = bodyHtml
        self.receivedAt = receivedAt
        self.isRead = isRead
        self.isStarred = isStarred
        self.rawSize = rawSize
    }
}

public struct Attachment: Codable, Hashable, Sendable, Identifiable {
    public let id: AttachmentID
    public var messageId: MessageID
    public var gmailAttachmentId: String
    public var filename: String?
    public var mimeType: String?
    public var sizeBytes: Int?
    public var localPath: String?

    public init(
        id: AttachmentID,
        messageId: MessageID,
        gmailAttachmentId: String,
        filename: String?,
        mimeType: String?,
        sizeBytes: Int?,
        localPath: String?
    ) {
        self.id = id
        self.messageId = messageId
        self.gmailAttachmentId = gmailAttachmentId
        self.filename = filename
        self.mimeType = mimeType
        self.sizeBytes = sizeBytes
        self.localPath = localPath
    }
}
