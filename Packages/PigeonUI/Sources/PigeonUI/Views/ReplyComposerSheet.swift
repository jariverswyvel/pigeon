import SwiftUI
import PigeonCore

public struct ReplyComposerSheet: View {
    @Bindable var viewModel: ReplyComposerViewModel
    let onDismiss: () -> Void

    public init(viewModel: ReplyComposerViewModel, onDismiss: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("To", text: $viewModel.to)
                TextField("Cc", text: $viewModel.cc)
                TextField("Subject", text: $viewModel.subject)
                Section("Message") {
                    TextEditor(text: $viewModel.body)
                        .frame(minHeight: 200)
                }
                if let err = viewModel.error {
                    Section {
                        VStack(alignment: .leading) {
                            Text(err.title).font(.subheadline).fontWeight(.semibold)
                            Text(err.message).font(.caption)
                        }
                        .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 8)

            Divider()

            HStack {
                Button("Cancel") { onDismiss() }
                Spacer()
                Button(viewModel.isSending ? "Sending\u{2026}" : "Send") {
                    Task {
                        await viewModel.send()
                        if viewModel.didSendSuccessfully {
                            onDismiss()
                        }
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(viewModel.isSending || viewModel.body.isEmpty)
            }
            .padding(12)
        }
        .frame(minWidth: 520, minHeight: 480)
    }
}
