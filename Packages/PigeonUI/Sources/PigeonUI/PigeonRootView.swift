import SwiftUI
import PigeonCore

/// The root view exposed by PigeonUI. Owned by the app target's `PigeonApp`.
/// Holds the view-model graph and routes sheet presentation.
public struct PigeonRootView: View {
    // MARK: - Dependencies (injected from App target)
    private let sidebarVM: AccountSidebarViewModel
    private let threadList: ThreadListViewModel
    private let threadDetail: ThreadDetailViewModel
    private let accountAddVMFactory: @MainActor () -> AccountAddViewModel
    private let replyComposerVMFactory: @MainActor (ReplyPrefill) -> ReplyComposerViewModel
    private let onAccountAdded: @MainActor (AccountAddResult) async -> Void

    // MARK: - State
    @State private var appVM = AppViewModel()
    @State private var addAccountVM: AccountAddViewModel?
    @State private var replyComposerVM: ReplyComposerViewModel?

    public init(
        sidebar: AccountSidebarViewModel,
        threadList: ThreadListViewModel,
        threadDetail: ThreadDetailViewModel,
        accountAddVMFactory: @escaping @MainActor () -> AccountAddViewModel,
        replyComposerVMFactory: @escaping @MainActor (ReplyPrefill) -> ReplyComposerViewModel,
        onAccountAdded: @escaping @MainActor (AccountAddResult) async -> Void
    ) {
        self.sidebarVM = sidebar
        self.threadList = threadList
        self.threadDetail = threadDetail
        self.accountAddVMFactory = accountAddVMFactory
        self.replyComposerVMFactory = replyComposerVMFactory
        self.onAccountAdded = onAccountAdded
    }

    public var body: some View {
        ContentView(
            appViewModel: appVM,
            sidebar: sidebarVM,
            threadList: threadList,
            threadDetail: threadDetail,
            openAddAccount: { addAccountVM = accountAddVMFactory() },
            openReplyComposer: { thread, message in
                let prefill = ReplyPrefill(
                    to: [message.fromAddress].compactMap { $0 },
                    cc: [],
                    subject: prefixedSubject(message.subject),
                    inReplyToMessageId: "<\(message.gmailMessageId)@gmail>",  // best-effort; real Message-ID lives in headers we discard
                    references: ["<\(message.gmailMessageId)@gmail>"],
                    gmailThreadId: thread.gmailThreadId
                )
                replyComposerVM = replyComposerVMFactory(prefill)
            }
        )
        // Sheets use `.sheet(isPresented:)` with a Bool derived from the
        // optional view-model state. The earlier `.sheet(item:)` approach
        // wrapped the VM in a struct whose `id = UUID()` was regenerated on
        // every body re-eval, which SwiftUI interprets as "this is a
        // different sheet" — and could dismiss and re-present the sheet on
        // unrelated state changes, aborting the OAuth session or the reply
        // composer mid-typing. The view-model identity itself is the source
        // of truth: setting it back to nil dismisses; non-nil presents.
        .sheet(isPresented: Binding<Bool>(
            get: { addAccountVM != nil },
            set: { if !$0 { addAccountVM = nil } }
        )) {
            if let vm = addAccountVM {
                AccountAddSheet(
                    viewModel: vm,
                    onComplete: { result in
                        Task { await onAccountAdded(result) }
                        addAccountVM = nil
                    },
                    onCancel: { addAccountVM = nil }
                )
            }
        }
        .sheet(isPresented: Binding<Bool>(
            get: { replyComposerVM != nil },
            set: { if !$0 { replyComposerVM = nil } }
        )) {
            if let vm = replyComposerVM {
                ReplyComposerSheet(
                    viewModel: vm,
                    onDismiss: { replyComposerVM = nil }
                )
            }
        }
    }

    private func prefixedSubject(_ original: String?) -> String {
        let s = original ?? ""
        if s.lowercased().hasPrefix("re:") { return s }
        return "Re: \(s)"
    }
}

