import Foundation
import PigeonCore
import PigeonGmail

public enum ReplySender {
    public struct Result: Sendable {
        public let messageId: MessageID
        public let threadId: ThreadID
    }

    public static func send(
        accountId: AccountID,
        accountEmail: String,
        to: [String],
        cc: [String],
        subject: String,
        body: String,
        inReplyToMessageId: String,
        references: [String],
        gmailThreadId: String,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository
    ) async throws -> Result {
        let accessToken: String
        do {
            accessToken = try await tokens.accessToken(forEmail: accountEmail)
        } catch {
            throw SyncError.authFailed(accountId: accountId)
        }

        let mime: String
        do {
            mime = try MIMEBuilder.buildReply(
                from: accountEmail,
                to: to,
                cc: cc,
                subject: subject,
                inReplyToMessageId: inReplyToMessageId,
                references: references,
                body: body
            )
        } catch {
            throw SyncError.sendFailed(detail: "MIME construction failed: \(error)")
        }

        let sendResult: MessagesSendEndpoint.SendResult
        do {
            sendResult = try await gmail.messagesSend.send(
                accessToken: accessToken,
                rawMime: mime,
                threadId: gmailThreadId
            )
        } catch {
            throw SyncError.sendFailed(detail: "\(error)")
        }

        // Fetch the sent message back so we have the full body to upsert.
        let getResult: MessagesGetEndpoint.Result
        do {
            getResult = try await gmail.messagesGet.get(
                accessToken: accessToken,
                accountId: accountId,
                gmailMessageId: sendResult.id
            )
        } catch {
            // Send succeeded; couldn't fetch back. Return success — next sync will pick up.
            return Result(
                messageId: MessageID("\(accountId.rawValue):\(sendResult.id)"),
                threadId: ThreadID("\(accountId.rawValue):\(sendResult.threadId)")
            )
        }

        let thread = PigeonCore.Thread(
            id: getResult.message.threadId,
            accountId: accountId,
            gmailThreadId: gmailThreadId,
            subject: getResult.message.subject,
            snippet: getResult.message.snippet,
            lastMessageAt: getResult.message.receivedAt,
            messageCount: 1,
            isUnread: false
        )
        try await wrapStorage { try await threads.upsert([thread]) }
        try await wrapStorage { try await messages.upsert([getResult.message]) }
        try await wrapStorage { try await attachments.upsert(getResult.attachments) }

        return Result(
            messageId: getResult.message.id,
            threadId: getResult.message.threadId
        )
    }

    private static func wrapStorage(_ op: () async throws -> Void) async throws {
        do {
            try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }
}
