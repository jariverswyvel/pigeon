import Foundation

// Live-query results are exposed as `AsyncStream<T>`. Each new element is
// the current snapshot of the query result; consumers iterate to get
// updates. Cancelling the stream cancels the underlying observation.
//
// Repository methods that observe state return `AsyncStream<...>` directly,
// not a custom protocol — this avoids fragile AsyncSequence existentials
// under Swift 6 strict concurrency.

public protocol AccountRepository: Sendable {
    func all() async throws -> [Account]
    func observe() -> AsyncStream<[Account]>
    func get(id: AccountID) async throws -> Account?
    func insert(_ account: Account) async throws
    func update(_ account: Account) async throws
    func delete(id: AccountID) async throws
}

public protocol LabelRepository: Sendable {
    func all(accountId: AccountID) async throws -> [Label]
    func observe(accountId: AccountID) -> AsyncStream<[Label]>
    func upsert(_ labels: [Label]) async throws
    func deleteAll(accountId: AccountID) async throws
}

public protocol ThreadRepository: Sendable {
    func list(accountId: AccountID, labelId: LabelID, limit: Int)
        async throws -> [Thread]
    func observe(accountId: AccountID, labelId: LabelID, limit: Int)
        -> AsyncStream<[Thread]>
    func get(id: ThreadID) async throws -> Thread?
    func upsert(_ threads: [Thread]) async throws
    func delete(id: ThreadID) async throws
}

public protocol MessageRepository: Sendable {
    func list(threadId: ThreadID) async throws -> [Message]
    func observe(threadId: ThreadID) -> AsyncStream<[Message]>
    func get(id: MessageID) async throws -> Message?
    func upsert(_ messages: [Message]) async throws
    func setRead(messageId: MessageID, isRead: Bool) async throws
    func setLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws
    func addLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws
    func removeLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws
    func delete(id: MessageID) async throws
}

public protocol AttachmentRepository: Sendable {
    func list(messageId: MessageID) async throws -> [Attachment]
    func upsert(_ attachments: [Attachment]) async throws
    func setLocalPath(id: AttachmentID, localPath: String?) async throws
}

public struct SyncState: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Hashable, Sendable {
        case success
        case error
        case inProgress
    }

    public var accountId: AccountID
    public var lastHistoryId: String?
    public var lastSyncAt: Date?
    public var lastSyncStatus: Status?
    public var lastSyncError: String?

    public init(
        accountId: AccountID,
        lastHistoryId: String?,
        lastSyncAt: Date?,
        lastSyncStatus: Status?,
        lastSyncError: String?
    ) {
        self.accountId = accountId
        self.lastHistoryId = lastHistoryId
        self.lastSyncAt = lastSyncAt
        self.lastSyncStatus = lastSyncStatus
        self.lastSyncError = lastSyncError
    }
}

public protocol SyncStateRepository: Sendable {
    func get(accountId: AccountID) async throws -> SyncState?
    func upsert(_ state: SyncState) async throws
}
