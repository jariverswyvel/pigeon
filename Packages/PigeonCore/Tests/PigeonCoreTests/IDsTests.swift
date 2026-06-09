import XCTest
@testable import PigeonCore

final class IDsTests: XCTestCase {
    func test_accountID_roundTripsThroughString() {
        let id = AccountID("acc-uuid-123")
        XCTAssertEqual(id.rawValue, "acc-uuid-123")
        XCTAssertEqual(AccountID(rawValue: "acc-uuid-123"), id)
    }

    func test_messageID_distinctFromThreadID() {
        // Type system check: these MUST NOT compile if passed to the wrong slot.
        let m = MessageID("acc-1:msg-9")
        let t = ThreadID("acc-1:thr-9")
        XCTAssertEqual(m.rawValue, "acc-1:msg-9")
        XCTAssertEqual(t.rawValue, "acc-1:thr-9")
    }

    func test_allIDs_codableRoundTrip() throws {
        struct Wrapper: Codable, Equatable {
            let account: AccountID
            let message: MessageID
            let thread: ThreadID
            let label: LabelID
            let attachment: AttachmentID
        }
        let original = Wrapper(
            account: AccountID("a"),
            message: MessageID("m"),
            thread: ThreadID("t"),
            label: LabelID("l"),
            attachment: AttachmentID("att")
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Wrapper.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
