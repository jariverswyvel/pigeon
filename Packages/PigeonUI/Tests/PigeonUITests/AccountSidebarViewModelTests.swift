import XCTest
import PigeonCore
@testable import PigeonUI

final class AccountSidebarViewModelTests: XCTestCase {
    @MainActor
    func test_loadsAccountsAndLabels() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        try await storage.seedInboxLabel(forAccount: accountId)

        let vm = AccountSidebarViewModel(
            accounts: storage.accounts,
            labels: storage.labels
        )
        try await vm.refresh()

        XCTAssertEqual(vm.accounts.count, 1)
        XCTAssertEqual(vm.accounts.first?.email, "user@gmail.com")
        XCTAssertEqual(vm.labels(forAccountId: accountId).count, 1)
        XCTAssertEqual(vm.labels(forAccountId: accountId).first?.gmailLabelId, "INBOX")
    }

    @MainActor
    func test_labels_returnsEmptyForUnknownAccount() async throws {
        let storage = try UITestStorage()
        let vm = AccountSidebarViewModel(accounts: storage.accounts, labels: storage.labels)
        try await vm.refresh()

        XCTAssertEqual(vm.labels(forAccountId: AccountID("nope")), [])
    }

    @MainActor
    func test_refresh_pullsLatest() async throws {
        let storage = try UITestStorage()
        let vm = AccountSidebarViewModel(accounts: storage.accounts, labels: storage.labels)

        try await vm.refresh()
        XCTAssertEqual(vm.accounts.count, 0)

        _ = try await storage.seedAccount()
        try await vm.refresh()
        XCTAssertEqual(vm.accounts.count, 1)
    }
}
