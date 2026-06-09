import Foundation
import PigeonCore
import PigeonGmail

public enum InitialSync {
    /// Run a full inbox sync for one account. Idempotent — safe to re-run.
    public static func run(
        accountId: AccountID,
        accountEmail: String,
        seedHistoryId: String?,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        accounts: any AccountRepository,
        labels: any LabelRepository,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository,
        syncState: any SyncStateRepository,
        pageSize: Int = 100
    ) async throws {
        do {
            let accessToken: String
            do {
                accessToken = try await tokens.accessToken(forEmail: accountEmail)
            } catch {
                throw SyncError.authFailed(accountId: accountId)
            }

            let labelList: [Label]
            do {
                labelList = try await gmail.labels.list(accessToken: accessToken, accountId: accountId)
            } catch {
                throw SyncError.apiError(detail: "labels.list: \(error)")
            }
            try await wrapStorage { try await labels.upsert(labelList) }

            var allRefs: [MessagesListEndpoint.MessageReference] = []
            var pageToken: String? = nil
            repeat {
                let page: MessagesListEndpoint.Page
                do {
                    page = try await gmail.messagesList.list(
                        accessToken: accessToken,
                        query: "in:inbox",
                        pageToken: pageToken,
                        maxResults: pageSize
                    )
                } catch {
                    throw SyncError.apiError(detail: "messages.list: \(error)")
                }
                allRefs.append(contentsOf: page.references)
                pageToken = page.nextPageToken
            } while pageToken != nil

            for ref in allRefs {
                let result: MessagesGetEndpoint.Result
                do {
                    result = try await gmail.messagesGet.get(
                        accessToken: accessToken,
                        accountId: accountId,
                        gmailMessageId: ref.id
                    )
                } catch {
                    throw SyncError.apiError(detail: "messages.get \(ref.id): \(error)")
                }
                try await persist(
                    result, labelList: labelList, accountId: accountId,
                    threads: threads, messages: messages, attachments: attachments
                )
            }

            try await wrapStorage {
                try await syncState.upsert(SyncState(
                    accountId: accountId,
                    lastHistoryId: seedHistoryId,
                    lastSyncAt: Date(),
                    lastSyncStatus: .success,
                    lastSyncError: nil
                ))
            }

            if var account = try await wrapStorageReturning({ try await accounts.get(id: accountId) }) {
                account.lastFullSyncAt = Date()
                try await wrapStorage { try await accounts.update(account) }
            }
        } catch let error as SyncError {
            _ = try? await syncState.upsert(SyncState(
                accountId: accountId,
                lastHistoryId: seedHistoryId,
                lastSyncAt: Date(),
                lastSyncStatus: .error,
                lastSyncError: "\(error.userFacing.message)"
            ))
            throw error
        }
    }

    private static func persist(
        _ result: MessagesGetEndpoint.Result,
        labelList: [Label],
        accountId: AccountID,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository
    ) async throws {
        let labelIdByGmailId: [String: LabelID] = Dictionary(
            uniqueKeysWithValues: labelList.map { ($0.gmailLabelId, $0.id) }
        )

        let thread = PigeonCore.Thread(
            id: result.message.threadId,
            accountId: accountId,
            gmailThreadId: String(result.message.threadId.rawValue.dropFirst(accountId.rawValue.count + 1)),
            subject: result.message.subject,
            snippet: result.message.snippet,
            lastMessageAt: result.message.receivedAt,
            messageCount: 1,
            isUnread: !result.message.isRead
        )

        try await wrapStorage { try await threads.upsert([thread]) }
        try await wrapStorage { try await messages.upsert([result.message]) }
        try await wrapStorage { try await attachments.upsert(result.attachments) }

        var labelIdsToAttach: Set<LabelID> = []
        if let inbox = labelIdByGmailId["INBOX"] {
            labelIdsToAttach.insert(inbox)
        }
        if result.message.isStarred, let starred = labelIdByGmailId["STARRED"] {
            labelIdsToAttach.insert(starred)
        }
        try await wrapStorage {
            try await messages.setLabels(messageId: result.message.id, labelIds: labelIdsToAttach)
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
