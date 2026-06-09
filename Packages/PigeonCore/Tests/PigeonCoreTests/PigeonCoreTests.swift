import XCTest
@testable import PigeonCore

final class PigeonCoreTests: XCTestCase {
    func test_version_isStableString() {
        XCTAssertEqual(PigeonCore.version, "0.1.0")
    }
}
