import SwiftUI
import PigeonCore

struct AccountSidebar: View {
    let viewModel: AccountSidebarViewModel
    @Bindable var appViewModel: AppViewModel
    let onAddAccount: () -> Void

    var body: some View {
        List(selection: $appViewModel.selectedLabelId) {
            ForEach(viewModel.accounts) { account in
                Section(header: Text(account.email).font(.subheadline).foregroundStyle(.secondary)) {
                    ForEach(viewModel.labels(forAccountId: account.id)) { label in
                        Label(label.name, systemImage: iconName(for: label))
                            .tag(label.id as LabelID?)
                            .onTapGesture {
                                appViewModel.selectAccount(account.id)
                                appViewModel.selectLabel(label.id)
                            }
                    }
                }
            }

            Button(action: onAddAccount) {
                Label("Add Account", systemImage: "plus.circle")
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 220)
    }

    private func iconName(for label: PigeonCore.Label) -> String {
        switch label.gmailLabelId {
        case "INBOX": return "tray"
        case "STARRED": return "star"
        case "SENT": return "paperplane"
        case "DRAFT": return "doc"
        case "TRASH": return "trash"
        case "SPAM": return "exclamationmark.octagon"
        default: return "tag"
        }
    }
}
