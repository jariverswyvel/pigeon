import XCTest
@testable import PigeonCore

final class AccountTests: XCTestCase {
    func test_account_codableRoundTrip() throws {
        let original = Account(
            id: AccountID("acc-1"),
            email: "user@example.com",
            displayName: "Test User",
            provider: .gmail,
            historyId: "12345",
            lastFullSyncAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdAt: Date(timeIntervalSince1970: 1_690_000_000)
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Account.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_account_displayNameOptional() {
        let a = Account(
            id: AccountID("acc-2"),
            email: "u2@example.com",
            displayName: nil,
            provider: .gmail,
            historyId: nil,
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        XCTAssertNil(a.displayName)
        XCTAssertNil(a.historyId)
        XCTAssertNil(a.lastFullSyncAt)
    }

    func test_provider_rawValueIsStable() {
        // Persisted strings — changing these breaks existing databases.
        XCTAssertEqual(Provider.gmail.rawValue, "gmail")
    }
}
