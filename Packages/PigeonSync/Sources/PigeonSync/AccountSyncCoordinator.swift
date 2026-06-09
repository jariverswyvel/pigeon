import Foundation
import PigeonCore
import PigeonGmail

public actor AccountSyncCoordinator {
    public let accountId: AccountID
    public let accountEmail: String

    private let tokens: any AccessTokenProvider
    private let gmail: GmailClient
    private let accounts: any AccountRepository
    private let labels: any LabelRepository
    private let threads: any ThreadRepository
    private let messages: any MessageRepository
    private let attachments: any AttachmentRepository
    private let syncState: any SyncStateRepository
    private let notificationCenter: NotificationCenter
    private let pollInterval: TimeInterval

    private var pollingTask: Task<Void, Never>?

    public init(
        accountId: AccountID,
        accountEmail: String,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        accounts: any AccountRepository,
        labels: any LabelRepository,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository,
        syncState: any SyncStateRepository,
        notificationCenter: NotificationCenter = .default,
        pollInterval: TimeInterval = 60
    ) {
        self.accountId = accountId
        self.accountEmail = accountEmail
        self.tokens = tokens
        self.gmail = gmail
        self.accounts = accounts
        self.labels = labels
        self.threads = threads
        self.messages = messages
        self.attachments = attachments
        self.syncState = syncState
        self.notificationCenter = notificationCenter
        self.pollInterval = pollInterval
    }

    public func runInitialIfNeeded() async throws {
        let existing = try await syncState.get(accountId: accountId)
        if existing?.lastHistoryId != nil { return }

        guard let account = try await accounts.get(id: accountId) else {
            throw SyncError.configurationMissing(reason: "no account row for \(accountId.rawValue)")
        }

        try await InitialSync.run(
            accountId: accountId,
            accountEmail: accountEmail,
            seedHistoryId: account.historyId,
            tokens: tokens,
            gmail: gmail,
            accounts: accounts,
            labels: labels,
            threads: threads,
            messages: messages,
            attachments: attachments,
            syncState: syncState
        )
    }

    public func syncNow() async throws {
        do {
            let result = try await IncrementalSync.run(
                accountId: accountId,
                accountEmail: accountEmail,
                tokens: tokens,
                gmail: gmail,
                labels: labels,
                threads: threads,
                messages: messages,
                attachments: attachments,
                syncState: syncState
            )
            if !result.newMessageIds.isEmpty {
                SyncEvents.postNewMessages(
                    NewMessagesArrived(accountId: accountId, messageIds: result.newMessageIds),
                    in: notificationCenter
                )
            }
        } catch let error as SyncError {
            if case .historyExpired = error {
                guard let account = try await accounts.get(id: accountId) else { throw error }
                try await InitialSync.run(
                    accountId: accountId,
                    accountEmail: accountEmail,
                    seedHistoryId: account.historyId,
                    tokens: tokens,
                    gmail: gmail,
                    accounts: accounts,
                    labels: labels,
                    threads: threads,
                    messages: messages,
                    attachments: attachments,
                    syncState: syncState
                )
            } else {
                throw error
            }
        }
    }

    public func start() {
        guard pollingTask == nil else { return }
        let interval = pollInterval
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                try? await self?.syncNow()
            }
        }
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
    }
}
