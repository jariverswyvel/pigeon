import XCTest
@testable import PigeonCore

final class ErrorsTests: XCTestCase {
    func test_userFacingError_constructWithTitleAndMessage() {
        let err = UserFacingError(
            title: "Couldn't sync inbox",
            message: "Network unavailable.",
            recoveryAction: nil
        )
        XCTAssertEqual(err.title, "Couldn't sync inbox")
        XCTAssertEqual(err.message, "Network unavailable.")
        XCTAssertNil(err.recoveryAction)
    }

    func test_userFacingError_canCarryRecoveryAction() {
        let err = UserFacingError(
            title: "Sign in required",
            message: "Your Gmail session expired.",
            recoveryAction: .reauthenticate(accountId: AccountID("acc-1"))
        )
        if case .reauthenticate(let id) = err.recoveryAction {
            XCTAssertEqual(id.rawValue, "acc-1")
        } else {
            XCTFail("Expected .reauthenticate, got \(String(describing: err.recoveryAction))")
        }
    }

    func test_pigeonError_isErrorWithUserFacingProjection() {
        struct FakeError: PigeonError {
            let userFacing: UserFacingError
        }
        let e = FakeError(userFacing: UserFacingError(
            title: "T", message: "M", recoveryAction: nil
        ))
        // Compiles as Swift.Error.
        let asError: Error = e
        XCTAssertNotNil(asError as? PigeonError)
        XCTAssertEqual((asError as? PigeonError)?.userFacing.title, "T")
    }
}
