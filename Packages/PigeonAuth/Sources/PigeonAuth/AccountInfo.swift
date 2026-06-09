import Foundation

/// A subset of Gmail's `users.getProfile` response we care about.
public struct AccountInfo: Codable, Hashable, Sendable {
    public let email: String
    public let historyId: String

    public init(email: String, historyId: String) {
        self.email = email
        self.historyId = historyId
    }
}
