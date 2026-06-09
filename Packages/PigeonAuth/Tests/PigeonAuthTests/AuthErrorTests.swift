import XCTest
import PigeonCore
@testable import PigeonAuth

final class AuthErrorTests: XCTestCase {
    func test_userCancelled_hasUserFacingProjection() {
        let err = AuthError.userCancelled
        XCTAssertEqual(err.userFacing.title, "Sign-in cancelled")
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_stateMismatch_hasUserFacingProjection() {
        let err = AuthError.stateMismatch
        XCTAssertEqual(err.userFacing.title, "Sign-in failed")
        XCTAssertTrue(err.userFacing.message.contains("security"))
    }

    func test_tokenExchangeFailed_carriesUnderlyingMessage() {
        let err = AuthError.tokenExchangeFailed(status: 400, body: "invalid_grant")
        XCTAssertEqual(err.userFacing.title, "Sign-in failed")
        XCTAssertTrue(err.userFacing.message.contains("400"))
    }

    func test_refreshFailed_suggestsReauth() {
        let err = AuthError.refreshFailed(accountId: "acc-1")
        if case .reauthenticate(let id) = err.userFacing.recoveryAction {
            XCTAssertEqual(id.rawValue, "acc-1")
        } else {
            XCTFail("expected .reauthenticate, got \(String(describing: err.userFacing.recoveryAction))")
        }
    }

    func test_keychainAccessFailed_hasUserFacingProjection() {
        let err = AuthError.keychainAccessFailed(detail: "errSecAuthFailed")
        XCTAssertEqual(err.userFacing.title, "Keychain error")
        XCTAssertTrue(err.userFacing.message.contains("errSecAuthFailed"))
    }

    func test_authError_isPigeonError() {
        let err: any PigeonError = AuthError.userCancelled
        XCTAssertEqual(err.userFacing.title, "Sign-in cancelled")
    }
}
