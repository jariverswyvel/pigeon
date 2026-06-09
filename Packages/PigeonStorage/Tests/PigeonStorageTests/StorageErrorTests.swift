import XCTest
import PigeonCore
@testable import PigeonStorage

final class StorageErrorTests: XCTestCase {
    func test_migrationFailed_hasUserFacingProjection() {
        let err = StorageError.migrationFailed(version: 1, underlying: "disk I/O error")
        XCTAssertEqual(err.userFacing.title, "Database error")
        XCTAssertTrue(err.userFacing.message.contains("migration"))
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_notFound_hasUserFacingProjection() {
        let err = StorageError.notFound(entity: "Account", id: "acc-1")
        XCTAssertEqual(err.userFacing.title, "Not found")
        XCTAssertTrue(err.userFacing.message.contains("Account"))
        XCTAssertTrue(err.userFacing.message.contains("acc-1"))
    }

    func test_storageError_isPigeonError() {
        let err: any PigeonError = StorageError.notFound(entity: "X", id: "y")
        XCTAssertEqual(err.userFacing.title, "Not found")
    }
}
