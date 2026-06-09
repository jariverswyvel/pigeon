import Foundation
import PigeonCore
import PigeonGmail

public enum IncrementalSync {
    public struct Result: Sendable {
        public let newMessageIds: [MessageID]
    }

    public static func run(
        accountId: AccountID,
        accountEmail: String,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        labels: any LabelRepository,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository,
        syncState: any SyncStateRepository
    ) async throws -> Result {
        let accessToken: String
        do {
            accessToken = try await tokens.accessToken(forEmail: accountEmail)
        } catch {
            throw SyncError.authFailed(accountId: accountId)
        }

        guard let state = try await wrapStorageReturning({ try await syncState.get(accountId: accountId) }),
              let startHistoryId = state.lastHistoryId else {
            throw SyncError.configurationMissing(reason: "no last_history_id for account \(accountId.rawValue) — run InitialSync first")
        }

        var pageToken: String? = nil
        var newMessageIds: [MessageID] = []
        var latestHistoryId: String? = startHistoryId

        repeat {
            let page: HistoryListEndpoint.Page
            do {
                page = try await gmail.historyList.list(
                    accessToken: accessToken,
                    startHistoryId: startHistoryId,
                    pageToken: pageToken
                )
            } catch let gmailError as GmailError {
                if case .historyExpired = gmailError {
                    throw SyncError.historyExpired(accountId: accountId)
                }
                throw SyncError.apiError(detail: "history.list: \(gmailError)")
            } catch {
                throw SyncError.apiError(detail: "history.list: \(error)")
            }

            let labelList = try await wrapStorageReturning({
                try await labels.all(accountId: accountId)
            })
            let labelIdByGmailId: [String: LabelID] = Dictionary(
                uniqueKeysWithValues: labelList.map { ($0.gmailLabelId, $0.id) }
            )

            for delta in page.deltas {
                switch delta {
                case .messageAdded(let id, _, _):
                    let result: MessagesGetEndpoint.Result
                    do {
                        result = try await gmail.messagesGet.get(
                            accessToken: accessToken,
                            accountId: accountId,
                            gmailMessageId: id
                        )
                    } catch {
                        throw SyncError.apiError(detail: "messages.get \(id): \(error)")
                    }
                    try await persistNewMessage(
                        result, labelIdByGmailId: labelIdByGmailId, accountId: accountId,
                        threads: threads, messages: messages, attachments: attachments
                    )
                    newMessageIds.append(result.message.id)

                case .messageDeleted(let id):
                    try await wrapStorage {
                        try await messages.delete(id: MessageID("\(accountId.rawValue):\(id)"))
                    }

                case .labelsAdded(let messageId, let gmailLabelIds):
                    let labelIds = Set(gmailLabelIds.compactMap { labelIdByGmailId[$0] })
                    if !labelIds.isEmpty {
                        try await wrapStorage {
                            try await messages.addLabels(
                                messageId: MessageID("\(accountId.rawValue):\(messageId)"),
                                labelIds: labelIds
                            )
                        }
                    }

                case .labelsRemoved(let messageId, let gmailLabelIds):
                    let labelIds = Set(gmailLabelIds.compactMap { labelIdByGmailId[$0] })
                    if !labelIds.isEmpty {
                        try await wrapStorage {
                            try await messages.removeLabels(
                                messageId: MessageID("\(accountId.rawValue):\(messageId)"),
                                labelIds: labelIds
                            )
                        }
                    }
                }
            }

            latestHistoryId = page.historyId ?? latestHistoryId
            pageToken = page.nextPageToken
        } while pageToken != nil

        try await wrapStorage {
            try await syncState.upsert(SyncState(
                accountId: accountId,
                lastHistoryId: latestHistoryId,
                lastSyncAt: Date(),
                lastSyncStatus: .success,
                lastSyncError: nil
            ))
        }

        return Result(newMessageIds: newMessageIds)
    }

    private static func persistNewMessage(
        _ result: MessagesGetEndpoint.Result,
        labelIdByGmailId: [String: LabelID],
        accountId: AccountID,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository
    ) async throws {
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
