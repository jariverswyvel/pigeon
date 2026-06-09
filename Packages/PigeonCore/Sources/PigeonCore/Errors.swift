import Foundation

/// A presentation-layer error description. Lower layers wrap their own errors
/// in `UserFacingError` (via the `PigeonError` protocol) before the UI sees them.
public struct UserFacingError: Hashable, Sendable {
    public let title: String
    public let message: String
    public let recoveryAction: RecoveryAction?

    public init(title: String, message: String, recoveryAction: RecoveryAction?) {
        self.title = title
        self.message = message
        self.recoveryAction = recoveryAction
    }

    public enum RecoveryAction: Hashable, Sendable {
        case retry
        case reauthenticate(accountId: AccountID)
        case openSettings
    }
}

/// Adopted by every package-specific error type. Guarantees a UI projection.
public protocol PigeonError: Error, Sendable {
    var userFacing: UserFacingError { get }
}
