import XCTest
import PigeonCore
@testable import PigeonGmail

final class GmailErrorTests: XCTestCase {
    func test_httpError_hasUserFacingProjection() {
        let err = GmailError.httpError(status: 500, body: "internal")
        XCTAssertEqual(err.userFacing.title, "Gmail error")
        XCTAssertTrue(err.userFacing.message.contains("500"))
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_unauthorized_suggestsRetry() {
        let err = GmailError.unauthorized
        XCTAssertEqual(err.userFacing.title, "Sign-in required")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_rateLimited_hasUserFacingProjection() {
        let err = GmailError.rateLimited
        XCTAssertEqual(err.userFacing.title, "Gmail rate-limited")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_parseFailed_carriesDetail() {
        let err = GmailError.parseFailed(detail: "missing payload")
        XCTAssertEqual(err.userFacing.title, "Couldn't read mail")
        XCTAssertTrue(err.userFacing.message.contains("missing payload"))
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_historyExpired_hasUserFacingProjection() {
        let err = GmailError.historyExpired
        XCTAssertEqual(err.userFacing.title, "Inbox needs a full refresh")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_gmailError_isPigeonError() {
        let err: any PigeonError = GmailError.unauthorized
        XCTAssertEqual(err.userFacing.title, "Sign-in required")
    }
}
