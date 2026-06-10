import SwiftUI
import PigeonCore
import PigeonSync

public struct ContentView: View {
    @State private var appVM: AppViewModel
    private let sidebarVM: AccountSidebarViewModel
    private let threadList: ThreadListViewModel
    private let threadDetail: ThreadDetailViewModel
    private let openAddAccount: () -> Void
    private let openReplyComposer: (PigeonCore.Thread, Message) -> Void

    public init(
        appViewModel: AppViewModel,
        sidebar: AccountSidebarViewModel,
        threadList: ThreadListViewModel,
        threadDetail: ThreadDetailViewModel,
        openAddAccount: @escaping () -> Void,
        openReplyComposer: @escaping (PigeonCore.Thread, Message) -> Void
    ) {
        self._appVM = State(initialValue: appViewModel)
        self.sidebarVM = sidebar
        self.threadList = threadList
        self.threadDetail = threadDetail
        self.openAddAccount = openAddAccount
        self.openReplyComposer = openReplyComposer
    }

    public var body: some View {
        NavigationSplitView {
            AccountSidebar(
                viewModel: sidebarVM,
                appViewModel: appVM,
                onAddAccount: openAddAccount
            )
        } content: {
            ThreadList(
                viewModel: threadList,
                appViewModel: appVM
            )
            .onChange(of: appVM.selectedAccountId) { _, _ in Task { await reloadThreads() } }
            .onChange(of: appVM.selectedLabelId) { _, _ in Task { await reloadThreads() } }
        } detail: {
            ThreadDetailView(
                viewModel: threadDetail,
                appViewModel: appVM,
                openReplyComposer: openReplyComposer
            )
            .onChange(of: appVM.selectedThreadId) { _, _ in Task { await reloadDetail() } }
        }
        .task {
            try? await sidebarVM.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigeonAccountListChanged)) { _ in
            Task { try? await sidebarVM.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigeonNewMessagesArrived)) { _ in
            Task {
                try? await sidebarVM.refresh()
                await reloadThreads()
            }
        }
    }

    private func reloadThreads() async {
        guard let acc = appVM.selectedAccountId, let lab = appVM.selectedLabelId else {
            threadList.clear()
            return
        }
        try? await threadList.load(accountId: acc, labelId: lab)
    }

    private func reloadDetail() async {
        guard let tid = appVM.selectedThreadId else {
            threadDetail.clear()
            return
        }
        try? await threadDetail.load(threadId: tid)
        await threadDetail.markAsReadOnAppear(threadId: tid)
    }
}
