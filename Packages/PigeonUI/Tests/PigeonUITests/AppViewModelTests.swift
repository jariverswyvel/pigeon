import XCTest
import PigeonCore
@testable import PigeonUI

final class AppViewModelTests: XCTestCase {
    @MainActor
    func test_initialState_hasNoSelection() {
        let vm = AppViewModel()
        XCTAssertNil(vm.selectedAccountId)
        XCTAssertNil(vm.selectedLabelId)
        XCTAssertNil(vm.selectedThreadId)
    }

    @MainActor
    func test_selectAccount_setsAccountAndDefaultsLabelToInboxClearsThread() {
        let vm = AppViewModel()
        vm.selectAccount(AccountID("acc-1"))
        XCTAssertEqual(vm.selectedAccountId, AccountID("acc-1"))
        XCTAssertEqual(vm.selectedLabelId, LabelID("acc-1:INBOX"))
        XCTAssertNil(vm.selectedThreadId)
    }

    @MainActor
    func test_selectLabel_clearsThread() {
        let vm = AppViewModel()
        vm.selectAccount(AccountID("acc-1"))
        vm.selectThread(ThreadID("acc-1:thr-1"))
        XCTAssertNotNil(vm.selectedThreadId)

        vm.selectLabel(LabelID("acc-1:STARRED"))
        XCTAssertEqual(vm.selectedLabelId, LabelID("acc-1:STARRED"))
        XCTAssertNil(vm.selectedThreadId)
    }

    @MainActor
    func test_selectThread_setsThreadId() {
        let vm = AppViewModel()
        vm.selectThread(ThreadID("acc-1:thr-7"))
        XCTAssertEqual(vm.selectedThreadId, ThreadID("acc-1:thr-7"))
    }
}
