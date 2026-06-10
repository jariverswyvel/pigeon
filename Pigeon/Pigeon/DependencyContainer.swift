import Foundation
import AppKit
import PigeonCore
import PigeonStorage
import PigeonAuth
import PigeonGmail
import PigeonSync
import PigeonUI

/// Owns the entire app's object graph. One instance per process.
@MainActor
final class DependencyContainer {
    let database: Database
    let accounts: any AccountRepository
    let labels: any LabelRepository
    let threads: any ThreadRepository
    let messages: any MessageRepository
    let attachments: any AttachmentRepository
    let syncState: any SyncStateRepository

    let authCoordinator: AuthCoordinator
    let gmail: GmailClient
    let syncManager: SyncManager

    init() throws {
        // 1. Storage
        let dbURL = try Self.databaseURL()
        let database = try Database.atPath(dbURL)
        try database.runMigrations()
        self.database = database

        self.accounts = GRDBAccountRepository(database: database)
        self.labels = GRDBLabelRepository(database: database)
        self.threads = GRDBThreadRepository(database: database)
        self.messages = GRDBMessageRepository(database: database)
        self.attachments = GRDBAttachmentRepository(database: database)
        self.syncState = GRDBSyncStateRepository(database: database)

        // 2. Auth
        let clientId = (Bundle.main.infoDictionary?["OAUTH_CLIENT_ID"] as? String) ?? "REPLACE_ME"
        let oauthConfig = OAuthConfig.pigeonGmail(clientId: clientId)
        let authHTTP = URLSessionHTTPClient()
        let tokenStore = KeychainTokenStore()
        let browser = ASWebAuthenticationBrowserSession()
        self.authCoordinator = AuthCoordinator(
            config: oauthConfig,
            http: authHTTP,
            tokenStore: tokenStore,
            browser: browser
        )

        // 3. Gmail
        self.gmail = GmailClient(http: URLSessionGmailHTTPClient())

        // 4. Sync
        self.syncManager = SyncManager(
            tokens: authCoordinator,
            gmail: gmail,
            accounts: accounts,
            labels: labels,
            threads: threads,
            messages: messages,
            attachments: attachments,
            syncState: syncState
        )
    }

    private static func databaseURL() throws -> URL {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let pigeonDir = appSupport.appendingPathComponent("Pigeon", isDirectory: true)
        try FileManager.default.createDirectory(at: pigeonDir, withIntermediateDirectories: true)
        return pigeonDir.appendingPathComponent("pigeon.sqlite")
    }
}
