import SwiftUI

public struct AccountAddSheet: View {
    @Bindable var viewModel: AccountAddViewModel
    let onComplete: (AccountAddResult) -> Void
    let onCancel: () -> Void

    public init(
        viewModel: AccountAddViewModel,
        onComplete: @escaping (AccountAddResult) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onComplete = onComplete
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "envelope")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
            Text("Add Gmail Account")
                .font(.title2)
                .fontWeight(.semibold)
            Text("Pigeon will open Google Sign-In in your browser to authorize access to your Gmail.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            if viewModel.isWorking {
                ProgressView()
                    .controlSize(.large)
            } else {
                Button("Sign in with Google") {
                    Task {
                        await viewModel.start()
                        if let result = viewModel.addedResult {
                            onComplete(result)
                        }
                    }
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
            }

            if let err = viewModel.error {
                VStack(alignment: .leading) {
                    Text(err.title).font(.subheadline).fontWeight(.semibold)
                    Text(err.message).font(.caption)
                }
                .foregroundStyle(.red)
                .padding(.horizontal)
            }

            Button("Cancel", role: .cancel) {
                onCancel()
            }
        }
        .padding(32)
        .frame(minWidth: 440, minHeight: 360)
    }
}
