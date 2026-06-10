import XCTest
import PigeonCore
@testable import PigeonUI

final class AccountAddViewModelTests: XCTestCase {
    @MainActor
    func test_start_invokesAddAccountAndSetsAddedInfo() async {
        // Swift 6: use a box for @Sendable capture
        final class BoolBox: @unchecked Sendable { var value = false }
        let addCalledBox = BoolBox()
        let vm = AccountAddViewModel(addAccount: { @Sendable in
            await MainActor.run { addCalledBox.value = true }
            return AccountAddResult(email: "u@gmail.com", historyId: "100")
        })

        await vm.start()

        XCTAssertTrue(addCalledBox.value)
        XCTAssertEqual(vm.addedEmail, "u@gmail.com")
        XCTAssertEqual(vm.addedResult?.email, "u@gmail.com")
        XCTAssertEqual(vm.addedResult?.historyId, "100")
        XCTAssertNil(vm.error)
        XCTAssertFalse(vm.isWorking)
    }

    @MainActor
    func test_start_setsErrorOnFailure() async {
        struct E: PigeonError {
            var userFacing: UserFacingError {
                UserFacingError(title: "Sign-in failed", message: "x", recoveryAction: .retry)
            }
        }
        let vm = AccountAddViewModel(addAccount: { @Sendable in
            throw E()
        })

        await vm.start()

        XCTAssertEqual(vm.error?.title, "Sign-in failed")
        XCTAssertNil(vm.addedEmail)
        XCTAssertNil(vm.addedResult)
        XCTAssertFalse(vm.isWorking)
    }

    @MainActor
    func test_start_setsIsWorkingDuringCall() async {
        let vm = AccountAddViewModel(addAccount: { @Sendable in
            try? await Task.sleep(nanoseconds: 50_000_000)
            return AccountAddResult(email: "x", historyId: "1")
        })
        let task = Task { await vm.start() }
        try? await Task.sleep(nanoseconds: 10_000_000)
        XCTAssertTrue(vm.isWorking)
        await task.value
        XCTAssertFalse(vm.isWorking)
    }
}
