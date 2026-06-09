import Foundation

public enum Provider: String, Codable, Hashable, Sendable {
    case gmail
}

public struct Account: Codable, Hashable, Sendable, Identifiable {
    public let id: AccountID
    public var email: String
    public var displayName: String?
    public var provider: Provider
    public var historyId: String?
    public var lastFullSyncAt: Date?
    public var createdAt: Date

    public init(
        id: AccountID,
        email: String,
        displayName: String?,
        provider: Provider,
        historyId: String?,
        lastFullSyncAt: Date?,
        createdAt: Date
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.provider = provider
        self.historyId = historyId
        self.lastFullSyncAt = lastFullSyncAt
        self.createdAt = createdAt
    }
}
