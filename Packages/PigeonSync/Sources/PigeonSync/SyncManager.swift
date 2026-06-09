import Foundation
import PigeonCore
import PigeonGmail

public actor SyncManager {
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

    private var coordinators: [AccountID: AccountSyncCoordinator] = [:]

    public init(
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

    public func registerAccount(accountId: AccountID, email: String) {
        guard coordinators[accountId] == nil else { return }
        let coordinator = AccountSyncCoordinator(
            accountId: accountId,
            accountEmail: email,
            tokens: tokens,
            gmail: gmail,
            accounts: accounts,
            labels: labels,
            threads: threads,
            messages: messages,
            attachments: attachments,
            syncState: syncState,
            notificationCenter: notificationCenter,
            pollInterval: pollInterval
        )
        coordinators[accountId] = coordinator
    }

    public func unregisterAccount(accountId: AccountID) async {
        guard let coordinator = coordinators[accountId] else { return }
        await coordinator.stop()
        coordinators.removeValue(forKey: accountId)
    }

    public func coordinator(forAccountId accountId: AccountID) -> AccountSyncCoordinator? {
        coordinators[accountId]
    }

    public func startAll() async {
        for coordinator in coordinators.values {
            await coordinator.start()
        }
    }

    public func stopAll() async {
        for coordinator in coordinators.values {
            await coordinator.stop()
        }
    }

    public func syncNow(accountId: AccountID) async throws {
        guard let coordinator = coordinators[accountId] else {
            throw SyncError.configurationMissing(reason: "no coordinator registered for \(accountId.rawValue)")
        }
        try await coordinator.syncNow()
    }

    public func runInitialIfNeeded(accountId: AccountID) async throws {
        guard let coordinator = coordinators[accountId] else {
            throw SyncError.configurationMissing(reason: "no coordinator registered for \(accountId.rawValue)")
        }
        try await coordinator.runInitialIfNeeded()
    }

    public func sendReply(
        accountId: AccountID,
        accountEmail: String,
        to: [String],
        cc: [String],
        subject: String,
        body: String,
        inReplyToMessageId: String,
        references: [String],
        gmailThreadId: String
    ) async throws -> ReplySender.Result {
        try await ReplySender.send(
            accountId: accountId,
            accountEmail: accountEmail,
            to: to,
            cc: cc,
            subject: subject,
            body: body,
            inReplyToMessageId: inReplyToMessageId,
            references: references,
            gmailThreadId: gmailThreadId,
            tokens: tokens,
            gmail: gmail,
            threads: threads,
            messages: messages,
            attachments: attachments
        )
    }

    public func markAsRead(accountEmail: String, threadId: ThreadID) async throws {
        try await MarkAsRead.run(
            threadId: threadId,
            accountEmail: accountEmail,
            tokens: tokens,
            gmail: gmail,
            messages: messages
        )
    }
}
