import Foundation
import PigeonCore

public enum AuthError: PigeonError {
    case userCancelled
    case stateMismatch
    case missingCodeInCallback
    case tokenExchangeFailed(status: Int, body: String)
    case refreshFailed(accountId: String)
    case keychainAccessFailed(detail: String)
    case profileFetchFailed(status: Int, body: String)
    case configurationMissing(reason: String)

    public var userFacing: UserFacingError {
        switch self {
        case .userCancelled:
            return UserFacingError(
                title: "Sign-in cancelled",
                message: "You cancelled the sign-in flow.",
                recoveryAction: nil
            )
        case .stateMismatch:
            return UserFacingError(
                title: "Sign-in failed",
                message: "The sign-in response failed a security check. Please try again.",
                recoveryAction: .retry
            )
        case .missingCodeInCallback:
            return UserFacingError(
                title: "Sign-in failed",
                message: "The sign-in response was malformed. Please try again.",
                recoveryAction: .retry
            )
        case .tokenExchangeFailed(let status, _):
            return UserFacingError(
                title: "Sign-in failed",
                message: "Google rejected the sign-in (HTTP \(status)). Please try again.",
                recoveryAction: .retry
            )
        case .refreshFailed(let accountId):
            return UserFacingError(
                title: "Re-authentication required",
                message: "Your Gmail session expired. Please sign in again.",
                recoveryAction: .reauthenticate(accountId: AccountID(accountId))
            )
        case .keychainAccessFailed(let detail):
            return UserFacingError(
                title: "Keychain error",
                message: "Could not access the Keychain (\(detail)).",
                recoveryAction: nil
            )
        case .profileFetchFailed(let status, _):
            return UserFacingError(
                title: "Couldn't load account info",
                message: "Google returned HTTP \(status) when fetching your profile.",
                recoveryAction: .retry
            )
        case .configurationMissing(let reason):
            return UserFacingError(
                title: "Configuration error",
                message: "Sign-in is not configured: \(reason).",
                recoveryAction: .openSettings
            )
        }
    }
}
