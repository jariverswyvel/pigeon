import SwiftUI
import PigeonCore

struct ThreadList: View {
    let viewModel: ThreadListViewModel
    @Bindable var appViewModel: AppViewModel

    var body: some View {
        List(viewModel.threads, selection: $appViewModel.selectedThreadId) { thread in
            ThreadRow(thread: thread)
                .tag(thread.id as ThreadID?)
        }
        .listStyle(.inset)
        .frame(minWidth: 320)
    }
}

private struct ThreadRow: View {
    let thread: PigeonCore.Thread

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(thread.subject ?? "(no subject)")
                    .font(.body)
                    .fontWeight(thread.isUnread ? .semibold : .regular)
                Spacer()
                Text(thread.lastMessageAt.formatted(.relative(presentation: .numeric)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let snippet = thread.snippet, !snippet.isEmpty {
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}
