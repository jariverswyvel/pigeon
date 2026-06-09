import XCTest
import PigeonCore
@testable import PigeonSync

final class SyncErrorTests: XCTestCase {
    func test_authFailed_suggestsReauthForAccountId() {
        let err = SyncError.authFailed(accountId: AccountID("acc-1"))
        if case .reauthenticate(let id) = err.userFacing.recoveryAction {
            XCTAssertEqual(id.rawValue, "acc-1")
        } else {
            XCTFail("expected .reauthenticate, got \(String(describing: err.userFacing.recoveryAction))")
        }
    }

    func test_apiError_hasUserFacingProjection() {
        let err = SyncError.apiError(detail: "HTTP 503")
        XCTAssertEqual(err.userFacing.title, "Sync error")
        XCTAssertTrue(err.userFacing.message.contains("HTTP 503"))
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_storageError_hasUserFacingProjection() {
        let err = SyncError.storageError(detail: "disk full")
        XCTAssertEqual(err.userFacing.title, "Sync error")
        XCTAssertTrue(err.userFacing.message.contains("disk full"))
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_sendFailed_hasUserFacingProjection() {
        let err = SyncError.sendFailed(detail: "couldn't reach Gmail")
        XCTAssertEqual(err.userFacing.title, "Couldn't send reply")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_syncError_isPigeonError() {
        let err: any PigeonError = SyncError.apiError(detail: "boom")
        XCTAssertEqual(err.userFacing.title, "Sync error")
    }
}
