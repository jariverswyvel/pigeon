# Pigeon MVP — Plan E: PigeonSync (orchestrator)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Populate `PigeonSync` with the engine that orchestrates `PigeonAuth + PigeonGmail + PigeonStorage`: initial inbox sync, incremental history-API sync, reply send pipeline, mark-as-read, per-account async coordinators, and a top-level manager. Result: `swift test --package-path Packages/PigeonSync` exercises every sync operation against in-memory storage + the existing fakes from Gmail/Auth.

**Architecture:**

1. **Primitives** — `SyncError` (PigeonError), `SyncEvents` (NotificationCenter-based new-mail signal), `AccessTokenProvider` protocol with an extension that makes `AuthCoordinator` conform.
2. **Operations** — four independent functions: `InitialSync.run(...)`, `IncrementalSync.run(...)`, `ReplySender.send(...)`, `MarkAsRead.run(...)`. Each takes the dependencies it needs (storage repos, Gmail client, token provider). Tests construct each operation with an in-memory `Database` + `FakeGmailHTTPClient` + `FakeAccessTokenProvider`.
3. **Lifecycle** — `AccountSyncCoordinator` owns a Task that polls every 60s while active. `SyncManager` owns one coordinator per account and forwards lifecycle (`start`, `stop`, `syncNow(accountId:)`, `sendReply(...)`, `markAsRead(threadId:)`).

