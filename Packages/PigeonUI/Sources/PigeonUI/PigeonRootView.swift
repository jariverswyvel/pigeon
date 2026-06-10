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
        .sheet(item: Binding<AccountAddPresentation?>(
            get: { addAccountVM.map(AccountAddPresentation.init) },
            set: { if $0 == nil { addAccountVM = nil } }
        )) { presentation in
            AccountAddSheet(
                viewModel: presentation.viewModel,
                onComplete: { result in
                    Task { await onAccountAdded(result) }
                    addAccountVM = nil
                },
                onCancel: { addAccountVM = nil }
            )
        }
        .sheet(item: Binding<ReplyComposerPresentation?>(
            get: { replyComposerVM.map(ReplyComposerPresentation.init) },
            set: { if $0 == nil { replyComposerVM = nil } }
        )) { presentation in
            ReplyComposerSheet(
                viewModel: presentation.viewModel,
                onDismiss: { replyComposerVM = nil }
            )
        }
    }

    private func prefixedSubject(_ original: String?) -> String {
        let s = original ?? ""
        if s.lowercased().hasPrefix("re:") { return s }
        return "Re: \(s)"
    }
}

// MARK: - Identifiable wrappers for .sheet(item:)

private struct AccountAddPresentation: Identifiable {
    let id = UUID()
    let viewModel: AccountAddViewModel
}

private struct ReplyComposerPresentation: Identifiable {
    let id = UUID()
    let viewModel: ReplyComposerViewModel
}
