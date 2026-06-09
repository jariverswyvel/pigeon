import Foundation
import PigeonCore

public enum GmailError: PigeonError {
    case httpError(status: Int, body: String)
    case unauthorized                              // HTTP 401 — token refresh needed
    case rateLimited                               // HTTP 429
    case parseFailed(detail: String)               // JSON or payload malformed
    case historyExpired                            // HTTP 404 from history.list — fall back to full sync
    case configurationMissing(reason: String)

    public var userFacing: UserFacingError {
        switch self {
        case .httpError(let status, _):
            return UserFacingError(
                title: "Gmail error",
                message: "Gmail returned HTTP \(status). Please try again.",
                recoveryAction: .retry
            )
        case .unauthorized:
            return UserFacingError(
                title: "Sign-in required",
                message: "Your Gmail session expired. Please sign in again.",
                recoveryAction: .retry
            )
        case .rateLimited:
            return UserFacingError(
                title: "Gmail rate-limited",
                message: "Too many requests to Gmail. Pausing briefly.",
                recoveryAction: .retry
            )
        case .parseFailed(let detail):
            return UserFacingError(
                title: "Couldn't read mail",
                message: "Pigeon could not parse the Gmail response (\(detail)).",
                recoveryAction: nil
            )
        case .historyExpired:
            return UserFacingError(
                title: "Inbox needs a full refresh",
                message: "Your inbox has been idle long enough that we need to refetch from scratch.",
                recoveryAction: .retry
            )
        case .configurationMissing(let reason):
            return UserFacingError(
                title: "Gmail not configured",
                message: reason,
                recoveryAction: .openSettings
            )
        }
    }
}
