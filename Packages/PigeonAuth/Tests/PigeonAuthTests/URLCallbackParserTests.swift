import XCTest
@testable import PigeonAuth

final class URLCallbackParserTests: XCTestCase {
    func test_parse_returnsCodeAndStateOnSuccess() throws {
        let url = URL(string: "com.verswyvel.Pigeon:/oauth-callback?code=abc123&state=xyz")!
        let result = try URLCallbackParser.parse(url, expectedState: "xyz")
        XCTAssertEqual(result, "abc123")
    }

    func test_parse_throwsStateMismatch_whenStateDiffers() {
        let url = URL(string: "com.verswyvel.Pigeon:/oauth-callback?code=abc123&state=wrong")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.stateMismatch = error else {
                return XCTFail("expected .stateMismatch, got \(error)")
            }
        }
    }

    func test_parse_throwsMissingCode_whenCodeAbsent() {
        let url = URL(string: "com.verswyvel.Pigeon:/oauth-callback?state=xyz")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.missingCodeInCallback = error else {
                return XCTFail("expected .missingCodeInCallback, got \(error)")
            }
        }
    }

    func test_parse_throwsUserCancelled_whenErrorIsAccessDenied() {
        let url = URL(string: "com.verswyvel.Pigeon:/oauth-callback?error=access_denied&state=xyz")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.userCancelled = error else {
                return XCTFail("expected .userCancelled, got \(error)")
            }
        }
    }

    func test_parse_otherErrorFallsThroughAsMissingCode() {
        let url = URL(string: "com.verswyvel.Pigeon:/oauth-callback?error=invalid_request&state=xyz")!
        XCTAssertThrowsError(try URLCallbackParser.parse(url, expectedState: "xyz")) { error in
            guard case AuthError.missingCodeInCallback = error else {
                return XCTFail("expected .missingCodeInCallback, got \(error)")
            }
        }
    }
}
