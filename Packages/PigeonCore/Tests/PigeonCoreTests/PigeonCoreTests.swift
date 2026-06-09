import XCTest
@testable import PigeonCore

/// Sanity check that every public type from PigeonCore is reachable.
/// If you remove a type that's referenced here, replace it or remove the
/// reference — don't let this test fail silently.
final class PigeonCoreTests: XCTestCase {
    func test_publicAPI_isReachable() {
        _ = AccountID("a")
        _ = MessageID("m")
        _ = ThreadID("t")
        _ = LabelID("l")
        _ = AttachmentID("at")
        _ = Provider.gmail
        _ = Label.LabelType.system
        _ = UserFacingError(title: "t", message: "m", recoveryAction: .retry)
        _ = SyncState.Status.success
        XCTAssertTrue(true)
    }
}
