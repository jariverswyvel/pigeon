import Foundation
import PigeonCore
import PigeonGmail

public enum MarkAsRead {
    public static func run(
        threadId: ThreadID,
        accountEmail: String,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        messages: any MessageRepository
    ) async throws {
        let allMessages = try await wrapStorageReturning {
            try await messages.list(threadId: threadId)
        }
        let unread = allMessages.filter { !$0.isRead }
        guard !unread.isEmpty else { return }

        let accessToken: String
        do {
            accessToken = try await tokens.accessToken(forEmail: accountEmail)
        } catch {
            throw SyncError.markAsReadFailed(detail: "auth: \(error)")
        }

        for message in unread {
            do {
                try await gmail.messagesModify.modify(
                    accessToken: accessToken,
                    gmailMessageId: message.gmailMessageId,
                    addLabelIds: [],
                    removeLabelIds: ["UNREAD"]
                )
            } catch {
                throw SyncError.markAsReadFailed(detail: "modify \(message.gmailMessageId): \(error)")
            }

            try await wrapStorage {
                try await messages.setRead(messageId: message.id, isRead: true)
            }
        }
    }

    private static func wrapStorage(_ op: () async throws -> Void) async throws {
        do {
            try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }

    private static func wrapStorageReturning<T>(_ op: () async throws -> T) async throws -> T {
        do {
            return try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }
}
