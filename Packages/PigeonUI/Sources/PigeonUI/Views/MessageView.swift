import SwiftUI
import PigeonCore

struct MessageView: View {
    let message: Message
    let attachments: [Attachment]
    let onReply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            VStack(alignment: .leading, spacing: 2) {
                if let subject = message.subject {
                    Text(subject).font(.title3).fontWeight(.semibold)
                }
                HStack {
                    Text(senderLine).font(.subheadline)
                    Spacer()
                    Text(message.receivedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !message.toAddresses.isEmpty {
                    Text("To: \(message.toAddresses.joined(separator: ", "))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Body
            if let html = message.bodyHtml, !html.isEmpty {
                HTMLBodyView(html: html)
                    .frame(minHeight: 200)
            } else if let text = message.bodyText, !text.isEmpty {
                Text(text)
                    .textSelection(.enabled)
            } else {
                Text("(empty message)").foregroundStyle(.secondary)
            }

            // Attachments
            if !attachments.isEmpty {
                AttachmentList(attachments: attachments)
            }

            // Actions
            HStack {
                Button(action: onReply) {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }
                .keyboardShortcut("r", modifiers: .command)
                Spacer()
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private var senderLine: String {
        if let name = message.fromName, let addr = message.fromAddress {
            return "\(name) <\(addr)>"
        }
        return message.fromAddress ?? "(unknown sender)"
    }
}