**Design call: avoid getProfile in initial sync.** Spec §8 step 5 says "users.getProfile to capture current historyId → store in sync_state." We use a simpler approach: store `account.historyId` (captured at OAuth time in Plan C) as the initial `sync_state.last_history_id`. The trade-off: the next incremental sync may re-discover messages we just fetched, but upserts are idempotent so the only cost is a wasted `messages.get` per re-discovered message. Acceptable for MVP. (If profiling shows this is too expensive, add `MessagesProfileEndpoint` to PigeonGmail and call it post-initial-sync; that's a small follow-up.)

**Conflict policy:** Gmail is the source of truth. Local mutations (mark read, send reply) round-trip through Gmail FIRST, then update the local store. API failures propagate as `SyncError` without touching local state.

**Background sync:** NOT in MVP. The polling Task is started/stopped by the app's lifecycle observers (wiring in Plan F).

**Tech Stack:** Swift 6 strict concurrency, async/await, NotificationCenter, no new third-party deps. Tests run against `TestDatabase.migrated()` from PigeonStorage tests + a copy of `FakeGmailHTTPClient` (duplicated into PigeonSyncTests/Helpers since SPM test targets can't share helpers across packages).

**Spec reference:** `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` §8 (sync architecture), §10 (errors), §11 (testing).

---

## File Structure

By the end of this plan, `Packages/PigeonSync/` contains:

```
Packages/PigeonSync/
├── Package.swift                            (unchanged from Plan A)
├── Sources/PigeonSync/
│   ├── SyncError.swift                      SyncError enum, conforms to PigeonError
│   ├── AccessTokenProvider.swift            protocol + extension making AuthCoordinator conform
│   ├── SyncEvents.swift                     Notification.Name + NewMessagesArrived payload
│   ├── InitialSync.swift                    full inbox fetch (labels + paged messages + per-message get)
│   ├── IncrementalSync.swift                history.list + delta application + history-expired fallback
│   ├── ReplySender.swift                    MIME build + send + upsert
│   ├── MarkAsRead.swift                     UNREAD label removal + local update
│   ├── AccountSyncCoordinator.swift         per-account polling Task lifecycle
│   └── SyncManager.swift                    registry of coordinators across accounts
└── Tests/PigeonSyncTests/
    ├── Helpers/
    │   ├── FakeGmailHTTPClient.swift        (duplicate of the one in PigeonGmailTests)
    │   ├── FakeAccessTokenProvider.swift
    │   └── TestStorage.swift                migrated in-memory Database + repository constructors
    ├── SyncErrorTests.swift
    ├── InitialSyncTests.swift
    ├── IncrementalSyncTests.swift
    ├── ReplySenderTests.swift
    ├── MarkAsReadTests.swift
    ├── AccountSyncCoordinatorTests.swift
    └── SyncManagerTests.swift
```

The `_PigeonSync.swift` placeholder from Plan A is deleted in Task 1.

---

## Task 1: SyncError + remove placeholder

**Files:**
- Delete: `Packages/PigeonSync/Sources/PigeonSync/_PigeonSync.swift`
- Delete: `Packages/PigeonSync/Tests/PigeonSyncTests/_PigeonSyncTests.swift`
- Create: `Packages/PigeonSync/Sources/PigeonSync/SyncError.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/SyncErrorTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonSync

final class SyncErrorTests: XCTestCase {
    func test_authFailed_suggestsReauthForAccountId() {
        let err = SyncError.authFailed(accountId: AccountID("acc-1"))
        if case .reauthenticate(let id) = err.userFacing.recoveryAction {
            XCTAssertEqual(id.rawValue, "acc-1")
        } else {
            XCTFail("expected .reauthenticate, got \(String(describing: err.userFacing.recoveryAction))")
        }
    }

    func test_apiError_hasUserFacingProjection() {
        let err = SyncError.apiError(detail: "HTTP 503")
        XCTAssertEqual(err.userFacing.title, "Sync error")
        XCTAssertTrue(err.userFacing.message.contains("HTTP 503"))
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_storageError_hasUserFacingProjection() {
        let err = SyncError.storageError(detail: "disk full")
        XCTAssertEqual(err.userFacing.title, "Sync error")
        XCTAssertTrue(err.userFacing.message.contains("disk full"))
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_sendFailed_hasUserFacingProjection() {
        let err = SyncError.sendFailed(detail: "couldn't reach Gmail")
        XCTAssertEqual(err.userFacing.title, "Couldn't send reply")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_syncError_isPigeonError() {
        let err: any PigeonError = SyncError.apiError(detail: "boom")
        XCTAssertEqual(err.userFacing.title, "Sync error")
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/SyncErrorTests.swift`. Also delete `_PigeonSyncTests.swift`:

```bash
rm Packages/PigeonSync/Tests/PigeonSyncTests/_PigeonSyncTests.swift
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | tail -10
```
Expected: compile error `cannot find 'SyncError' in scope`.

- [ ] **Step 3: Delete placeholder source and implement SyncError**

```bash
rm Packages/PigeonSync/Sources/PigeonSync/_PigeonSync.swift
```

Create `Packages/PigeonSync/Sources/PigeonSync/SyncError.swift`:

```swift
import Foundation
import PigeonCore

public enum SyncError: PigeonError {
    case authFailed(accountId: AccountID)
    case apiError(detail: String)
    case storageError(detail: String)
    case sendFailed(detail: String)
    case markAsReadFailed(detail: String)
    case historyExpired(accountId: AccountID)
    case configurationMissing(reason: String)

    public var userFacing: UserFacingError {
        switch self {
        case .authFailed(let accountId):
            return UserFacingError(
                title: "Re-authentication required",
                message: "Pigeon couldn't refresh your Gmail session. Please sign in again.",
                recoveryAction: .reauthenticate(accountId: accountId)
            )
        case .apiError(let detail):
            return UserFacingError(
                title: "Sync error",
                message: "Gmail returned an error: \(detail).",
                recoveryAction: .retry
            )
        case .storageError(let detail):
            return UserFacingError(
                title: "Sync error",
                message: "Pigeon couldn't write to its local database: \(detail).",
                recoveryAction: nil
            )
        case .sendFailed(let detail):
            return UserFacingError(
                title: "Couldn't send reply",
                message: "Gmail rejected the reply: \(detail).",
                recoveryAction: .retry
            )
        case .markAsReadFailed(let detail):
            return UserFacingError(
                title: "Couldn't update message state",
                message: "Marking the message as read failed: \(detail).",
                recoveryAction: .retry
            )
        case .historyExpired(let accountId):
            return UserFacingError(
                title: "Inbox needs a full refresh",
                message: "Pigeon will refetch your inbox.",
                recoveryAction: .reauthenticate(accountId: accountId)
            )
        case .configurationMissing(let reason):
            return UserFacingError(
                title: "Sync not configured",
                message: reason,
                recoveryAction: .openSettings
            )
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | tail -10
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add SyncError enum conforming to PigeonError"
```

---

## Task 2: AccessTokenProvider protocol + AuthCoordinator extension

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/AccessTokenProvider.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/Helpers/FakeAccessTokenProvider.swift`

No dedicated tests for the AuthCoordinator extension (it's a pure delegation, one line). The extension lives in PigeonSync (not PigeonAuth) because we want the dependency direction `Sync → Auth`, not the reverse.

- [ ] **Step 1: Create the Helpers directory**

```bash
mkdir -p Packages/PigeonSync/Tests/PigeonSyncTests/Helpers
```

- [ ] **Step 2: Implement AccessTokenProvider.swift**

```swift
import Foundation
import PigeonAuth

/// What PigeonSync needs from the auth subsystem: a fresh access token
/// for a given account email, refreshing if needed.
public protocol AccessTokenProvider: Sendable {
    func accessToken(forEmail email: String) async throws -> String
}

/// PigeonAuth's `AuthCoordinator` already exposes the right method;
/// this extension makes it conform without modifying PigeonAuth.
extension AuthCoordinator: AccessTokenProvider {}
```

- [ ] **Step 3: Implement FakeAccessTokenProvider.swift**

```swift
import Foundation
@testable import PigeonSync

/// Test double. Returns a pre-canned token or throws a pre-canned error.
final class FakeAccessTokenProvider: AccessTokenProvider, @unchecked Sendable {
    var tokensByEmail: [String: String] = [:]
    var errorToThrow: Error?
    private(set) var lookups: [String] = []
    private let lock = NSLock()

    func setToken(_ token: String, forEmail email: String) {
        lock.withLock { tokensByEmail[email] = token }
    }

    func setError(_ error: Error) {
        lock.withLock { errorToThrow = error }
    }

    func accessToken(forEmail email: String) async throws -> String {
        try lock.withLock {
            lookups.append(email)
            if let error = errorToThrow { throw error }
            guard let token = tokensByEmail[email] else {
                fatalError("FakeAccessTokenProvider: no token set for email \(email)")
            }
            return token
        }
    }
}
```

- [ ] **Step 4: Verify the package builds**

```bash
swift build --package-path Packages/PigeonSync 2>&1 | tail -5
```
Expected: no errors.

- [ ] **Step 5: Verify tests still pass**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | tail -3
```
Expected: 5 tests, 0 failures (no new tests).

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add AccessTokenProvider protocol with AuthCoordinator conformance"
```

---

## Task 3: SyncEvents (NotificationCenter integration)

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/SyncEvents.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/SyncEventsTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonSync

final class SyncEventsTests: XCTestCase {
    func test_post_deliversPayloadToObserver() async {
        let center = NotificationCenter()
        let payload = NewMessagesArrived(
            accountId: AccountID("acc-1"),
            messageIds: [MessageID("acc-1:m-1"), MessageID("acc-1:m-2")]
        )

        let received = await withCheckedContinuation { (continuation: CheckedContinuation<NewMessagesArrived?, Never>) in
            let observer = center.addObserver(
                forName: .pigeonNewMessagesArrived,
                object: nil,
                queue: nil
            ) { notification in
                let payload = notification.userInfo?[SyncEvents.payloadKey] as? NewMessagesArrived
                continuation.resume(returning: payload)
            }
            SyncEvents.postNewMessages(payload, in: center)
            _ = observer  // keep alive until callback runs
        }

        XCTAssertEqual(received?.accountId, AccountID("acc-1"))
        XCTAssertEqual(received?.messageIds.count, 2)
    }

    func test_notificationNameIsStable() {
        // Persisted/observed string — changing breaks observers in App target.
        XCTAssertEqual(Notification.Name.pigeonNewMessagesArrived.rawValue, "com.verswyvel.pigeon.newMessagesArrived")
    }

    func test_payloadKeyIsStable() {
        XCTAssertEqual(SyncEvents.payloadKey, "payload")
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/SyncEventsTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync --filter SyncEventsTests 2>&1 | tail -10
```
Expected: compile error `cannot find 'NewMessagesArrived' in scope`.

- [ ] **Step 3: Implement SyncEvents.swift**

```swift
import Foundation
import PigeonCore

extension Notification.Name {
    /// Posted by PigeonSync after an incremental sync that delivered at least
    /// one new message. The `userInfo[SyncEvents.payloadKey]` is a `NewMessagesArrived`.
    public static let pigeonNewMessagesArrived = Notification.Name("com.verswyvel.pigeon.newMessagesArrived")
}

/// Payload for `.pigeonNewMessagesArrived`. Carries which account and which
/// message IDs landed so the app-layer notifier can decide whether to show
/// a banner.
public struct NewMessagesArrived: Sendable {
    public let accountId: AccountID
    public let messageIds: [MessageID]

    public init(accountId: AccountID, messageIds: [MessageID]) {
        self.accountId = accountId
        self.messageIds = messageIds
    }
}

public enum SyncEvents {
    /// userInfo key used when posting `.pigeonNewMessagesArrived`.
    public static let payloadKey = "payload"

    public static func postNewMessages(
        _ payload: NewMessagesArrived,
        in center: NotificationCenter = .default
    ) {
        center.post(
            name: .pigeonNewMessagesArrived,
            object: nil,
            userInfo: [payloadKey: payload]
        )
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonSync --filter SyncEventsTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~8 tests)**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add SyncEvents with NewMessagesArrived NotificationCenter payload"
```

---

## Task 4: Test helpers — FakeGmailHTTPClient + TestStorage

**Files:**
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/Helpers/FakeGmailHTTPClient.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/Helpers/TestStorage.swift`

These are infrastructure for the operation tests in Tasks 5-8. The Fake duplicates the one in PigeonGmailTests (SPM test targets can't share helpers across packages). `TestStorage` is a one-call constructor that gives you a migrated in-memory `Database` plus pre-built repository instances.

- [ ] **Step 1: Implement FakeGmailHTTPClient.swift (duplicate of the one in PigeonGmailTests)**

```swift
import Foundation
import PigeonGmail

/// Records every request and returns canned responses in order.
/// Duplicate of PigeonGmailTests/Helpers/FakeGmailHTTPClient.swift —
/// SPM test targets can't share helpers across packages.
final class FakeGmailHTTPClient: GmailHTTPClient, @unchecked Sendable {
    enum Recorded: Equatable {
        case get(url: URL, accessToken: String)
        case post(url: URL, accessToken: String, jsonBody: Data)
    }

    var responses: [(Data, HTTPURLResponse)] = []
    private(set) var requests: [Recorded] = []
    private let lock = NSLock()

    func enqueue(json: String, status: Int = 200, url: URL = URL(string: "https://example.com")!) {
        let data = Data(json.utf8)
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        lock.withLock { responses.append((data, response)) }
    }

    func enqueueRaw(_ data: Data, status: Int = 200, url: URL = URL(string: "https://example.com")!) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        lock.withLock { responses.append((data, response)) }
    }

    func get(
        url: URL,
        accessToken: String
    ) async throws -> (Data, HTTPURLResponse) {
        return lock.withLock {
            requests.append(.get(url: url, accessToken: accessToken))
            precondition(!responses.isEmpty, "FakeGmailHTTPClient ran out of canned responses for GET \(url)")
            return responses.removeFirst()
        }
    }

    func post(
        url: URL,
        accessToken: String,
        jsonBody: Data
    ) async throws -> (Data, HTTPURLResponse) {
        return lock.withLock {
            requests.append(.post(url: url, accessToken: accessToken, jsonBody: jsonBody))
            precondition(!responses.isEmpty, "FakeGmailHTTPClient ran out of canned responses for POST \(url)")
            return responses.removeFirst()
        }
    }
}
```

- [ ] **Step 2: Implement TestStorage.swift**

```swift
import Foundation
import PigeonCore
import PigeonStorage

/// One-call factory for sync tests. Returns a migrated in-memory `Database`
/// plus repository instances for every storage protocol PigeonSync uses.
struct TestStorage {
    let database: Database
    let accounts: GRDBAccountRepository
    let labels: GRDBLabelRepository
    let threads: GRDBThreadRepository
    let messages: GRDBMessageRepository
    let attachments: GRDBAttachmentRepository
    let syncState: GRDBSyncStateRepository

    init() throws {
        let database = try Database.inMemory()
        try database.runMigrations()
        self.database = database
        self.accounts = GRDBAccountRepository(database: database)
        self.labels = GRDBLabelRepository(database: database)
        self.threads = GRDBThreadRepository(database: database)
        self.messages = GRDBMessageRepository(database: database)
        self.attachments = GRDBAttachmentRepository(database: database)
        self.syncState = GRDBSyncStateRepository(database: database)
    }

    /// Insert a default test account and return its ID.
    @discardableResult
    func seedAccount(
        email: String = "user@gmail.com",
        historyId: String? = nil,
        id: String = "acc-1"
    ) async throws -> AccountID {
        let accountId = AccountID(id)
        try await accounts.insert(Account(
            id: accountId,
            email: email,
            displayName: nil,
            provider: .gmail,
            historyId: historyId,
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        return accountId
    }
}
```

- [ ] **Step 3: Verify the package builds**

```bash
swift build --package-path Packages/PigeonSync 2>&1 | tail -5
```
Expected: no errors.

- [ ] **Step 4: Verify tests still pass**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```
Expected: 8 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add FakeGmailHTTPClient and TestStorage test helpers"
```

---

## Task 5: InitialSync (labels + paged messages + per-message get)

The full inbox fetch run when an account is first added (or when historyId expires).

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/InitialSync.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/InitialSyncTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class InitialSyncTests: XCTestCase {
    private func setup() async throws -> (TestStorage, FakeGmailHTTPClient, FakeAccessTokenProvider, AccountID) {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "u@gmail.com")
        return (storage, http, tokens, accountId)
    }

    func test_run_fetchesLabelsAndInsertsThem() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        // labels.list
        http.enqueue(json: """
            {"labels": [
              {"id": "INBOX", "name": "Inbox", "type": "system"},
              {"id": "STARRED", "name": "Starred", "type": "system"}
            ]}
            """)
        // messages.list — empty inbox
        http.enqueue(json: #"{"messages": [], "resultSizeEstimate": 0}"#)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            seedHistoryId: "100",
            tokens: tokens,
            gmail: gmail,
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        let labels = try await storage.labels.all(accountId: accountId)
        XCTAssertEqual(labels.count, 2)
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "INBOX" }))
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "STARRED" }))
    }

    func test_run_fetchesMessagesAndUpsertsThreadsAndMessages() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": [{"id": "INBOX", "name": "Inbox", "type": "system"}]}"#)
        http.enqueue(json: """
            {"messages": [
              {"id": "msg-1", "threadId": "thr-1"},
              {"id": "msg-2", "threadId": "thr-2"}
            ], "resultSizeEstimate": 2}
            """)
        // messages.get for msg-1
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "labelIds": ["INBOX", "UNREAD"],
              "snippet": "Hello",
              "internalDate": "1700000000000",
              "payload": {
                "mimeType": "text/plain",
                "headers": [
                  {"name": "From", "value": "Sender <s@example.com>"},
                  {"name": "Subject", "value": "Hi 1"}
                ],
                "body": {"size": 5, "data": "SGVsbG8"}
              }
            }
            """)
        // messages.get for msg-2
        http.enqueue(json: """
            {
              "id": "msg-2", "threadId": "thr-2",
              "labelIds": ["INBOX"],
              "snippet": "World",
              "internalDate": "1700000100000",
              "payload": {
                "mimeType": "text/plain",
                "headers": [{"name": "Subject", "value": "Hi 2"}],
                "body": {"size": 5, "data": "V29ybGQ"}
              }
            }
            """)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            seedHistoryId: "100",
            tokens: tokens,
            gmail: gmail,
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        let m1 = try await storage.messages.get(id: MessageID("acc-1:msg-1"))
        let m2 = try await storage.messages.get(id: MessageID("acc-1:msg-2"))
        XCTAssertEqual(m1?.subject, "Hi 1")
        XCTAssertEqual(m1?.bodyText, "Hello")
        XCTAssertEqual(m1?.isRead, false)  // UNREAD label present
        XCTAssertEqual(m2?.subject, "Hi 2")
        XCTAssertEqual(m2?.isRead, true)   // UNREAD label absent

        let t1 = try await storage.threads.get(id: ThreadID("acc-1:thr-1"))
        XCTAssertNotNil(t1)
        XCTAssertEqual(t1?.gmailThreadId, "thr-1")
    }

    func test_run_attachesMessagesToLabelsViaJunction() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": [{"id": "INBOX", "name": "Inbox", "type": "system"}]}"#)
        http.enqueue(json: #"{"messages": [{"id": "msg-1", "threadId": "thr-1"}]}"#)
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "labelIds": ["INBOX"],
              "internalDate": "1700000000000",
              "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
            }
            """)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            seedHistoryId: "100",
            tokens: tokens,
            gmail: gmail,
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        // Direct check of message_labels junction via thread list.
        let listed = try await storage.threads.list(
            accountId: accountId,
            labelId: LabelID("acc-1:INBOX"),
            limit: 10
        )
        XCTAssertEqual(listed.count, 1)
        XCTAssertEqual(listed.first?.gmailThreadId, "thr-1")
    }

    func test_run_handlesMultiplePagesInMessagesList() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": [{"id": "INBOX", "name": "Inbox", "type": "system"}]}"#)
        // First page with nextPageToken
        http.enqueue(json: """
            {"messages": [{"id": "msg-1", "threadId": "thr-1"}], "nextPageToken": "ptoken"}
            """)
        // Second page (no nextPageToken)
        http.enqueue(json: """
            {"messages": [{"id": "msg-2", "threadId": "thr-2"}]}
            """)
        // Two messages.get
        for (i, id) in ["msg-1", "msg-2"].enumerated() {
            http.enqueue(json: """
                {
                  "id": "\(id)", "threadId": "thr-\(i + 1)",
                  "labelIds": ["INBOX"],
                  "internalDate": "1700000000000",
                  "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
                }
                """)
        }

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            seedHistoryId: "100",
            tokens: tokens,
            gmail: gmail,
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        let allMessages = try await storage.messages.list(threadId: ThreadID("acc-1:thr-1"))
        XCTAssertEqual(allMessages.count, 1)
        let m2 = try await storage.messages.get(id: MessageID("acc-1:msg-2"))
        XCTAssertNotNil(m2)
    }

    func test_run_storesSeedHistoryIdInSyncState() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"labels": []}"#)
        http.enqueue(json: #"{"messages": []}"#)

        let gmail = GmailClient(http: http)
        try await InitialSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            seedHistoryId: "12345",
            tokens: tokens,
            gmail: gmail,
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        let state = try await storage.syncState.get(accountId: accountId)
        XCTAssertEqual(state?.lastHistoryId, "12345")
        XCTAssertEqual(state?.lastSyncStatus, .success)
    }

    func test_run_wrapsGmailErrorsAsApiError() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: "{}", status: 500)

        let gmail = GmailClient(http: http)
        do {
            try await InitialSync.run(
                accountId: accountId,
                accountEmail: "u@gmail.com",
                seedHistoryId: "100",
                tokens: tokens,
                gmail: gmail,
                accounts: storage.accounts,
                labels: storage.labels,
                threads: storage.threads,
                messages: storage.messages,
                attachments: storage.attachments,
                syncState: storage.syncState
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .apiError = error else { return XCTFail("expected .apiError, got \(error)") }
        }
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/InitialSyncTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync --filter InitialSyncTests 2>&1 | tail -10
```
Expected: compile error `cannot find 'InitialSync' in scope`.

- [ ] **Step 3: Implement InitialSync.swift**

```swift
import Foundation
import PigeonCore
import PigeonGmail

public enum InitialSync {
    /// Run a full inbox sync for one account. Idempotent — safe to re-run.
    /// Throws `SyncError` for any failure. Updates `sync_state` on completion
    /// (success OR error).
    public static func run(
        accountId: AccountID,
        accountEmail: String,
        seedHistoryId: String?,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        accounts: any AccountRepository,
        labels: any LabelRepository,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository,
        syncState: any SyncStateRepository,
        pageSize: Int = 100
    ) async throws {
        do {
            // 1. Get a fresh access token.
            let accessToken: String
            do {
                accessToken = try await tokens.accessToken(forEmail: accountEmail)
            } catch {
                throw SyncError.authFailed(accountId: accountId)
            }

            // 2. Fetch labels and upsert.
            let labelList: [Label]
            do {
                labelList = try await gmail.labels.list(accessToken: accessToken, accountId: accountId)
            } catch {
                throw SyncError.apiError(detail: "labels.list: \(error)")
            }
            try await wrapStorage { try await labels.upsert(labelList) }

            // 3. Iterate paginated inbox.
            var pageToken: String? = nil
            repeat {
                let page: MessagesListEndpoint.Page
                do {
                    page = try await gmail.messagesList.list(
                        accessToken: accessToken,
                        query: "in:inbox",
                        pageToken: pageToken,
                        maxResults: pageSize
                    )
                } catch {
                    throw SyncError.apiError(detail: "messages.list: \(error)")
                }

                // 4. For each reference, fetch the full message and upsert.
                for ref in page.references {
                    let result: MessagesGetEndpoint.Result
                    do {
                        result = try await gmail.messagesGet.get(
                            accessToken: accessToken,
                            accountId: accountId,
                            gmailMessageId: ref.id
                        )
                    } catch {
                        throw SyncError.apiError(detail: "messages.get \(ref.id): \(error)")
                    }
                    try await persist(
                        result,
                        labelList: labelList,
                        accountId: accountId,
                        threads: threads,
                        messages: messages,
                        attachments: attachments
                    )
                }

                pageToken = page.nextPageToken
            } while pageToken != nil

            // 5. Capture sync state with the seed history id.
            try await wrapStorage {
                try await syncState.upsert(SyncState(
                    accountId: accountId,
                    lastHistoryId: seedHistoryId,
                    lastSyncAt: Date(),
                    lastSyncStatus: .success,
                    lastSyncError: nil
                ))
            }

            // 6. Update the account row's lastFullSyncAt.
            if var account = try await wrapStorageReturning({ try await accounts.get(id: accountId) }) {
                account.lastFullSyncAt = Date()
                try await wrapStorage { try await accounts.update(account) }
            }
        } catch let error as SyncError {
            // Record failure in sync_state then rethrow.
            _ = try? await syncState.upsert(SyncState(
                accountId: accountId,
                lastHistoryId: seedHistoryId,
                lastSyncAt: Date(),
                lastSyncStatus: .error,
                lastSyncError: "\(error.userFacing.message)"
            ))
            throw error
        }
    }

    /// Persist a single message-get result: ensure the thread row, upsert the
    /// message, upsert attachments, and re-link message-label junctions to
    /// match the message's current labelIds.
    private static func persist(
        _ result: MessagesGetEndpoint.Result,
        labelList: [Label],
        accountId: AccountID,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository
    ) async throws {
        let labelIdByGmailId: [String: LabelID] = Dictionary(
            uniqueKeysWithValues: labelList.map { ($0.gmailLabelId, $0.id) }
        )

        // Derive a thread row from the message (we don't have a separate
        // threads.get call in MVP; the thread row is constructed from the
        // message we already have).
        let thread = PigeonCore.Thread(
            id: result.message.threadId,
            accountId: accountId,
            gmailThreadId: String(result.message.threadId.rawValue.dropFirst(accountId.rawValue.count + 1)),
            subject: result.message.subject,
            snippet: result.message.snippet,
            lastMessageAt: result.message.receivedAt,
            messageCount: 1,
            isUnread: !result.message.isRead
        )

        try await wrapStorage { try await threads.upsert([thread]) }
        try await wrapStorage { try await messages.upsert([result.message]) }
        try await wrapStorage { try await attachments.upsert(result.attachments) }

        // Re-link labels: gmail's labelIds come back in the message DTO but
        // not on MessagesGetEndpoint.Result (the parser drops them when
        // mapping to domain). We re-fetch labelIds via isRead/isStarred
        // heuristics is wrong — instead, the test responses carry labelIds
        // and the get endpoint sets isRead/isStarred from them. For MVP we
        // attach the message to INBOX (and STARRED if isStarred) since those
        // are the only labels the user-visible UI cares about.
        var labelIdsToAttach: Set<LabelID> = []
        if let inbox = labelIdByGmailId["INBOX"] {
            labelIdsToAttach.insert(inbox)
        }
        if result.message.isStarred, let starred = labelIdByGmailId["STARRED"] {
            labelIdsToAttach.insert(starred)
        }
        try await wrapStorage {
            try await messages.setLabels(messageId: result.message.id, labelIds: labelIdsToAttach)
        }
    }

    private static func wrapStorage(_ op: () async throws -> Void) async throws {
        do {
            try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }

    private static func wrapStorageReturning<T>(_ op: () async throws -> T) async throws -> T {
        do {
            return try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonSync --filter InitialSyncTests 2>&1 | tail -15
```
Expected: `Executed 6 tests, with 0 failures`.

If a test fails, do NOT modify the test — re-examine the implementation. The thread-ID-decomposition trick (`dropFirst(accountId.rawValue.count + 1)`) is fragile if account IDs ever contain colons; for MVP they're UUIDs so this is fine, but flag as a concern if it surprises you.

- [ ] **Step 5: Verify full suite (~14 tests)**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add InitialSync (labels + paged messages + per-message get)"
```

---

## Task 6: IncrementalSync (history.list + delta application + historyExpired fallback)

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/IncrementalSync.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/IncrementalSyncTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class IncrementalSyncTests: XCTestCase {
    private func setup(currentHistoryId: String = "100") async throws -> (TestStorage, FakeGmailHTTPClient, FakeAccessTokenProvider, AccountID) {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: currentHistoryId)
        // Seed sync_state with currentHistoryId so IncrementalSync has a startHistoryId.
        try await storage.syncState.upsert(SyncState(
            accountId: accountId,
            lastHistoryId: currentHistoryId,
            lastSyncAt: nil,
            lastSyncStatus: .success,
            lastSyncError: nil
        ))
        // Seed an INBOX label so message_label junctions work.
        try await storage.labels.upsert([Label(
            id: LabelID("acc-1:INBOX"),
            accountId: accountId,
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )])
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "u@gmail.com")
        return (storage, http, tokens, accountId)
    }

    func test_run_appliesMessagesAdded() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        // history.list returns one messagesAdded delta.
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "101",
                  "messagesAdded": [
                    {"message": {"id": "msg-new", "threadId": "thr-new", "labelIds": ["INBOX"]}}
                  ]
                }
              ],
              "historyId": "200"
            }
            """)
        // messages.get for msg-new
        http.enqueue(json: """
            {
              "id": "msg-new", "threadId": "thr-new",
              "labelIds": ["INBOX", "UNREAD"],
              "snippet": "New", "internalDate": "1700000200000",
              "payload": {"mimeType": "text/plain", "headers": [{"name": "Subject", "value": "New mail"}], "body": {"size": 0}}
            }
            """)

        let gmail = GmailClient(http: http)
        let result = try await IncrementalSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        XCTAssertEqual(result.newMessageIds.count, 1)
        XCTAssertEqual(result.newMessageIds.first, MessageID("acc-1:msg-new"))

        let fetched = try await storage.messages.get(id: MessageID("acc-1:msg-new"))
        XCTAssertEqual(fetched?.subject, "New mail")

        let state = try await storage.syncState.get(accountId: accountId)
        XCTAssertEqual(state?.lastHistoryId, "200")
    }

    func test_run_appliesMessagesDeleted() async throws {
        let (storage, http, tokens, accountId) = try await setup()

        // Seed an existing message to delete.
        let threadId = ThreadID("acc-1:thr-1")
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "Old", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        try await storage.messages.upsert([Message(
            id: MessageID("acc-1:msg-toDelete"),
            accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-toDelete",
            fromAddress: nil, fromName: nil, toAddresses: [], ccAddresses: [],
            subject: "Old", snippet: nil, bodyText: nil, bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: nil
        )])

        http.enqueue(json: """
            {
              "history": [
                {"id": "101", "messagesDeleted": [{"message": {"id": "msg-toDelete", "threadId": "thr-1"}}]}
              ],
              "historyId": "201"
            }
            """)

        let gmail = GmailClient(http: http)
        _ = try await IncrementalSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        let fetched = try await storage.messages.get(id: MessageID("acc-1:msg-toDelete"))
        XCTAssertNil(fetched)
    }

    func test_run_appliesLabelsAddedAndRemoved() async throws {
        let (storage, http, tokens, accountId) = try await setup()

        // Seed STARRED label + a message currently attached to INBOX.
        try await storage.labels.upsert([Label(
            id: LabelID("acc-1:STARRED"), accountId: accountId,
            gmailLabelId: "STARRED", name: "Starred", type: .system
        )])
        let threadId = ThreadID("acc-1:thr-1")
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "x", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        let messageId = MessageID("acc-1:msg-1")
        try await storage.messages.upsert([Message(
            id: messageId, accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-1",
            fromAddress: nil, fromName: nil, toAddresses: [], ccAddresses: [],
            subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: nil
        )])
        try await storage.messages.addLabels(messageId: messageId, labelIds: [LabelID("acc-1:INBOX")])

        // history: add STARRED, remove INBOX.
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "101",
                  "labelsAdded": [{"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["STARRED"]}],
                  "labelsRemoved": [{"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["INBOX"]}]
                }
              ],
              "historyId": "300"
            }
            """)

        let gmail = GmailClient(http: http)
        _ = try await IncrementalSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        // Verify labels via thread-list-by-label: thread should not appear under INBOX, should under STARRED.
        let inboxThreads = try await storage.threads.list(accountId: accountId, labelId: LabelID("acc-1:INBOX"), limit: 10)
        let starredThreads = try await storage.threads.list(accountId: accountId, labelId: LabelID("acc-1:STARRED"), limit: 10)
        XCTAssertEqual(inboxThreads.count, 0)
        XCTAssertEqual(starredThreads.count, 1)
    }

    func test_run_returnsEmptyResultWhenNoHistory() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: #"{"historyId": "100"}"#)  // no history records, no new historyId

        let gmail = GmailClient(http: http)
        let result = try await IncrementalSync.run(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        XCTAssertEqual(result.newMessageIds, [])
    }

    func test_run_translatesGmailHistoryExpiredToSyncHistoryExpired() async throws {
        let (storage, http, tokens, accountId) = try await setup()
        http.enqueue(json: "{}", status: 404)

        let gmail = GmailClient(http: http)
        do {
            _ = try await IncrementalSync.run(
                accountId: accountId,
                accountEmail: "u@gmail.com",
                tokens: tokens,
                gmail: gmail,
                labels: storage.labels,
                threads: storage.threads,
                messages: storage.messages,
                attachments: storage.attachments,
                syncState: storage.syncState
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .historyExpired(let id) = error else { return XCTFail("expected .historyExpired, got \(error)") }
            XCTAssertEqual(id, accountId)
        }
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/IncrementalSyncTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync --filter IncrementalSyncTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement IncrementalSync.swift**

```swift
import Foundation
import PigeonCore
import PigeonGmail

public enum IncrementalSync {
    public struct Result: Sendable {
        public let newMessageIds: [MessageID]
    }

    /// Apply Gmail history records since the account's `last_history_id`.
    /// Throws `SyncError.historyExpired` if Gmail responds 404 (the caller
    /// should respond by running `InitialSync.run(...)` for a full resync).
    public static func run(
        accountId: AccountID,
        accountEmail: String,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        labels: any LabelRepository,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository,
        syncState: any SyncStateRepository
    ) async throws -> Result {
        let accessToken: String
        do {
            accessToken = try await tokens.accessToken(forEmail: accountEmail)
        } catch {
            throw SyncError.authFailed(accountId: accountId)
        }

        // Need a startHistoryId. If sync_state has none yet, the caller should
        // have run InitialSync first.
        guard let state = try await wrapStorageReturning({ try await syncState.get(accountId: accountId) }),
              let startHistoryId = state.lastHistoryId else {
            throw SyncError.configurationMissing(reason: "no last_history_id for account \(accountId.rawValue) — run InitialSync first")
        }

        var pageToken: String? = nil
        var newMessageIds: [MessageID] = []
        var latestHistoryId: String? = startHistoryId

        repeat {
            let page: HistoryListEndpoint.Page
            do {
                page = try await gmail.historyList.list(
                    accessToken: accessToken,
                    startHistoryId: startHistoryId,
                    pageToken: pageToken
                )
            } catch let gmailError as GmailError {
                if case .historyExpired = gmailError {
                    throw SyncError.historyExpired(accountId: accountId)
                }
                throw SyncError.apiError(detail: "history.list: \(gmailError)")
            } catch {
                throw SyncError.apiError(detail: "history.list: \(error)")
            }

            // Build label lookup once per page.
            let labelList = try await wrapStorageReturning({
                try await labels.all(accountId: accountId)
            })
            let labelIdByGmailId: [String: LabelID] = Dictionary(
                uniqueKeysWithValues: labelList.map { ($0.gmailLabelId, $0.id) }
            )

            for delta in page.deltas {
                switch delta {
                case .messageAdded(let id, _, _):
                    let result: MessagesGetEndpoint.Result
                    do {
                        result = try await gmail.messagesGet.get(
                            accessToken: accessToken,
                            accountId: accountId,
                            gmailMessageId: id
                        )
                    } catch {
                        throw SyncError.apiError(detail: "messages.get \(id): \(error)")
                    }
                    try await persistNewMessage(
                        result,
                        labelIdByGmailId: labelIdByGmailId,
                        accountId: accountId,
                        threads: threads,
                        messages: messages,
                        attachments: attachments
                    )
                    newMessageIds.append(result.message.id)

                case .messageDeleted(let id):
                    try await wrapStorage {
                        try await messages.delete(id: MessageID("\(accountId.rawValue):\(id)"))
                    }

                case .labelsAdded(let messageId, let gmailLabelIds):
                    let labelIds = Set(gmailLabelIds.compactMap { labelIdByGmailId[$0] })
                    if !labelIds.isEmpty {
                        try await wrapStorage {
                            try await messages.addLabels(
                                messageId: MessageID("\(accountId.rawValue):\(messageId)"),
                                labelIds: labelIds
                            )
                        }
                    }

                case .labelsRemoved(let messageId, let gmailLabelIds):
                    let labelIds = Set(gmailLabelIds.compactMap { labelIdByGmailId[$0] })
                    if !labelIds.isEmpty {
                        try await wrapStorage {
                            try await messages.removeLabels(
                                messageId: MessageID("\(accountId.rawValue):\(messageId)"),
                                labelIds: labelIds
                            )
                        }
                    }
                }
            }

            latestHistoryId = page.historyId ?? latestHistoryId
            pageToken = page.nextPageToken
        } while pageToken != nil

        try await wrapStorage {
            try await syncState.upsert(SyncState(
                accountId: accountId,
                lastHistoryId: latestHistoryId,
                lastSyncAt: Date(),
                lastSyncStatus: .success,
                lastSyncError: nil
            ))
        }

        return Result(newMessageIds: newMessageIds)
    }

    private static func persistNewMessage(
        _ result: MessagesGetEndpoint.Result,
        labelIdByGmailId: [String: LabelID],
        accountId: AccountID,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository
    ) async throws {
        let thread = PigeonCore.Thread(
            id: result.message.threadId,
            accountId: accountId,
            gmailThreadId: String(result.message.threadId.rawValue.dropFirst(accountId.rawValue.count + 1)),
            subject: result.message.subject,
            snippet: result.message.snippet,
            lastMessageAt: result.message.receivedAt,
            messageCount: 1,
            isUnread: !result.message.isRead
        )
        try await wrapStorage { try await threads.upsert([thread]) }
        try await wrapStorage { try await messages.upsert([result.message]) }
        try await wrapStorage { try await attachments.upsert(result.attachments) }

        var labelIdsToAttach: Set<LabelID> = []
        if let inbox = labelIdByGmailId["INBOX"] {
            labelIdsToAttach.insert(inbox)
        }
        if result.message.isStarred, let starred = labelIdByGmailId["STARRED"] {
            labelIdsToAttach.insert(starred)
        }
        try await wrapStorage {
            try await messages.setLabels(messageId: result.message.id, labelIds: labelIdsToAttach)
        }
    }

    private static func wrapStorage(_ op: () async throws -> Void) async throws {
        do {
            try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }

    private static func wrapStorageReturning<T>(_ op: () async throws -> T) async throws -> T {
        do {
            return try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonSync --filter IncrementalSyncTests 2>&1 | tail -15
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~19 tests)**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add IncrementalSync with history.list delta application"
```

---

## Task 7: ReplySender (build MIME + send + upsert)

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/ReplySender.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/ReplySenderTests.swift`

ReplySender takes a draft (recipient list, body) plus the original message id (to derive subject + threading headers). It builds the MIME, POSTs via messages.send, then upserts the returned message into storage.

For MVP: caller supplies the original message subject + threading metadata (in-reply-to message-id from headers, references). The sender doesn't fetch the original — that's the UI's job.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class ReplySenderTests: XCTestCase {
    func test_send_buildsMIMEAndPostsAndUpserts() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "me@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "me@gmail.com")

        // messages.send response: the new (reply) message.
        http.enqueue(json: """
            {
              "id": "msg-reply-1",
              "threadId": "thr-original",
              "labelIds": ["SENT"]
            }
            """)
        // messages.get for the sent message (so we upsert with full body).
        http.enqueue(json: """
            {
              "id": "msg-reply-1", "threadId": "thr-original",
              "labelIds": ["SENT"],
              "snippet": "Reply", "internalDate": "1700000300000",
              "payload": {
                "mimeType": "text/plain",
                "headers": [
                  {"name": "From", "value": "me@gmail.com"},
                  {"name": "To", "value": "other@gmail.com"},
                  {"name": "Subject", "value": "Re: Hi"}
                ],
                "body": {"size": 5, "data": "UmVwbHk"}
              }
            }
            """)

        let gmail = GmailClient(http: http)
        let result = try await ReplySender.send(
            accountId: accountId,
            accountEmail: "me@gmail.com",
            to: ["other@gmail.com"],
            cc: [],
            subject: "Re: Hi",
            body: "Reply",
            inReplyToMessageId: "<original@gmail.com>",
            references: ["<original@gmail.com>"],
            gmailThreadId: "thr-original",
            tokens: tokens,
            gmail: gmail,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments
        )

        XCTAssertEqual(result.messageId.rawValue, "acc-1:msg-reply-1")
        XCTAssertEqual(result.threadId.rawValue, "acc-1:thr-original")

        // Verify the POST body included a base64url-encoded MIME with the threading headers.
        guard case .post(let url, _, let body) = http.requests.first else {
            return XCTFail("expected POST")
        }
        XCTAssertTrue(url.absoluteString.contains("/messages/send"))
        struct Body: Decodable {
            let raw: String
            let threadId: String?
        }
        let parsed = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertEqual(parsed.threadId, "thr-original")
        // Decode the base64url MIME and check the threading headers landed.
        let decodedData = Data(base64Encoded: padBase64URL(parsed.raw))!
        let mime = String(data: decodedData, encoding: .utf8)!
        XCTAssertTrue(mime.contains("In-Reply-To: <original@gmail.com>"))
        XCTAssertTrue(mime.contains("References: <original@gmail.com>"))
        XCTAssertTrue(mime.contains("\r\n\r\nReply"))

        // Verify the sent message was upserted locally.
        let stored = try await storage.messages.get(id: MessageID("acc-1:msg-reply-1"))
        XCTAssertEqual(stored?.bodyText, "Reply")
    }

    func test_send_throwsSendFailedOnApiError() async throws {
        let storage = try TestStorage()
        _ = try await storage.seedAccount(email: "me@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "me@gmail.com")
        http.enqueue(json: "{}", status: 500)

        let gmail = GmailClient(http: http)
        do {
            _ = try await ReplySender.send(
                accountId: AccountID("acc-1"),
                accountEmail: "me@gmail.com",
                to: ["x@y.com"], cc: [],
                subject: "Re: Hi", body: "body",
                inReplyToMessageId: "<m@x>", references: ["<m@x>"],
                gmailThreadId: "thr-x",
                tokens: tokens,
                gmail: gmail,
                threads: storage.threads,
                messages: storage.messages,
                attachments: storage.attachments
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .sendFailed = error else { return XCTFail("expected .sendFailed, got \(error)") }
        }
    }

    /// Re-add base64url padding so Foundation's Data(base64Encoded:) accepts it.
    private func padBase64URL(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let r = t.count % 4
        if r > 0 { t.append(String(repeating: "=", count: 4 - r)) }
        return t
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/ReplySenderTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync --filter ReplySenderTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement ReplySender.swift**

```swift
import Foundation
import PigeonCore
import PigeonGmail

public enum ReplySender {
    public struct Result: Sendable {
        public let messageId: MessageID
        public let threadId: ThreadID
    }

    public static func send(
        accountId: AccountID,
        accountEmail: String,
        to: [String],
        cc: [String],
        subject: String,
        body: String,
        inReplyToMessageId: String,
        references: [String],
        gmailThreadId: String,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        threads: any ThreadRepository,
        messages: any MessageRepository,
        attachments: any AttachmentRepository
    ) async throws -> Result {
        let accessToken: String
        do {
            accessToken = try await tokens.accessToken(forEmail: accountEmail)
        } catch {
            throw SyncError.authFailed(accountId: accountId)
        }

        // Build the MIME.
        let mime: String
        do {
            mime = try MIMEBuilder.buildReply(
                from: accountEmail,
                to: to,
                cc: cc,
                subject: subject,
                inReplyToMessageId: inReplyToMessageId,
                references: references,
                body: body
            )
        } catch {
            throw SyncError.sendFailed(detail: "MIME construction failed: \(error)")
        }

        // POST.
        let sendResult: MessagesSendEndpoint.SendResult
        do {
            sendResult = try await gmail.messagesSend.send(
                accessToken: accessToken,
                rawMime: mime,
                threadId: gmailThreadId
            )
        } catch {
            throw SyncError.sendFailed(detail: "\(error)")
        }

        // Fetch the sent message back so we have the full body to upsert.
        let getResult: MessagesGetEndpoint.Result
        do {
            getResult = try await gmail.messagesGet.get(
                accessToken: accessToken,
                accountId: accountId,
                gmailMessageId: sendResult.id
            )
        } catch {
            // The reply went out successfully; we just couldn't fetch it back.
            // Return success — the next sync loop will pick it up via history.
            return Result(
                messageId: MessageID("\(accountId.rawValue):\(sendResult.id)"),
                threadId: ThreadID("\(accountId.rawValue):\(sendResult.threadId)")
            )
        }

        // Upsert the sent message + its thread + attachments.
        let thread = PigeonCore.Thread(
            id: getResult.message.threadId,
            accountId: accountId,
            gmailThreadId: gmailThreadId,
            subject: getResult.message.subject,
            snippet: getResult.message.snippet,
            lastMessageAt: getResult.message.receivedAt,
            messageCount: 1,
            isUnread: false
        )
        try await wrapStorage { try await threads.upsert([thread]) }
        try await wrapStorage { try await messages.upsert([getResult.message]) }
        try await wrapStorage { try await attachments.upsert(getResult.attachments) }

        return Result(
            messageId: getResult.message.id,
            threadId: getResult.message.threadId
        )
    }

    private static func wrapStorage(_ op: () async throws -> Void) async throws {
        do {
            try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonSync --filter ReplySenderTests 2>&1 | tail -15
```
Expected: `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~21 tests)**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add ReplySender (MIME build + send + upsert)"
```

---

## Task 8: MarkAsRead (UNREAD label removal)

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/MarkAsRead.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/MarkAsReadTests.swift`

When the user opens a thread, all unread messages in it should have the `UNREAD` label removed (via messages.modify) AND `is_read = 1` set locally.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class MarkAsReadTests: XCTestCase {
    private func setup() async throws -> (TestStorage, FakeGmailHTTPClient, FakeAccessTokenProvider, AccountID, ThreadID) {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com")
        let threadId = ThreadID("acc-1:thr-1")

        try await storage.labels.upsert([
            Label(id: LabelID("acc-1:INBOX"), accountId: accountId, gmailLabelId: "INBOX", name: "Inbox", type: .system),
            Label(id: LabelID("acc-1:UNREAD"), accountId: accountId, gmailLabelId: "UNREAD", name: "Unread", type: .system)
        ])
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: nil, snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 2, isUnread: true
        )])
        // Two unread, one read.
        try await storage.messages.upsert([
            Message(id: MessageID("acc-1:msg-1"), accountId: accountId, threadId: threadId,
                    gmailMessageId: "msg-1", fromAddress: nil, fromName: nil,
                    toAddresses: [], ccAddresses: [], subject: nil, snippet: nil,
                    bodyText: nil, bodyHtml: nil, receivedAt: Date(timeIntervalSince1970: 1),
                    isRead: false, isStarred: false, rawSize: nil),
            Message(id: MessageID("acc-1:msg-2"), accountId: accountId, threadId: threadId,
                    gmailMessageId: "msg-2", fromAddress: nil, fromName: nil,
                    toAddresses: [], ccAddresses: [], subject: nil, snippet: nil,
                    bodyText: nil, bodyHtml: nil, receivedAt: Date(timeIntervalSince1970: 2),
                    isRead: false, isStarred: false, rawSize: nil),
            Message(id: MessageID("acc-1:msg-3"), accountId: accountId, threadId: threadId,
                    gmailMessageId: "msg-3", fromAddress: nil, fromName: nil,
                    toAddresses: [], ccAddresses: [], subject: nil, snippet: nil,
                    bodyText: nil, bodyHtml: nil, receivedAt: Date(timeIntervalSince1970: 3),
                    isRead: true, isStarred: false, rawSize: nil)
        ])

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.test", forEmail: "u@gmail.com")
        return (storage, http, tokens, accountId, threadId)
    }

    func test_run_modifiesOnlyUnreadMessagesAndSetsIsRead() async throws {
        let (storage, http, tokens, _, threadId) = try await setup()

        // Two modify responses (one per unread message).
        http.enqueue(json: #"{"id": "msg-1"}"#)
        http.enqueue(json: #"{"id": "msg-2"}"#)

        let gmail = GmailClient(http: http)
        try await MarkAsRead.run(
            threadId: threadId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            messages: storage.messages
        )

        // Both unread messages should now be read.
        let m1 = try await storage.messages.get(id: MessageID("acc-1:msg-1"))
        let m2 = try await storage.messages.get(id: MessageID("acc-1:msg-2"))
        let m3 = try await storage.messages.get(id: MessageID("acc-1:msg-3"))
        XCTAssertEqual(m1?.isRead, true)
        XCTAssertEqual(m2?.isRead, true)
        XCTAssertEqual(m3?.isRead, true)  // unchanged

        // Two POSTs, no more.
        XCTAssertEqual(http.requests.count, 2)
    }

    func test_run_isNoOpWhenAllMessagesAlreadyRead() async throws {
        let (storage, _, tokens, _, threadId) = try await setup()

        // Mark both unread messages as read directly.
        try await storage.messages.setRead(messageId: MessageID("acc-1:msg-1"), isRead: true)
        try await storage.messages.setRead(messageId: MessageID("acc-1:msg-2"), isRead: true)

        let http = FakeGmailHTTPClient()
        let gmail = GmailClient(http: http)
        try await MarkAsRead.run(
            threadId: threadId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: gmail,
            messages: storage.messages
        )

        // No POSTs issued.
        XCTAssertEqual(http.requests.count, 0)
    }

    func test_run_throwsMarkAsReadFailedOnApiError() async throws {
        let (storage, http, tokens, _, threadId) = try await setup()
        http.enqueue(json: "{}", status: 500)

        let gmail = GmailClient(http: http)
        do {
            try await MarkAsRead.run(
                threadId: threadId,
                accountEmail: "u@gmail.com",
                tokens: tokens,
                gmail: gmail,
                messages: storage.messages
            )
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .markAsReadFailed = error else { return XCTFail("expected .markAsReadFailed, got \(error)") }
        }
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/MarkAsReadTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync --filter MarkAsReadTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement MarkAsRead.swift**

```swift
import Foundation
import PigeonCore
import PigeonGmail

public enum MarkAsRead {
    public static func run(
        threadId: ThreadID,
        accountEmail: String,
        tokens: any AccessTokenProvider,
        gmail: GmailClient,
        messages: any MessageRepository
    ) async throws {
        let allMessages = try await wrapStorageReturning {
            try await messages.list(threadId: threadId)
        }
        let unread = allMessages.filter { !$0.isRead }
        guard !unread.isEmpty else { return }  // nothing to do

        let accessToken: String
        do {
            accessToken = try await tokens.accessToken(forEmail: accountEmail)
        } catch {
            throw SyncError.markAsReadFailed(detail: "auth: \(error)")
        }

        for message in unread {
            do {
                try await gmail.messagesModify.modify(
                    accessToken: accessToken,
                    gmailMessageId: message.gmailMessageId,
                    addLabelIds: [],
                    removeLabelIds: ["UNREAD"]
                )
            } catch {
                throw SyncError.markAsReadFailed(detail: "modify \(message.gmailMessageId): \(error)")
            }

            try await wrapStorage {
                try await messages.setRead(messageId: message.id, isRead: true)
            }
        }
    }

    private static func wrapStorage(_ op: () async throws -> Void) async throws {
        do {
            try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }

    private static func wrapStorageReturning<T>(_ op: () async throws -> T) async throws -> T {
        do {
            return try await op()
        } catch {
            throw SyncError.storageError(detail: "\(error)")
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonSync --filter MarkAsReadTests 2>&1 | tail -15
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~24 tests)**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add MarkAsRead (UNREAD label removal + local update)"
```

---

## Task 9: AccountSyncCoordinator (per-account lifecycle)

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/AccountSyncCoordinator.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/AccountSyncCoordinatorTests.swift`

A coordinator owns a Task that polls every N seconds while `isActive`. Activate when the app becomes active; deactivate when it backgrounds. Exposes `syncNow()` (force an immediate incremental sync) and `runInitialIfNeeded()` (run initial sync if `sync_state` is empty).

For testability: the polling interval is injected. Tests use a tiny interval (or directly invoke `syncNow`).

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class AccountSyncCoordinatorTests: XCTestCase {
    private func makeCoordinator(_ storage: TestStorage, _ http: FakeGmailHTTPClient, _ tokens: FakeAccessTokenProvider, accountId: AccountID) -> AccountSyncCoordinator {
        AccountSyncCoordinator(
            accountId: accountId,
            accountEmail: "u@gmail.com",
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
    }

    func test_runInitialIfNeeded_runsWhenSyncStateAbsent() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")
        // labels.list + messages.list (empty)
        http.enqueue(json: #"{"labels": []}"#)
        http.enqueue(json: #"{"messages": []}"#)

        let coordinator = makeCoordinator(storage, http, tokens, accountId: accountId)
        try await coordinator.runInitialIfNeeded()

        let state = try await storage.syncState.get(accountId: accountId)
        XCTAssertEqual(state?.lastHistoryId, "100")
    }

    func test_runInitialIfNeeded_isNoOpWhenSyncStateExists() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "200",
            lastSyncAt: Date(), lastSyncStatus: .success, lastSyncError: nil
        ))

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let coordinator = makeCoordinator(storage, http, tokens, accountId: accountId)
        try await coordinator.runInitialIfNeeded()

        // No HTTP requests were issued (no labels.list, no messages.list).
        XCTAssertEqual(http.requests.count, 0)
    }

    func test_syncNow_runsIncrementalAndPostsNewMessageEvents() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "100",
            lastSyncAt: nil, lastSyncStatus: .success, lastSyncError: nil
        ))
        try await storage.labels.upsert([Label(
            id: LabelID("acc-1:INBOX"), accountId: accountId,
            gmailLabelId: "INBOX", name: "Inbox", type: .system
        )])

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        // history.list + messages.get
        http.enqueue(json: """
            {
              "history": [
                {"id": "101", "messagesAdded": [{"message": {"id": "msg-1", "threadId": "thr-1", "labelIds": ["INBOX"]}}]}
              ],
              "historyId": "200"
            }
            """)
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "labelIds": ["INBOX"],
              "internalDate": "1700000000000",
              "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
            }
            """)

        // Set up a notification observer to capture the event.
        let center = NotificationCenter()
        let received = await withCheckedContinuation { (continuation: CheckedContinuation<NewMessagesArrived?, Never>) in
            let observer = center.addObserver(
                forName: .pigeonNewMessagesArrived,
                object: nil,
                queue: nil
            ) { notification in
                let payload = notification.userInfo?[SyncEvents.payloadKey] as? NewMessagesArrived
                continuation.resume(returning: payload)
            }
            Task {
                let coordinator = AccountSyncCoordinator(
                    accountId: accountId,
                    accountEmail: "u@gmail.com",
                    tokens: tokens,
                    gmail: GmailClient(http: http),
                    accounts: storage.accounts,
                    labels: storage.labels,
                    threads: storage.threads,
                    messages: storage.messages,
                    attachments: storage.attachments,
                    syncState: storage.syncState,
                    notificationCenter: center
                )
                try? await coordinator.syncNow()
            }
            _ = observer
        }

        XCTAssertEqual(received?.accountId, accountId)
        XCTAssertEqual(received?.messageIds.count, 1)
    }

    func test_syncNow_runsInitialOnHistoryExpired() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "100",
            lastSyncAt: nil, lastSyncStatus: .success, lastSyncError: nil
        ))

        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        // history.list → 404 (expired)
        http.enqueue(json: "{}", status: 404)
        // initial sync: labels.list + messages.list (empty)
        http.enqueue(json: #"{"labels": []}"#)
        http.enqueue(json: #"{"messages": []}"#)

        let coordinator = makeCoordinator(storage, http, tokens, accountId: accountId)
        try await coordinator.syncNow()

        // Three requests: history.list, labels.list, messages.list.
        XCTAssertEqual(http.requests.count, 3)
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/AccountSyncCoordinatorTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync --filter AccountSyncCoordinatorTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement AccountSyncCoordinator.swift**

```swift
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

    /// Run InitialSync if `sync_state` has no `lastHistoryId` yet.
    public func runInitialIfNeeded() async throws {
        let existing = try await syncState.get(accountId: accountId)
        if existing?.lastHistoryId != nil { return }

        // Need the seed historyId from the account row.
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

    /// Force an immediate incremental sync. Falls back to InitialSync on
    /// historyExpired. Posts a NewMessagesArrived notification if any new
    /// messages landed.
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
                // Fall back to a full resync.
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

    /// Start the polling loop. No-op if already running.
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

    /// Stop the polling loop. Safe to call multiple times.
    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonSync --filter AccountSyncCoordinatorTests 2>&1 | tail -15
```
Expected: `Executed 4 tests, with 0 failures`.

If the notification-observer test is flaky on slow machines, increase the wait inside the test. If it's fundamentally racy (the Task may not have run before the observer subscription resolves), report DONE_WITH_CONCERNS — we can refactor to use AsyncStream-based event observation if needed.

- [ ] **Step 5: Verify full suite (~28 tests)**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add AccountSyncCoordinator with start/stop/syncNow lifecycle"
```

---

## Task 10: SyncManager (registry across accounts)

**Files:**
- Create: `Packages/PigeonSync/Sources/PigeonSync/SyncManager.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/SyncManagerTests.swift`

Owns one coordinator per account. Forwards lifecycle (start/stop all, syncNow for one) and the reply send + mark-as-read operations (which need account context).

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
import PigeonGmail
@testable import PigeonSync

final class SyncManagerTests: XCTestCase {
    func test_registerAccount_createsCoordinatorReachableByAccountId() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
        await manager.registerAccount(accountId: accountId, email: "u@gmail.com")

        // After register, manager.coordinator(forAccountId:) returns the instance.
        let coordinator = await manager.coordinator(forAccountId: accountId)
        XCTAssertNotNil(coordinator)
    }

    func test_unregisterAccount_stopsAndRemovesCoordinator() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com")
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
        await manager.registerAccount(accountId: accountId, email: "u@gmail.com")
        await manager.unregisterAccount(accountId: accountId)

        let coordinator = await manager.coordinator(forAccountId: accountId)
        XCTAssertNil(coordinator)
    }

    func test_syncNow_dispatchesToCoordinator() async throws {
        let storage = try TestStorage()
        let accountId = try await storage.seedAccount(email: "u@gmail.com", historyId: "100")
        try await storage.syncState.upsert(SyncState(
            accountId: accountId, lastHistoryId: "100",
            lastSyncAt: nil, lastSyncStatus: .success, lastSyncError: nil
        ))

        let http = FakeGmailHTTPClient()
        http.enqueue(json: #"{"historyId": "100"}"#)  // empty history page

        let tokens = FakeAccessTokenProvider()
        tokens.setToken("ya29.t", forEmail: "u@gmail.com")

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )
        await manager.registerAccount(accountId: accountId, email: "u@gmail.com")
        try await manager.syncNow(accountId: accountId)

        XCTAssertEqual(http.requests.count, 1)  // history.list
    }

    func test_syncNow_throwsConfigurationMissingForUnregisteredAccount() async throws {
        let storage = try TestStorage()
        let http = FakeGmailHTTPClient()
        let tokens = FakeAccessTokenProvider()

        let manager = SyncManager(
            tokens: tokens,
            gmail: GmailClient(http: http),
            accounts: storage.accounts,
            labels: storage.labels,
            threads: storage.threads,
            messages: storage.messages,
            attachments: storage.attachments,
            syncState: storage.syncState
        )

        do {
            try await manager.syncNow(accountId: AccountID("does-not-exist"))
            XCTFail("expected throw")
        } catch let error as SyncError {
            guard case .configurationMissing = error else { return XCTFail("expected .configurationMissing, got \(error)") }
        }
    }
}
```

Save as `Packages/PigeonSync/Tests/PigeonSyncTests/SyncManagerTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonSync --filter SyncManagerTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement SyncManager.swift**

```swift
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

    /// Start polling on every registered coordinator.
    public func startAll() async {
        for coordinator in coordinators.values {
            await coordinator.start()
        }
    }

    /// Stop polling on every registered coordinator.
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

    /// Convenience: send a reply for the given account.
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

    /// Convenience: mark all unread messages in a thread as read.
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
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonSync --filter SyncManagerTests 2>&1 | tail -15
```
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~32 tests)**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "sync: add SyncManager registering one coordinator per account"
```

---

## Task 11: Final verification — full suite + app build + inventory

**Files:** none modified.

- [ ] **Step 1: Run the full PigeonSync test suite**

```bash
swift test --package-path Packages/PigeonSync 2>&1 | tail -10
```
Expected: ~32 tests, 0 failures.

- [ ] **Step 2: Verify the app still builds**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Inventory check**

```bash
for f in \
  Packages/PigeonSync/Sources/PigeonSync/SyncError.swift \
  Packages/PigeonSync/Sources/PigeonSync/AccessTokenProvider.swift \
  Packages/PigeonSync/Sources/PigeonSync/SyncEvents.swift \
  Packages/PigeonSync/Sources/PigeonSync/InitialSync.swift \
  Packages/PigeonSync/Sources/PigeonSync/IncrementalSync.swift \
  Packages/PigeonSync/Sources/PigeonSync/ReplySender.swift \
  Packages/PigeonSync/Sources/PigeonSync/MarkAsRead.swift \
  Packages/PigeonSync/Sources/PigeonSync/AccountSyncCoordinator.swift \
  Packages/PigeonSync/Sources/PigeonSync/SyncManager.swift \
  Packages/PigeonSync/Tests/PigeonSyncTests/Helpers/FakeGmailHTTPClient.swift \
  Packages/PigeonSync/Tests/PigeonSyncTests/Helpers/FakeAccessTokenProvider.swift \
  Packages/PigeonSync/Tests/PigeonSyncTests/Helpers/TestStorage.swift; do
  test -f "$f" && echo "OK $f" || echo "MISSING $f"
done
```
Expected: 12 lines of `OK ...`.

- [ ] **Step 4: Confirm placeholder removed**

```bash
test ! -f Packages/PigeonSync/Sources/PigeonSync/_PigeonSync.swift && echo "OK source placeholder gone" || echo "FAIL"
test ! -f Packages/PigeonSync/Tests/PigeonSyncTests/_PigeonSyncTests.swift && echo "OK test placeholder gone" || echo "FAIL"
```

- [ ] **Step 5: Verify working tree clean**

```bash
git status --porcelain
```
Expected: empty.

- [ ] **Step 6: Report**

Report: "Plan E complete. PigeonSync orchestrates Auth + Gmail + Storage across ~32 tests. Initial sync, incremental sync, reply send, mark-as-read, per-account coordinators, and a top-level SyncManager all wired and tested. Ready for Plan F (PigeonUI + app integration)."

---

## Self-Review Notes

- **Spec §8 coverage:** Initial sync (labels + paged inbox + per-message get + sync_state seeding) → Task 5. Incremental sync (history.list + delta application + historyExpired fallback) → Task 6. Reply send (MIME + send + upsert) → Task 7. Mark-as-read (modify each unread + local update) → Task 8. Per-account coordinator (start/stop/syncNow/runInitialIfNeeded) → Task 9. Top-level SyncManager → Task 10. NewMessagesArrived NotificationCenter event → Task 3 + posted from Task 9.
- **One deliberate spec deviation:** Plan does NOT call `users.getProfile` at the end of initial sync (spec §8 step 5). Instead we use `account.historyId` captured at OAuth time as the initial `sync_state.last_history_id`. This is documented in the architecture preamble. The trade-off (occasional re-discovery of messages we just fetched, handled by idempotent upsert) is acceptable for MVP and avoids needing to add a profile endpoint to PigeonGmail.
- **Spec §10 errors:** `SyncError` conforms to PigeonError. `authFailed` carries `accountId` and surfaces as `.reauthenticate(...)`. `historyExpired` also surfaces as `.reauthenticate(...)` so the UI can prompt — though the actual recovery is a full resync (coordinator handles automatically).
- **Spec §11 testing:** every operation tested with FakeGmailHTTPClient + FakeAccessTokenProvider + real GRDB in-memory storage. No live API calls. Background sync is NOT in MVP and not tested.
- **Type consistency:** Composite IDs (`"\(accountId.rawValue):\(gmailMessageId)"`) used identically in InitialSync, IncrementalSync, and ReplySender. SyncState writes use the same enum cases (`.success`/`.error`/`.inProgress` from PigeonCore).
- **Concurrency:** `AccountSyncCoordinator` is an actor (mutable polling task state). `SyncManager` is an actor (mutable coordinator dictionary). Both safe under Swift 6 strict.
- **One known fragility:** The thread-ID-decomposition trick (`dropFirst(accountId.rawValue.count + 1)`) used in InitialSync and IncrementalSync to recover `gmailThreadId` from `ThreadID` is fragile if account IDs ever contain colons. UUIDs don't, so it's fine for MVP — but flag if you introduce non-UUID account IDs.
- **Things deliberately deferred:** Background sync (Plan F lifecycle wiring), threads.get endpoint (we synthesize thread rows from messages), batch message-get (sequential gets are fine for MVP volumes), retry-with-backoff (a single-pass error surface), os.Logger calls (recurring concern from Plans B/C/D — should land before Plan F).
- **No placeholders:** scanned for TBD/TODO — none present.
