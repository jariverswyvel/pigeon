import Foundation
import PigeonCore

public enum SyncError: PigeonError {
    case authFailed(accountId: AccountID)
    case apiError(detail: String)
    case storageError(detail: String)
    case sendFailed(detail: String)
    case markAsReadFailed(detail: String)
    case historyExpired(accountId: AccountID)
    case configurationMissing(reason: String)

    public var userFacing: UserFacingError {
        switch self {
        case .authFailed(let accountId):
            return UserFacingError(
                title: "Re-authentication required",
                message: "Pigeon couldn't refresh your Gmail session. Please sign in again.",
                recoveryAction: .reauthenticate(accountId: accountId)
            )
        case .apiError(let detail):
            return UserFacingError(
                title: "Sync error",
                message: "Gmail returned an error: \(detail).",
                recoveryAction: .retry
            )
        case .storageError(let detail):
            return UserFacingError(
                title: "Sync error",
                message: "Pigeon couldn't write to its local database: \(detail).",
                recoveryAction: nil
            )
        case .sendFailed(let detail):
            return UserFacingError(
                title: "Couldn't send reply",
                message: "Gmail rejected the reply: \(detail).",
                recoveryAction: .retry
            )
        case .markAsReadFailed(let detail):
            return UserFacingError(
                title: "Couldn't update message state",
                message: "Marking the message as read failed: \(detail).",
                recoveryAction: .retry
            )
        case .historyExpired(let accountId):
            return UserFacingError(
                title: "Inbox needs a full refresh",
                message: "Pigeon will refetch your inbox.",
                recoveryAction: .reauthenticate(accountId: accountId)
            )
        case .configurationMissing(let reason):
            return UserFacingError(
                title: "Sync not configured",
                message: reason,
                recoveryAction: .openSettings
            )
        }
    }
}
