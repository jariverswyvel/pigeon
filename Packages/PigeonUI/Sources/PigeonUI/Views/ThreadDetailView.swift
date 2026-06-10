import SwiftUI
import PigeonCore

struct ThreadDetailView: View {
    let viewModel: ThreadDetailViewModel
    @Bindable var appViewModel: AppViewModel
    let openReplyComposer: (PigeonCore.Thread, Message) -> Void

    var body: some View {
        if viewModel.messages.isEmpty {
            Text("Select a thread")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(viewModel.messages) { message in
                        MessageView(
                            message: message,
                            attachments: viewModel.attachmentsByMessageId[message.id] ?? [],
                            onReply: {
                                // Synthesize a minimal Thread snapshot — we have the
                                // message and can build the thread shape from it.
                                let thread = PigeonCore.Thread(
                                    id: message.threadId,
                                    accountId: message.accountId,
                                    gmailThreadId: String(message.threadId.rawValue.dropFirst(message.accountId.rawValue.count + 1)),
                                    subject: message.subject,
                                    snippet: message.snippet,
                                    lastMessageAt: message.receivedAt,
                                    messageCount: 1,
                                    isUnread: false
                                )
                                openReplyComposer(thread, message)
                            }
                        )
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 16)
            }
            .frame(minWidth: 480)
        }
    }
}
