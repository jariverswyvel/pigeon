import XCTest
import PigeonCore
@testable import PigeonUI

final class ReplyComposerViewModelTests: XCTestCase {
    @MainActor
    func test_initialState_isEmpty() {
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["other@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { _ in })
        XCTAssertEqual(vm.to, "other@x.com")
        XCTAssertEqual(vm.subject, "Re: Hi")
        XCTAssertEqual(vm.body, "")
        XCTAssertFalse(vm.isSending)
        XCTAssertNil(vm.error)
    }

    @MainActor
    func test_send_invokesClosureWithDraft() async {
        // Swift 6: use a box for @Sendable capture
        final class DraftBox: @unchecked Sendable { var value: ReplyComposerViewModel.Draft? }
        let box = DraftBox()
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["a@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { @Sendable draft in await MainActor.run { box.value = draft } })

        vm.body = "Hi back"
        await vm.send()

        XCTAssertEqual(box.value?.to, ["a@x.com"])
        XCTAssertEqual(box.value?.body, "Hi back")
        XCTAssertEqual(box.value?.subject, "Re: Hi")
        XCTAssertEqual(box.value?.gmailThreadId, "thr-1")
        XCTAssertFalse(vm.isSending)
    }

    @MainActor
    func test_send_setsIsSendingDuring() async {
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["a@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { _ in
            try? await Task.sleep(nanoseconds: 50_000_000)
        })

        let sendTask = Task { await vm.send() }
        // Brief delay to let send start.
        try? await Task.sleep(nanoseconds: 10_000_000)
        XCTAssertTrue(vm.isSending)
        await sendTask.value
        XCTAssertFalse(vm.isSending)
    }

    @MainActor
    func test_send_capturesErrorOnFailure() async {
        struct E: PigeonError {
            var userFacing: UserFacingError {
                UserFacingError(title: "Send failed", message: "boom", recoveryAction: .retry)
            }
        }
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["a@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { _ in throw E() })

        await vm.send()
        XCTAssertEqual(vm.error?.title, "Send failed")
        XCTAssertFalse(vm.isSending)
    }

    @MainActor
    func test_send_parsesCommaSeparatedToAndCc() async {
        final class DraftBox: @unchecked Sendable { var value: ReplyComposerViewModel.Draft? }
        let box = DraftBox()
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: [], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { @Sendable d in await MainActor.run { box.value = d } })
        vm.to = "a@x.com, b@x.com"
        vm.cc = "c@x.com"
        vm.body = "Hi"
        await vm.send()
        XCTAssertEqual(box.value?.to, ["a@x.com", "b@x.com"])
        XCTAssertEqual(box.value?.cc, ["c@x.com"])
    }
}
