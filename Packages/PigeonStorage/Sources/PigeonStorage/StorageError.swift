import Foundation
import PigeonCore

public enum StorageError: PigeonError {
    case migrationFailed(version: Int, underlying: String)
    case notFound(entity: String, id: String)
    case constraintViolation(detail: String)
    case other(underlying: String)

    public var userFacing: UserFacingError {
        switch self {
        case .migrationFailed(let v, _):
            return UserFacingError(
                title: "Database error",
                message: "A database migration to version \(v) failed.",
                recoveryAction: nil
            )
        case .notFound(let entity, let id):
            return UserFacingError(
                title: "Not found",
                message: "\(entity) with id \(id) does not exist.",
                recoveryAction: nil
            )
        case .constraintViolation(let detail):
            return UserFacingError(
                title: "Database constraint failed",
                message: detail,
                recoveryAction: nil
            )
        case .other(let underlying):
            return UserFacingError(
                title: "Database error",
                message: underlying,
                recoveryAction: nil
            )
        }
    }
}
