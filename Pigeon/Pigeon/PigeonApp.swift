import SwiftUI
import os
import PigeonCore
import PigeonAuth
import PigeonSync
import PigeonUI

/// Module-scoped logger so non-isolated contexts (Tasks) can log without
/// capturing the App struct. Never log tokens, refresh tokens, or full
/// email addresses — mask the local-part if needed for debugging.
let appLogger = Logger(subsystem: "com.verswyvel.Pigeon", category: "app")

@main
struct PigeonApp: App {
    @State private var container: DependencyContainer?
    @State private var notifier: NewMailNotifier?
    @State private var startupError: String?

    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Init can't throw; defer container creation to onAppear so we can
        // surface errors in the UI instead of crashing.
    }

    var body: some Scene {
        WindowGroup {
            rootContent
                .onAppear { ensureContainer() }
                .onChange(of: scenePhase) { _, newPhase in
                    handleScenePhase(newPhase)
                }
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        if let container = container {
            PigeonRootView(
                sidebar: AccountSidebarViewModel(
                    accounts: container.accounts,
                    labels: container.labels
                ),
                threadList: ThreadListViewModel(threads: container.threads),
                threadDetail: ThreadDetailViewModel(
                    messages: container.messages,
                    attachments: container.attachments,
                    markAsRead: { threadId in
                        // Find the account email for this thread — needed by SyncManager.
                        // For MVP single-account-or-multi, we look up via the messages.
                        Task {
                            let msgs = try? await container.messages.list(threadId: threadId)
                            guard let accountId = msgs?.first?.accountId else { return }
                            let account = try? await container.accounts.get(id: accountId)
                            guard let email = account?.email else { return }
                            try? await container.syncManager.markAsRead(accountEmail: email, threadId: threadId)
                        }
                    }
                ),
                accountAddVMFactory: {
                    AccountAddViewModel(addAccount: {
                        let info = try await container.authCoordinator.addAccount()
                        return AccountAddResult(email: info.email, historyId: info.historyId)
                    })
                },
                replyComposerVMFactory: { prefill in
                    ReplyComposerViewModel(prefill: prefill, send: { draft in
                        // Look up accountId/email from a message in the thread.
                        let threadId = ThreadID(prefill.gmailThreadId)  // not exact; see below
                        _ = threadId
                        // For MVP: assume single-account, fetch the first account.
                        guard let firstAccount = (try? await container.accounts.all())?.first else {
                            throw SyncError.configurationMissing(reason: "no accounts")
                        }
                        _ = try await container.syncManager.sendReply(
                            accountId: firstAccount.id,
                            accountEmail: firstAccount.email,
                            to: draft.to,
                            cc: draft.cc,
                            subject: draft.subject,
                            body: draft.body,
                            inReplyToMessageId: draft.inReplyToMessageId,
                            references: draft.references,
                            gmailThreadId: draft.gmailThreadId
                        )
                    })
                },
                onAccountAdded: { result in
                    // AuthCoordinator.addAccount() leaves Account-row creation to the
                    // caller. Insert the new row here, then register it with the sync
                    // manager and kick off initial sync.
                    Task {
                        let accountId = AccountID(UUID().uuidString)
                        let account = Account(
                            id: accountId,
                            email: result.email,
                            displayName: nil,
                            provider: .gmail,
                            historyId: result.historyId,
                            lastFullSyncAt: nil,
                            createdAt: Date()
                        )
                        do {
                            try await container.accounts.insert(account)
                            await container.syncManager.registerAccount(
                                accountId: accountId,
                                email: result.email
                            )
                            try await container.syncManager.runInitialIfNeeded(accountId: accountId)
                            await container.syncManager.startAll()
                            NotificationCenter.default.post(name: .pigeonAccountListChanged, object: nil)
                        } catch {
                            let masked = Self.maskEmail(result.email)
                            appLogger.error("Initial sync failed after add for \(masked, privacy: .public): \(String(describing: error), privacy: .public)")
                            startupError = "Initial sync failed: \(error)"
                        }
                    }
                }
            )
            .frame(minWidth: 980, minHeight: 600)
        } else if let err = startupError {
            VStack(spacing: 12) {
                Text("Pigeon couldn't start").font(.title2)
                Text(err).font(.body).foregroundStyle(.secondary)
            }
            .padding(32)
        } else {
            ProgressView("Loading…")
                .padding(64)
        }
    }

    private func ensureContainer() {
        guard container == nil else { return }
        do {
            let c = try DependencyContainer()
            container = c
            notifier = NewMailNotifier()

            // On launch: register any persisted accounts with the sync manager
            // and kick off initial sync + polling.
            Task {
                let accounts: [Account]
                do {
                    accounts = try await c.accounts.all()
                } catch {
                    appLogger.error("Failed to load accounts at startup: \(String(describing: error), privacy: .public)")
                    await MainActor.run {
                        startupError = "Failed to load accounts: \(error)"
                    }
                    return
                }
                for account in accounts {
                    await c.syncManager.registerAccount(accountId: account.id, email: account.email)
                    do {
                        try await c.syncManager.runInitialIfNeeded(accountId: account.id)
                    } catch {
                        // Mask local-part of email for logging; never log full address.
                        let masked = Self.maskEmail(account.email)
                        appLogger.error("Initial sync failed for \(masked, privacy: .public): \(String(describing: error), privacy: .public)")
                        await MainActor.run {
                            startupError = "Initial sync failed for \(account.email): \(error)"
                        }
                        continue
                    }
                }
                await c.syncManager.startAll()
                NotificationCenter.default.post(name: .pigeonAccountListChanged, object: nil)
            }
        } catch {
            startupError = "\(error)"
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        guard let manager = container?.syncManager else { return }
        switch phase {
        case .active:
            Task { await manager.startAll() }
        case .background, .inactive:
            Task { await manager.stopAll() }
        @unknown default:
            break
        }
    }

    /// Mask an email address for logging — never log the full local-part.
    /// `jane.doe@example.com` -> `j***@example.com`.
    static func maskEmail(_ email: String) -> String {
        guard let at = email.firstIndex(of: "@") else { return "***" }
        let local = email[..<at]
        let domain = email[at...]
        let first = local.first.map(String.init) ?? ""
        return "\(first)***\(domain)"
    }
}
