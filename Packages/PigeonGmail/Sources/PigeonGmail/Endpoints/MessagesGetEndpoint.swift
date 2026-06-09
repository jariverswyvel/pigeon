import Foundation
import PigeonCore

public struct MessagesGetEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    public struct Result: Equatable, Sendable {
        public let message: Message
        public let attachments: [Attachment]
    }

    public func get(
        accessToken: String,
        accountId: AccountID,
        gmailMessageId: String
    ) async throws -> Result {
        var components = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/\(gmailMessageId)")!
        components.queryItems = [URLQueryItem(name: "format", value: "full")]
        let url = components.url!

        let (data, response) = try await http.get(url: url, accessToken: accessToken)
        try GmailHTTPDispatch.throwIfNotOK(response: response, data: data)

        let dto: GmailMessageDTO
        do {
            dto = try JSONDecoder().decode(GmailMessageDTO.self, from: data)
        } catch {
            throw GmailError.parseFailed(detail: "decode failed: \(error)")
        }

        guard let payload = dto.payload else {
            throw GmailError.parseFailed(detail: "missing payload for message \(gmailMessageId)")
        }
        guard let internalDateStr = dto.internalDate, let internalDateMs = Int64(internalDateStr) else {
            throw GmailError.parseFailed(detail: "missing or unparseable internalDate for message \(gmailMessageId)")
        }

        let parsed = try PayloadParser.parse(payload)
        let messageId = MessageID("\(accountId.rawValue):\(dto.id)")
        let labelSet = Set(dto.labelIds ?? [])

        let message = Message(
            id: messageId,
            accountId: accountId,
            threadId: ThreadID("\(accountId.rawValue):\(dto.threadId)"),
            gmailMessageId: dto.id,
            fromAddress: parsed.fromAddress,
            fromName: parsed.fromName,
            toAddresses: parsed.toAddresses,
            ccAddresses: parsed.ccAddresses,
            subject: parsed.subject,
            snippet: dto.snippet,
            bodyText: parsed.bodyText,
            bodyHtml: parsed.bodyHtml,
            receivedAt: Date(timeIntervalSince1970: TimeInterval(internalDateMs) / 1000),
            isRead: !labelSet.contains("UNREAD"),
            isStarred: labelSet.contains("STARRED"),
            rawSize: dto.sizeEstimate
        )

        let attachments = parsed.attachments.map { p in
            Attachment(
                id: AttachmentID("\(messageId.rawValue):\(p.gmailAttachmentId)"),
                messageId: messageId,
                gmailAttachmentId: p.gmailAttachmentId,
                filename: p.filename,
                mimeType: p.mimeType,
                sizeBytes: p.sizeBytes,
                localPath: nil
            )
        }

        return Result(message: message, attachments: attachments)
    }
}
