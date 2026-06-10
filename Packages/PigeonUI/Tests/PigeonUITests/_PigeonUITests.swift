import XCTest
import SwiftUI
import PigeonCore
@testable import PigeonUI

final class _PigeonUITests: XCTestCase {
    @MainActor
    func test_rootView_isConstructible() throws {
        let storage = try UITestStorage()
        // Verify the full PigeonRootView can be constructed with its real init signature.
        _ = PigeonRootView(
            sidebar: AccountSidebarViewModel(accounts: storage.accounts, labels: storage.labels),
            threadList: ThreadListViewModel(threads: storage.threads),
            threadDetail: ThreadDetailViewModel(
                messages: storage.messages,
                attachments: storage.attachments,
                markAsRead: { _ in }
            ),
            accountAddVMFactory: { AccountAddViewModel(addAccount: { AccountAddResult(email: "", historyId: "") }) },
            replyComposerVMFactory: { prefill in ReplyComposerViewModel(prefill: prefill, send: { _ in }) },
            onAccountAdded: { _ in }
        )
        XCTAssertTrue(true)
    }
}
