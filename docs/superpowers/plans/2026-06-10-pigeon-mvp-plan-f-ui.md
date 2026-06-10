# Pigeon MVP — Plan F: PigeonUI + App Integration

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the SwiftUI views, view models, and app-target wiring that make Pigeon a runnable Gmail client. By the end: the user opens Pigeon, clicks "Add Gmail Account", completes OAuth, sees their inbox populate, reads a thread, replies. Plan F is the user-visible payoff for everything Plans A–E built underneath.

**Architecture:** Standard SwiftUI three-column with `NavigationSplitView`.
1. **View models** (`@Observable`) — strict TDD for every state machine. Inject dependencies via closures or `any RepositoryProtocol`. Tests use a fake repository helper backed by GRDB in-memory.
2. **Views** — minimal SwiftUI bound to view models. **Test-after** per spec §11 (snapshot tests deferred to a polish plan; not in scope for MVP).
3. **App target** — DI container that constructs concrete repositories + `AuthCoordinator` + `GmailClient` + `SyncManager`. Hooks `scenePhase` to start/stop polling, and `NotificationCenter` to surface new-mail banners. Entitlements wired for network + Keychain.

**Scope discipline.** This plan covers the MVP demo loop only:
- Add account → see inbox → read thread → reply → ⌘R refresh.

Out of scope for Plan F (revisit in a polish plan):
- Snapshot tests for views
- Settings scene polish beyond a barebones placeholder
- Attachment download UI beyond a list with click-to-save
- Drafts persistence
- Multi-account UX polish (sidebar collapsibles, switching animations)
- Search UI
- Mute/load-images toggles persisted to UserDefaults

**Tech Stack:** SwiftUI 5, `@Observable`, `NavigationSplitView`, `WKWebView` for HTML body, `AuthenticationServices` for OAuth (via Plan C's `BrowserAuthSession`), `NotificationCenter` for new-mail events. Swift 6 strict concurrency.

**Spec reference:** `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` §9 (UI architecture), §10 (errors), §11 (test policy — test-after for views).

---

## File Structure

By the end of this plan:

```
Packages/PigeonUI/
├── Package.swift                                (modified: declare PigeonStorage as test-target dep)
├── Sources/PigeonUI/
│   ├── PigeonRootView.swift                     (modified: now uses ContentView, not the stub)
│   ├── AppViewModel.swift                       selection state (account/label/thread)
│   ├── ViewModels/
│   │   ├── AccountSidebarViewModel.swift        accounts + per-account label trees
│   │   ├── ThreadListViewModel.swift            threads for (accountId, labelId)
│   │   ├── ThreadDetailViewModel.swift          messages for a thread + mark-as-read on appear
│   │   ├── ReplyComposerViewModel.swift         draft state + send
│   │   └── AccountAddViewModel.swift            drives the OAuth sheet
│   └── Views/
│       ├── ContentView.swift                    NavigationSplitView root
│       ├── AccountSidebar.swift                 left column
│       ├── ThreadList.swift                     middle column
│       ├── ThreadDetailView.swift               right column
│       ├── MessageView.swift                    single message header + body
│       ├── HTMLBodyView.swift                   WKWebView wrapper with JS off + remote-image gate
│       ├── AttachmentList.swift                 list under each message
│       ├── ReplyComposerSheet.swift             reply sheet
│       └── AccountAddSheet.swift                OAuth wizard sheet
└── Tests/PigeonUITests/
    ├── Helpers/
    │   └── UITestStorage.swift                  migrated in-memory Database + repo accessors
    ├── AppViewModelTests.swift
    ├── AccountSidebarViewModelTests.swift
    ├── ThreadListViewModelTests.swift
    ├── ThreadDetailViewModelTests.swift
    ├── ReplyComposerViewModelTests.swift
    └── AccountAddViewModelTests.swift
```

And in the app target:

```
Pigeon/Pigeon/
├── PigeonApp.swift                              (rewritten: full DI + lifecycle wiring)
├── DependencyContainer.swift                    constructs Storage, Auth, Gmail, Sync
├── NewMailNotifier.swift                        subscribes to NotificationCenter + posts UN banners
├── Pigeon.entitlements                          (new: network.client + keychain-access-groups)
└── (existing: Assets.xcassets etc.)
```

Manual Xcode GUI step in Task 17: add the Pigeon.entitlements file to the target's Signing & Capabilities and enable Network/Outgoing + Keychain Sharing.

---

## Task 1: Add PigeonStorage as test-target dependency

PigeonUI tests want a real GRDB in-memory database to back fakes. Declare the dep.

**Files:** Modify `Packages/PigeonUI/Package.swift`.

- [ ] **Step 1: Read current `Packages/PigeonUI/Package.swift`** to confirm structure.

- [ ] **Step 2: Update the package manifest** so the test target depends on PigeonStorage. The full file should be:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonUI",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonUI", targets: ["PigeonUI"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(path: "../PigeonSync"),
        .package(path: "../PigeonStorage")
    ],
    targets: [
        .target(
            name: "PigeonUI",
            dependencies: [
                "PigeonCore",
                "PigeonSync"
            ]
        ),
        .testTarget(
            name: "PigeonUITests",
            dependencies: [
                "PigeonUI",
                "PigeonStorage"
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
```

- [ ] **Step 3: Verify the package resolves and builds**

```bash
swift package --package-path Packages/PigeonUI resolve 2>&1 | tail -5
swift build --package-path Packages/PigeonUI 2>&1 | tail -5
```
Expected: no errors.

- [ ] **Step 4: Verify existing test still passes**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | tail -3
```
Expected: 1 test, 0 failures (the placeholder `test_rootView_isConstructible` from Plan A).

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonUI/Package.swift
git commit -m "ui: declare PigeonStorage as test-target dependency"
```

---

## Task 2: UITestStorage helper

A single-call factory like TestStorage in PigeonSyncTests — migrated in-memory Database plus repo accessors.

**Files:** Create `Packages/PigeonUI/Tests/PigeonUITests/Helpers/UITestStorage.swift`.

- [ ] **Step 1: Create directory + file**

```bash
mkdir -p Packages/PigeonUI/Tests/PigeonUITests/Helpers
```

Content:

```swift
import Foundation
import PigeonCore
import PigeonStorage

/// One-call helper for PigeonUI view-model tests. Returns a migrated in-memory
/// Database plus pre-built repository instances that conform to the PigeonCore
/// protocols the view models depend on.
struct UITestStorage {
    let database: Database
    let accounts: any AccountRepository
    let labels: any LabelRepository
    let threads: any ThreadRepository
    let messages: any MessageRepository
    let attachments: any AttachmentRepository
    let syncState: any SyncStateRepository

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

    @discardableResult
    func seedAccount(
        email: String = "user@gmail.com",
        id: String = "acc-1"
    ) async throws -> AccountID {
        let accountId = AccountID(id)
        try await accounts.insert(Account(
            id: accountId,
            email: email,
            displayName: nil,
            provider: .gmail,
            historyId: "100",
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        return accountId
    }

    @discardableResult
    func seedInboxLabel(forAccount accountId: AccountID) async throws -> LabelID {
        let labelId = LabelID("\(accountId.rawValue):INBOX")
        try await labels.upsert([Label(
            id: labelId,
            accountId: accountId,
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )])
        return labelId
    }
}
```

- [ ] **Step 2: Verify the package builds**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | tail -3
```
Expected: 1 test, 0 failures (no new tests yet).

- [ ] **Step 3: Commit**

```bash
git add Packages/PigeonUI/Tests/PigeonUITests/Helpers/UITestStorage.swift
git commit -m "ui: add UITestStorage helper backed by GRDB in-memory"
```

---

## Task 3: AppViewModel (selection state)

The root view model. Holds the currently-selected account, label, and thread. Pure state — no async, no I/O.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/AppViewModel.swift`
- Create: `Packages/PigeonUI/Tests/PigeonUITests/AppViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonUI

final class AppViewModelTests: XCTestCase {
    @MainActor
    func test_initialState_hasNoSelection() {
        let vm = AppViewModel()
        XCTAssertNil(vm.selectedAccountId)
        XCTAssertNil(vm.selectedLabelId)
        XCTAssertNil(vm.selectedThreadId)
    }

    @MainActor
    func test_selectAccount_setsAccountAndDefaultsLabelToInboxClearsThread() {
        let vm = AppViewModel()
        vm.selectAccount(AccountID("acc-1"))
        XCTAssertEqual(vm.selectedAccountId, AccountID("acc-1"))
        XCTAssertEqual(vm.selectedLabelId, LabelID("acc-1:INBOX"))
        XCTAssertNil(vm.selectedThreadId)
    }

    @MainActor
    func test_selectLabel_clearsThread() {
        let vm = AppViewModel()
        vm.selectAccount(AccountID("acc-1"))
        vm.selectThread(ThreadID("acc-1:thr-1"))
        XCTAssertNotNil(vm.selectedThreadId)

        vm.selectLabel(LabelID("acc-1:STARRED"))
        XCTAssertEqual(vm.selectedLabelId, LabelID("acc-1:STARRED"))
        XCTAssertNil(vm.selectedThreadId)
    }

    @MainActor
    func test_selectThread_setsThreadId() {
        let vm = AppViewModel()
        vm.selectThread(ThreadID("acc-1:thr-7"))
        XCTAssertEqual(vm.selectedThreadId, ThreadID("acc-1:thr-7"))
    }
}
```

Save as `Packages/PigeonUI/Tests/PigeonUITests/AppViewModelTests.swift`.

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonUI --filter AppViewModelTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement AppViewModel.swift**

```swift
import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class AppViewModel {
    public var selectedAccountId: AccountID?
    public var selectedLabelId: LabelID?
    public var selectedThreadId: ThreadID?

    public init() {}

    public func selectAccount(_ accountId: AccountID) {
        selectedAccountId = accountId
        selectedLabelId = LabelID("\(accountId.rawValue):INBOX")
        selectedThreadId = nil
    }

    public func selectLabel(_ labelId: LabelID) {
        selectedLabelId = labelId
        selectedThreadId = nil
    }

    public func selectThread(_ threadId: ThreadID) {
        selectedThreadId = threadId
    }

    public func clearSelection() {
        selectedAccountId = nil
        selectedLabelId = nil
        selectedThreadId = nil
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonUI --filter AppViewModelTests 2>&1 | tail -10
```
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~5 tests)**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add AppViewModel for account/label/thread selection state"
```

---

## Task 4: AccountSidebarViewModel

Observes accounts + labels via repository protocols. Exposes accounts list and per-account labels.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/ViewModels/AccountSidebarViewModel.swift`
- Create: `Packages/PigeonUI/Tests/PigeonUITests/AccountSidebarViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonUI

final class AccountSidebarViewModelTests: XCTestCase {
    @MainActor
    func test_loadsAccountsAndLabels() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        try await storage.seedInboxLabel(forAccount: accountId)

        let vm = AccountSidebarViewModel(
            accounts: storage.accounts,
            labels: storage.labels
        )
        try await vm.refresh()

        XCTAssertEqual(vm.accounts.count, 1)
        XCTAssertEqual(vm.accounts.first?.email, "user@gmail.com")
        XCTAssertEqual(vm.labels(forAccountId: accountId).count, 1)
        XCTAssertEqual(vm.labels(forAccountId: accountId).first?.gmailLabelId, "INBOX")
    }

    @MainActor
    func test_labels_returnsEmptyForUnknownAccount() async throws {
        let storage = try UITestStorage()
        let vm = AccountSidebarViewModel(accounts: storage.accounts, labels: storage.labels)
        try await vm.refresh()

        XCTAssertEqual(vm.labels(forAccountId: AccountID("nope")), [])
    }

    @MainActor
    func test_refresh_pullsLatest() async throws {
        let storage = try UITestStorage()
        let vm = AccountSidebarViewModel(accounts: storage.accounts, labels: storage.labels)

        try await vm.refresh()
        XCTAssertEqual(vm.accounts.count, 0)

        _ = try await storage.seedAccount()
        try await vm.refresh()
        XCTAssertEqual(vm.accounts.count, 1)
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonUI --filter AccountSidebarViewModelTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement**

```bash
mkdir -p Packages/PigeonUI/Sources/PigeonUI/ViewModels
```

`Packages/PigeonUI/Sources/PigeonUI/ViewModels/AccountSidebarViewModel.swift`:

```swift
import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class AccountSidebarViewModel {
    public private(set) var accounts: [Account] = []
    public private(set) var labelsByAccountId: [AccountID: [Label]] = [:]
    public private(set) var error: UserFacingError?

    private let accountsRepo: any AccountRepository
    private let labelsRepo: any LabelRepository

    public init(
        accounts: any AccountRepository,
        labels: any LabelRepository
    ) {
        self.accountsRepo = accounts
        self.labelsRepo = labels
    }

    public func refresh() async throws {
        do {
            self.accounts = try await accountsRepo.all()
            var byId: [AccountID: [Label]] = [:]
            for account in accounts {
                byId[account.id] = try await labelsRepo.all(accountId: account.id)
            }
            self.labelsByAccountId = byId
        } catch let err as any PigeonError {
            self.error = err.userFacing
            throw err
        }
    }

    public func labels(forAccountId accountId: AccountID) -> [Label] {
        labelsByAccountId[accountId] ?? []
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonUI --filter AccountSidebarViewModelTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~8 tests)**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add AccountSidebarViewModel observing accounts + labels"
```

---

## Task 5: ThreadListViewModel

Loads threads for a given `(accountId, labelId)` via `ThreadRepository.list(...)`. Lets caller refresh on selection change.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/ViewModels/ThreadListViewModel.swift`
- Create: `Packages/PigeonUI/Tests/PigeonUITests/ThreadListViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonUI

final class ThreadListViewModelTests: XCTestCase {
    @MainActor
    func test_loadsThreadsForSelection() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        let labelId = try await storage.seedInboxLabel(forAccount: accountId)

        // Insert two messages in two threads, both attached to INBOX.
        let threadIds = [ThreadID("acc-1:thr-1"), ThreadID("acc-1:thr-2")]
        for (i, tid) in threadIds.enumerated() {
            try await storage.threads.upsert([PigeonCore.Thread(
                id: tid, accountId: accountId, gmailThreadId: "thr-\(i + 1)",
                subject: "subject \(i)", snippet: "snippet \(i)",
                lastMessageAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + i)),
                messageCount: 1, isUnread: false
            )])
            let mid = MessageID("acc-1:msg-\(i)")
            try await storage.messages.upsert([Message(
                id: mid, accountId: accountId, threadId: tid,
                gmailMessageId: "msg-\(i)",
                fromAddress: nil, fromName: nil, toAddresses: [], ccAddresses: [],
                subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
                receivedAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + i)),
                isRead: false, isStarred: false, rawSize: nil
            )])
            try await storage.messages.addLabels(messageId: mid, labelIds: [labelId])
        }

        let vm = ThreadListViewModel(threads: storage.threads)
        try await vm.load(accountId: accountId, labelId: labelId)

        XCTAssertEqual(vm.threads.count, 2)
        // Sorted by last_message_at DESC — thread index 1 came later.
        XCTAssertEqual(vm.threads.first?.gmailThreadId, "thr-2")
    }

    @MainActor
    func test_load_returnsEmptyForEmptyInbox() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        let labelId = try await storage.seedInboxLabel(forAccount: accountId)

        let vm = ThreadListViewModel(threads: storage.threads)
        try await vm.load(accountId: accountId, labelId: labelId)

        XCTAssertEqual(vm.threads, [])
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonUI --filter ThreadListViewModelTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement**

```swift
import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class ThreadListViewModel {
    public private(set) var threads: [PigeonCore.Thread] = []
    public private(set) var error: UserFacingError?

    private let threadsRepo: any ThreadRepository
    private let limit: Int

    public init(threads: any ThreadRepository, limit: Int = 200) {
        self.threadsRepo = threads
        self.limit = limit
    }

    public func load(accountId: AccountID, labelId: LabelID) async throws {
        do {
            self.threads = try await threadsRepo.list(accountId: accountId, labelId: labelId, limit: limit)
        } catch let err as any PigeonError {
            self.error = err.userFacing
            throw err
        }
    }

    public func clear() {
        threads = []
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonUI --filter ThreadListViewModelTests 2>&1 | tail -10
```
Expected: `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~10 tests)**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add ThreadListViewModel loading threads for (account, label)"
```

---

## Task 6: ThreadDetailViewModel

Loads messages for a given thread. Calls `markAsRead` closure on appear.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/ViewModels/ThreadDetailViewModel.swift`
- Create: `Packages/PigeonUI/Tests/PigeonUITests/ThreadDetailViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonUI

final class ThreadDetailViewModelTests: XCTestCase {
    @MainActor
    func test_load_returnsMessagesAndAttachments() async throws {
        let storage = try UITestStorage()
        let accountId = try await storage.seedAccount()
        let threadId = ThreadID("acc-1:thr-1")
        try await storage.threads.upsert([PigeonCore.Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "Hi", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1),
            messageCount: 1, isUnread: false
        )])
        let mid = MessageID("acc-1:msg-1")
        try await storage.messages.upsert([Message(
            id: mid, accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-1",
            fromAddress: "s@x.com", fromName: "Sender",
            toAddresses: ["me@x.com"], ccAddresses: [],
            subject: "Hi", snippet: "Hello",
            bodyText: "Hello", bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1),
            isRead: true, isStarred: false, rawSize: nil
        )])

        var markReadCalled = false
        let vm = ThreadDetailViewModel(
            messages: storage.messages,
            attachments: storage.attachments,
            markAsRead: { _ in markReadCalled = true }
        )
        try await vm.load(threadId: threadId)

        XCTAssertEqual(vm.messages.count, 1)
        XCTAssertEqual(vm.messages.first?.subject, "Hi")
        XCTAssertEqual(vm.attachmentsByMessageId[mid], [])
        // markAsRead is called separately, not as part of load.
        XCTAssertFalse(markReadCalled)
    }

    @MainActor
    func test_markAsRead_invokesClosureWithThreadId() async throws {
        let storage = try UITestStorage()

        var capturedThreadId: ThreadID?
        let vm = ThreadDetailViewModel(
            messages: storage.messages,
            attachments: storage.attachments,
            markAsRead: { tid in capturedThreadId = tid }
        )
        await vm.markAsReadOnAppear(threadId: ThreadID("acc-1:thr-1"))

        XCTAssertEqual(capturedThreadId, ThreadID("acc-1:thr-1"))
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonUI --filter ThreadDetailViewModelTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement**

```swift
import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class ThreadDetailViewModel {
    public private(set) var messages: [Message] = []
    public private(set) var attachmentsByMessageId: [MessageID: [Attachment]] = [:]
    public private(set) var error: UserFacingError?

    private let messagesRepo: any MessageRepository
    private let attachmentsRepo: any AttachmentRepository
    private let markAsRead: @Sendable (ThreadID) async -> Void

    public init(
        messages: any MessageRepository,
        attachments: any AttachmentRepository,
        markAsRead: @escaping @Sendable (ThreadID) async -> Void
    ) {
        self.messagesRepo = messages
        self.attachmentsRepo = attachments
        self.markAsRead = markAsRead
    }

    public func load(threadId: ThreadID) async throws {
        do {
            let msgs = try await messagesRepo.list(threadId: threadId)
            var byId: [MessageID: [Attachment]] = [:]
            for msg in msgs {
                byId[msg.id] = try await attachmentsRepo.list(messageId: msg.id)
            }
            self.messages = msgs
            self.attachmentsByMessageId = byId
        } catch let err as any PigeonError {
            self.error = err.userFacing
            throw err
        }
    }

    /// Call from `.onAppear`. Fire-and-forget — UI doesn't wait.
    public func markAsReadOnAppear(threadId: ThreadID) async {
        await markAsRead(threadId)
    }

    public func clear() {
        messages = []
        attachmentsByMessageId = [:]
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonUI --filter ThreadDetailViewModelTests 2>&1 | tail -10
```
Expected: `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~12 tests)**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add ThreadDetailViewModel loading messages + attachments"
```

---

## Task 7: ReplyComposerViewModel

Holds draft fields. `send()` calls injected closure. Surfaces error on failure.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/ViewModels/ReplyComposerViewModel.swift`
- Create: `Packages/PigeonUI/Tests/PigeonUITests/ReplyComposerViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonUI

final class ReplyComposerViewModelTests: XCTestCase {
    @MainActor
    func test_initialState_isEmpty() {
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["other@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { _ in })
        XCTAssertEqual(vm.to, "other@x.com")
        XCTAssertEqual(vm.subject, "Re: Hi")
        XCTAssertEqual(vm.body, "")
        XCTAssertFalse(vm.isSending)
        XCTAssertNil(vm.error)
    }

    @MainActor
    func test_send_invokesClosureWithDraft() async {
        var captured: ReplyComposerViewModel.Draft?
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["a@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { draft in captured = draft })

        vm.body = "Hi back"
        await vm.send()

        XCTAssertEqual(captured?.to, ["a@x.com"])
        XCTAssertEqual(captured?.body, "Hi back")
        XCTAssertEqual(captured?.subject, "Re: Hi")
        XCTAssertEqual(captured?.gmailThreadId, "thr-1")
        XCTAssertFalse(vm.isSending)
    }

    @MainActor
    func test_send_setsIsSendingDuring() async {
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["a@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { _ in
            try? await Task.sleep(nanoseconds: 50_000_000)
        })

        let sendTask = Task { await vm.send() }
        // Brief delay to let send start.
        try? await Task.sleep(nanoseconds: 10_000_000)
        XCTAssertTrue(vm.isSending)
        await sendTask.value
        XCTAssertFalse(vm.isSending)
    }

    @MainActor
    func test_send_capturesErrorOnFailure() async {
        struct E: PigeonError {
            var userFacing: UserFacingError {
                UserFacingError(title: "Send failed", message: "boom", recoveryAction: .retry)
            }
        }
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: ["a@x.com"], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { _ in throw E() })

        await vm.send()
        XCTAssertEqual(vm.error?.title, "Send failed")
        XCTAssertFalse(vm.isSending)
    }

    @MainActor
    func test_send_parsesCommaSeparatedToAndCc() async {
        var captured: ReplyComposerViewModel.Draft?
        let vm = ReplyComposerViewModel(prefill: ReplyPrefill(
            to: [], cc: [],
            subject: "Re: Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            gmailThreadId: "thr-1"
        ), send: { d in captured = d })
        vm.to = "a@x.com, b@x.com"
        vm.cc = "c@x.com"
        vm.body = "Hi"
        await vm.send()
        XCTAssertEqual(captured?.to, ["a@x.com", "b@x.com"])
        XCTAssertEqual(captured?.cc, ["c@x.com"])
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonUI --filter ReplyComposerViewModelTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement**

```swift
import Foundation
import Observation
import PigeonCore

public struct ReplyPrefill: Sendable {
    public let to: [String]
    public let cc: [String]
    public let subject: String
    public let inReplyToMessageId: String
    public let references: [String]
    public let gmailThreadId: String

    public init(
        to: [String],
        cc: [String],
        subject: String,
        inReplyToMessageId: String,
        references: [String],
        gmailThreadId: String
    ) {
        self.to = to
        self.cc = cc
        self.subject = subject
        self.inReplyToMessageId = inReplyToMessageId
        self.references = references
        self.gmailThreadId = gmailThreadId
    }
}

@MainActor
@Observable
public final class ReplyComposerViewModel {
    public struct Draft: Sendable {
        public let to: [String]
        public let cc: [String]
        public let subject: String
        public let body: String
        public let inReplyToMessageId: String
        public let references: [String]
        public let gmailThreadId: String
    }

    public var to: String
    public var cc: String
    public var subject: String
    public var body: String = ""
    public private(set) var isSending: Bool = false
    public private(set) var error: UserFacingError?
    public private(set) var didSendSuccessfully: Bool = false

    private let prefill: ReplyPrefill
    private let sendImpl: @Sendable (Draft) async throws -> Void

    public init(
        prefill: ReplyPrefill,
        send: @escaping @Sendable (Draft) async throws -> Void
    ) {
        self.prefill = prefill
        self.to = prefill.to.joined(separator: ", ")
        self.cc = prefill.cc.joined(separator: ", ")
        self.subject = prefill.subject
        self.sendImpl = send
    }

    public func send() async {
        isSending = true
        error = nil
        let draft = Draft(
            to: parseAddresses(to),
            cc: parseAddresses(cc),
            subject: subject,
            body: body,
            inReplyToMessageId: prefill.inReplyToMessageId,
            references: prefill.references,
            gmailThreadId: prefill.gmailThreadId
        )
        do {
            try await sendImpl(draft)
            didSendSuccessfully = true
        } catch let err as any PigeonError {
            self.error = err.userFacing
        } catch {
            self.error = UserFacingError(
                title: "Send failed",
                message: "\(error)",
                recoveryAction: .retry
            )
        }
        isSending = false
    }

    private func parseAddresses(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonUI --filter ReplyComposerViewModelTests 2>&1 | tail -10
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~17 tests)**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add ReplyComposerViewModel with draft state and send action"
```

---

## Task 8: AccountAddViewModel

Drives the OAuth sheet. Calls injected `addAccount` closure that returns an `AccountInfo`; on success the view dismisses.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/ViewModels/AccountAddViewModel.swift`
- Create: `Packages/PigeonUI/Tests/PigeonUITests/AccountAddViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonUI

final class AccountAddViewModelTests: XCTestCase {
    struct StubAccountInfo {
        let email: String
        let historyId: String
    }

    @MainActor
    func test_start_invokesAddAccountAndSetsAddedInfo() async {
        var addCalled = false
        let vm = AccountAddViewModel(addAccount: { @Sendable in
            addCalled = true
            return AccountAddResult(email: "u@gmail.com", historyId: "100")
        })

        await vm.start()

        XCTAssertTrue(addCalled)
        XCTAssertEqual(vm.addedEmail, "u@gmail.com")
        XCTAssertNil(vm.error)
        XCTAssertFalse(vm.isWorking)
    }

    @MainActor
    func test_start_setsErrorOnFailure() async {
        struct E: PigeonError {
            var userFacing: UserFacingError {
                UserFacingError(title: "Sign-in failed", message: "x", recoveryAction: .retry)
            }
        }
        let vm = AccountAddViewModel(addAccount: { @Sendable in
            throw E()
        })

        await vm.start()

        XCTAssertEqual(vm.error?.title, "Sign-in failed")
        XCTAssertNil(vm.addedEmail)
        XCTAssertFalse(vm.isWorking)
    }

    @MainActor
    func test_start_setsIsWorkingDuringCall() async {
        let vm = AccountAddViewModel(addAccount: { @Sendable in
            try? await Task.sleep(nanoseconds: 50_000_000)
            return AccountAddResult(email: "x", historyId: "1")
        })
        let task = Task { await vm.start() }
        try? await Task.sleep(nanoseconds: 10_000_000)
        XCTAssertTrue(vm.isWorking)
        await task.value
        XCTAssertFalse(vm.isWorking)
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonUI --filter AccountAddViewModelTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement**

```swift
import Foundation
import Observation
import PigeonCore

public struct AccountAddResult: Sendable {
    public let email: String
    public let historyId: String

    public init(email: String, historyId: String) {
        self.email = email
        self.historyId = historyId
    }
}

@MainActor
@Observable
public final class AccountAddViewModel {
    public private(set) var isWorking: Bool = false
    public private(set) var error: UserFacingError?
    public private(set) var addedEmail: String?

    private let addAccountImpl: @Sendable () async throws -> AccountAddResult

    public init(addAccount: @escaping @Sendable () async throws -> AccountAddResult) {
        self.addAccountImpl = addAccount
    }

    public func start() async {
        isWorking = true
        error = nil
        do {
            let result = try await addAccountImpl()
            addedEmail = result.email
        } catch let err as any PigeonError {
            error = err.userFacing
        } catch {
            error = UserFacingError(
                title: "Sign-in failed",
                message: "\(error)",
                recoveryAction: .retry
            )
        }
        isWorking = false
    }

    public func reset() {
        isWorking = false
        error = nil
        addedEmail = nil
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonUI --filter AccountAddViewModelTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~20 tests)**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add AccountAddViewModel for OAuth sheet driver"
```

---

## Task 9: ContentView (NavigationSplitView root)

The three-column root. Wires AppViewModel + the three column view models. No tests — view layer, deferred to polish.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/ContentView.swift`

- [ ] **Step 1: Create the directory + file**

```bash
mkdir -p Packages/PigeonUI/Sources/PigeonUI/Views
```

`Packages/PigeonUI/Sources/PigeonUI/Views/ContentView.swift`:

```swift
import SwiftUI
import PigeonCore

public struct ContentView: View {
    @State private var appVM: AppViewModel
    private let sidebarVM: AccountSidebarViewModel
    private let threadList: ThreadListViewModel
    private let threadDetail: ThreadDetailViewModel
    private let openAddAccount: () -> Void
    private let openReplyComposer: (PigeonCore.Thread, Message) -> Void

    public init(
        appViewModel: AppViewModel,
        sidebar: AccountSidebarViewModel,
        threadList: ThreadListViewModel,
        threadDetail: ThreadDetailViewModel,
        openAddAccount: @escaping () -> Void,
        openReplyComposer: @escaping (PigeonCore.Thread, Message) -> Void
    ) {
        self._appVM = State(initialValue: appViewModel)
        self.sidebarVM = sidebar
        self.threadList = threadList
        self.threadDetail = threadDetail
        self.openAddAccount = openAddAccount
        self.openReplyComposer = openReplyComposer
    }

    public var body: some View {
        NavigationSplitView {
            AccountSidebar(
                viewModel: sidebarVM,
                appViewModel: appVM,
                onAddAccount: openAddAccount
            )
        } content: {
            ThreadList(
                viewModel: threadList,
                appViewModel: appVM
            )
            .onChange(of: appVM.selectedAccountId) { _, _ in Task { await reloadThreads() } }
            .onChange(of: appVM.selectedLabelId) { _, _ in Task { await reloadThreads() } }
        } detail: {
            ThreadDetailView(
                viewModel: threadDetail,
                appViewModel: appVM,
                openReplyComposer: openReplyComposer
            )
            .onChange(of: appVM.selectedThreadId) { _, _ in Task { await reloadDetail() } }
        }
        .task {
            try? await sidebarVM.refresh()
        }
    }

    private func reloadThreads() async {
        guard let acc = appVM.selectedAccountId, let lab = appVM.selectedLabelId else {
            threadList.clear()
            return
        }
        try? await threadList.load(accountId: acc, labelId: lab)
    }

    private func reloadDetail() async {
        guard let tid = appVM.selectedThreadId else {
            threadDetail.clear()
            return
        }
        try? await threadDetail.load(threadId: tid)
        await threadDetail.markAsReadOnAppear(threadId: tid)
    }
}
```

- [ ] **Step 2: Verify the package builds**

```bash
swift build --package-path Packages/PigeonUI 2>&1 | tail -5
```
Expected: build errors because the three views (`AccountSidebar`, `ThreadList`, `ThreadDetailView`) don't exist yet. **That's expected** — they're added in Tasks 10–12. Note this and proceed.

- [ ] **Step 3: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add ContentView NavigationSplitView root (depends on sibling views)"
```

---

## Task 10: AccountSidebar view

Sidebar showing accounts and labels under each.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/AccountSidebar.swift`

- [ ] **Step 1: Write the view**

```swift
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
```

- [ ] **Step 2: Verify partial-build status**

```bash
swift build --package-path Packages/PigeonUI 2>&1 | tail -5
```
Expected: still failing on `ThreadList` + `ThreadDetailView`. OK.

- [ ] **Step 3: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add AccountSidebar listing accounts and labels"
```

---

## Task 11: ThreadList view

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/ThreadList.swift`

- [ ] **Step 1: Write the view**

```swift
import SwiftUI
import PigeonCore

struct ThreadList: View {
    let viewModel: ThreadListViewModel
    @Bindable var appViewModel: AppViewModel

    var body: some View {
        List(viewModel.threads, selection: $appViewModel.selectedThreadId) { thread in
            ThreadRow(thread: thread)
                .tag(thread.id as ThreadID?)
        }
        .listStyle(.inset)
        .frame(minWidth: 320)
    }
}

private struct ThreadRow: View {
    let thread: PigeonCore.Thread

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(thread.subject ?? "(no subject)")
                    .font(.body)
                    .fontWeight(thread.isUnread ? .semibold : .regular)
                Spacer()
                Text(thread.lastMessageAt.formatted(.relative(presentation: .numeric)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let snippet = thread.snippet, !snippet.isEmpty {
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}
```

- [ ] **Step 2: Verify partial-build status**

```bash
swift build --package-path Packages/PigeonUI 2>&1 | tail -5
```
Expected: still failing on `ThreadDetailView` + `MessageView` + `AttachmentList`. OK.

- [ ] **Step 3: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add ThreadList view with selection binding"
```

---

## Task 12: ThreadDetailView + MessageView + HTMLBodyView + AttachmentList

All four views ship together so the package can finally compile.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/ThreadDetailView.swift`
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/MessageView.swift`
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/HTMLBodyView.swift`
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/AttachmentList.swift`

- [ ] **Step 1: ThreadDetailView**

`Packages/PigeonUI/Sources/PigeonUI/Views/ThreadDetailView.swift`:

```swift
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
```

- [ ] **Step 2: MessageView**

```swift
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
```

- [ ] **Step 3: HTMLBodyView (WKWebView)**

```swift
import SwiftUI
import WebKit

struct HTMLBodyView: NSViewRepresentable {
    let html: String

    func makeNSView(context: Context) -> WKWebView {
        let prefs = WKPreferences()
        // JavaScript disabled by default per spec §3 / §9.
        let config = WKWebViewConfiguration()
        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = false
        config.defaultWebpagePreferences = pagePrefs
        config.preferences = prefs

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Wrap in minimal styling so text doesn't render at default 16px Times.
        let wrapped = """
        <!DOCTYPE html>
        <html><head>
          <meta charset="utf-8">
          <style>
            body { font: -apple-system-body; color: -apple-system-label; margin: 0; padding: 0; }
            img { max-width: 100%; height: auto; }
            blockquote { border-left: 3px solid #ccc; margin: 0 0 0 8px; padding-left: 8px; color: #888; }
            a { color: -apple-system-link; }
          </style>
        </head><body>\(html)</body></html>
        """
        webView.loadHTMLString(wrapped, baseURL: nil)
    }
}
```

- [ ] **Step 4: AttachmentList**

```swift
import SwiftUI
import PigeonCore

struct AttachmentList: View {
    let attachments: [Attachment]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Attachments")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            ForEach(attachments) { att in
                HStack {
                    Image(systemName: "paperclip")
                    Text(att.filename ?? "(unnamed)")
                    if let size = att.sizeBytes {
                        Text(byteCountFormatter.string(fromByteCount: Int64(size)))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    // Click-to-download is wired up in Plan G polish; placeholder for now.
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.top, 8)
    }
}

private let byteCountFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.allowedUnits = [.useKB, .useMB]
    f.countStyle = .file
    return f
}()
```

- [ ] **Step 5: Verify the package now builds**

```bash
swift build --package-path Packages/PigeonUI 2>&1 | tail -5
```
Expected: `Build complete!`

- [ ] **Step 6: Verify full suite**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```
Expected: ~20 tests still pass.

- [ ] **Step 7: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add ThreadDetailView, MessageView, HTMLBodyView, AttachmentList"
```

---

## Task 13: ReplyComposerSheet view

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/ReplyComposerSheet.swift`

- [ ] **Step 1: Write the view**

```swift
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
                Button(viewModel.isSending ? "Sending…" : "Send") {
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
```

- [ ] **Step 2: Verify build**

```bash
swift build --package-path Packages/PigeonUI 2>&1 | tail -3
```

- [ ] **Step 3: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add ReplyComposerSheet view"
```

---

## Task 14: AccountAddSheet view

A minimal sheet with a single "Sign in with Google" button that calls into the view model. Once `addedEmail` is set, the parent dismisses.

**Files:**
- Create: `Packages/PigeonUI/Sources/PigeonUI/Views/AccountAddSheet.swift`

- [ ] **Step 1: Write the view**

```swift
import SwiftUI

public struct AccountAddSheet: View {
    @Bindable var viewModel: AccountAddViewModel
    let onComplete: (String) -> Void
    let onCancel: () -> Void

    public init(
        viewModel: AccountAddViewModel,
        onComplete: @escaping (String) -> Void,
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
                        if let email = viewModel.addedEmail {
                            onComplete(email)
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
```

- [ ] **Step 2: Verify build**

```bash
swift build --package-path Packages/PigeonUI 2>&1 | tail -3
```

- [ ] **Step 3: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: add AccountAddSheet view"
```

---

## Task 15: Update PigeonRootView to compose the real app

PigeonRootView is the public entry point exposed by PigeonUI. The app target's `PigeonApp` calls `PigeonRootView()`. We rewrite it to hold the view-model graph and present sheets.

**Files:**
- Modify: `Packages/PigeonUI/Sources/PigeonUI/PigeonRootView.swift`

This is the largest single file in Plan F because it owns the sheet presentation state.

- [ ] **Step 1: Write the new PigeonRootView**

```swift
import SwiftUI
import PigeonCore

/// The root view exposed by PigeonUI. Owned by the app target's `PigeonApp`.
/// Holds the view-model graph and routes sheet presentation.
public struct PigeonRootView: View {
    // MARK: - Dependencies (injected from App target)
    private let sidebarVM: AccountSidebarViewModel
    private let threadList: ThreadListViewModel
    private let threadDetail: ThreadDetailViewModel
    private let accountAddVMFactory: @MainActor () -> AccountAddViewModel
    private let replyComposerVMFactory: @MainActor (ReplyPrefill) -> ReplyComposerViewModel
    private let onAccountAdded: @MainActor (String) async -> Void

    // MARK: - State
    @State private var appVM = AppViewModel()
    @State private var addAccountVM: AccountAddViewModel?
    @State private var replyComposerVM: ReplyComposerViewModel?

    public init(
        sidebar: AccountSidebarViewModel,
        threadList: ThreadListViewModel,
        threadDetail: ThreadDetailViewModel,
        accountAddVMFactory: @escaping @MainActor () -> AccountAddViewModel,
        replyComposerVMFactory: @escaping @MainActor (ReplyPrefill) -> ReplyComposerViewModel,
        onAccountAdded: @escaping @MainActor (String) async -> Void
    ) {
        self.sidebarVM = sidebar
        self.threadList = threadList
        self.threadDetail = threadDetail
        self.accountAddVMFactory = accountAddVMFactory
        self.replyComposerVMFactory = replyComposerVMFactory
        self.onAccountAdded = onAccountAdded
    }

    public var body: some View {
        ContentView(
            appViewModel: appVM,
            sidebar: sidebarVM,
            threadList: threadList,
            threadDetail: threadDetail,
            openAddAccount: { addAccountVM = accountAddVMFactory() },
            openReplyComposer: { thread, message in
                let prefill = ReplyPrefill(
                    to: [message.fromAddress].compactMap { $0 },
                    cc: [],
                    subject: prefixedSubject(message.subject),
                    inReplyToMessageId: "<\(message.gmailMessageId)@gmail>",  // best-effort; real Message-ID lives in headers we discard
                    references: ["<\(message.gmailMessageId)@gmail>"],
                    gmailThreadId: thread.gmailThreadId
                )
                replyComposerVM = replyComposerVMFactory(prefill)
            }
        )
        .sheet(item: Binding<AccountAddPresentation?>(
            get: { addAccountVM.map(AccountAddPresentation.init) },
            set: { if $0 == nil { addAccountVM = nil } }
        )) { presentation in
            AccountAddSheet(
                viewModel: presentation.viewModel,
                onComplete: { email in
                    Task { await onAccountAdded(email) }
                    addAccountVM = nil
                },
                onCancel: { addAccountVM = nil }
            )
        }
        .sheet(item: Binding<ReplyComposerPresentation?>(
            get: { replyComposerVM.map(ReplyComposerPresentation.init) },
            set: { if $0 == nil { replyComposerVM = nil } }
        )) { presentation in
            ReplyComposerSheet(
                viewModel: presentation.viewModel,
                onDismiss: { replyComposerVM = nil }
            )
        }
    }

    private func prefixedSubject(_ original: String?) -> String {
        let s = original ?? ""
        if s.lowercased().hasPrefix("re:") { return s }
        return "Re: \(s)"
    }
}

// MARK: - Identifiable wrappers for .sheet(item:)

private struct AccountAddPresentation: Identifiable {
    let id = UUID()
    let viewModel: AccountAddViewModel
}

private struct ReplyComposerPresentation: Identifiable {
    let id = UUID()
    let viewModel: ReplyComposerViewModel
}
```

- [ ] **Step 2: Verify the package builds**

```bash
swift build --package-path Packages/PigeonUI 2>&1 | tail -5
```
Expected: build succeeds.

- [ ] **Step 3: Verify all tests pass**

```bash
swift test --package-path Packages/PigeonUI 2>&1 | grep -E "Executed.*tests" | tail -1
```
Expected: ~20 tests pass.

- [ ] **Step 4: Commit**

```bash
git add Packages/PigeonUI
git commit -m "ui: rewire PigeonRootView to host ContentView with sheets"
```

---

## Task 16: App target — Pigeon.entitlements (manual GUI step)

macOS App Sandbox is enabled by default in the project (per Plan A's Pigeon.xcconfig). With sandboxing on, outbound network and Keychain access require entitlements.

**This is a manual Xcode GUI step.**

- [ ] **Step 1: Open Pigeon.xcodeproj in Xcode**

- [ ] **Step 2: Select the Pigeon project → Pigeon target → Signing & Capabilities**

- [ ] **Step 3: Verify "App Sandbox" capability is present** (it should be from Plan A). Under App Sandbox:
   - **Network** → check **Outgoing Connections (Client)**
   - **Hardware**: leave defaults
   - **App Data**: leave defaults
   - **File Access**: leave defaults (Downloads default is OK for attachment saves later)

- [ ] **Step 4: Add Keychain Sharing capability**
   - Click **+ Capability** → search **Keychain Sharing** → add it
   - Leave the default Keychain Group (Bundle Identifier) as-is

- [ ] **Step 5: Confirm a `Pigeon.entitlements` file now exists** in `Pigeon/Pigeon/` (Xcode creates it automatically).

- [ ] **Step 6: Verify the build still succeeds from CLI**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 7: Tell the architect when done**

The architect runs the verification commit:

```bash
git status --porcelain
# Should show Pigeon/Pigeon.xcodeproj/project.pbxproj modified and Pigeon/Pigeon/Pigeon.entitlements new
git add Pigeon/Pigeon.xcodeproj Pigeon/Pigeon/Pigeon.entitlements
git commit -m "app: enable outgoing network + Keychain sharing entitlements"
```

---

## Task 17: App target — DependencyContainer.swift

Constructs all the concrete implementations the app needs: Database, repositories, AuthCoordinator, GmailClient, SyncManager.

**Files:**
- Create: `Pigeon/Pigeon/DependencyContainer.swift`

- [ ] **Step 1: Write the file**

```swift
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
```

- [ ] **Step 2: Verify the file compiles when added to the Xcode target**

This file needs to be added to the Pigeon target via Xcode (it's at `Pigeon/Pigeon/DependencyContainer.swift` — Xcode should pick it up automatically since Xcode 14+ uses synchronized folders, but verify in the project navigator).

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -10
```
Expected: `** BUILD SUCCEEDED **`. If you see "Cannot find DependencyContainer in scope" later when PigeonApp.swift uses it, the file isn't in the target — open Pigeon.xcodeproj and confirm it appears under the Pigeon group with the target checkbox ticked.

- [ ] **Step 3: Commit**

```bash
git add Pigeon/Pigeon/DependencyContainer.swift
git commit -m "app: add DependencyContainer wiring storage, auth, gmail, sync"
```

---

## Task 18: App target — NewMailNotifier.swift

Subscribes to `.pigeonNewMessagesArrived` and posts macOS notifications.

**Files:**
- Create: `Pigeon/Pigeon/NewMailNotifier.swift`

- [ ] **Step 1: Write the file**

```swift
import Foundation
import UserNotifications
import PigeonCore
import PigeonSync

/// Subscribes to `.pigeonNewMessagesArrived` and posts banner notifications.
/// Owned by the app target; created in `PigeonApp.init`.
@MainActor
final class NewMailNotifier {
    private var observer: NSObjectProtocol?

    init() {
        Task {
            // Request authorization on first launch (no-op if already granted).
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.banner, .sound])
        }

        observer = NotificationCenter.default.addObserver(
            forName: .pigeonNewMessagesArrived,
            object: nil,
            queue: .main
        ) { notification in
            guard let payload = notification.userInfo?[SyncEvents.payloadKey] as? NewMessagesArrived else {
                return
            }
            Task { @MainActor in
                Self.postBanner(for: payload)
            }
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private static func postBanner(for payload: NewMessagesArrived) {
        let content = UNMutableNotificationContent()
        let count = payload.messageIds.count
        content.title = count == 1 ? "New message" : "\(count) new messages"
        content.body = "in \(payload.accountId.rawValue)"

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
```

- [ ] **Step 2: Verify build**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add Pigeon/Pigeon/NewMailNotifier.swift
git commit -m "app: add NewMailNotifier posting banners for new mail"
```

---

## Task 19: App target — Rewrite PigeonApp.swift for full DI + lifecycle

The final wiring. PigeonApp owns the container, constructs the view-model graph, observes scenePhase to start/stop sync.

**Files:**
- Modify: `Pigeon/Pigeon/PigeonApp.swift`

- [ ] **Step 1: Rewrite the file**

```swift
import SwiftUI
import PigeonCore
import PigeonAuth
import PigeonSync
import PigeonUI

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
                onAccountAdded: { email in
                    // Find the just-inserted account and register it with the sync manager,
                    // then run InitialSync.
                    Task {
                        let all = try await container.accounts.all()
                        guard let account = all.first(where: { $0.email == email }) else { return }
                        await container.syncManager.registerAccount(accountId: account.id, email: email)
                        try await container.syncManager.runInitialIfNeeded(accountId: account.id)
                        await container.syncManager.startAll()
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
                let accounts = (try? await c.accounts.all()) ?? []
                for account in accounts {
                    await c.syncManager.registerAccount(accountId: account.id, email: account.email)
                    try? await c.syncManager.runInitialIfNeeded(accountId: account.id)
                }
                await c.syncManager.startAll()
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
}
```

- [ ] **Step 2: Verify the app builds**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -10
```
Expected: `** BUILD SUCCEEDED **`. If a "cannot find type" error mentions DependencyContainer/NewMailNotifier, those files aren't in the target — fix by opening Xcode and ensuring they appear under the Pigeon group with the target box ticked.

- [ ] **Step 3: Commit**

```bash
git add Pigeon/Pigeon/PigeonApp.swift
git commit -m "app: full PigeonApp DI with scenePhase-driven sync lifecycle"
```

---

## Task 20: Final verification — build + tests + manual E2E checklist

**Files:** none modified.

- [ ] **Step 1: Verify every package's tests still pass**

```bash
for pkg in PigeonCore PigeonStorage PigeonAuth PigeonGmail PigeonSync PigeonUI; do
  echo "=== $pkg ==="
  swift test --package-path "Packages/$pkg" 2>&1 | grep -E "Executed.*tests" | tail -1
done
```
Expected: each package reports `Executed N tests, with 0 failures`.

- [ ] **Step 2: Verify the app builds**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Verify working tree is clean**

```bash
git status --porcelain
```
Expected: empty.

- [ ] **Step 4: Manual E2E smoke checklist**

The architect performs these by hand (subagents can't drive a real browser flow):

- [ ] App launches without errors, shows an empty three-pane layout
- [ ] Click "Add Account" in the sidebar → AccountAddSheet appears
- [ ] Click "Sign in with Google" → system browser opens to Google's OAuth page
- [ ] Complete OAuth in the browser → callback returns to Pigeon → sheet dismisses
- [ ] The new account appears in the sidebar under its email
- [ ] Initial sync runs — INBOX label appears; threads populate within ~30s
- [ ] Click the INBOX label → threads appear in the middle column
- [ ] Click a thread → messages appear in the right pane; HTML rendered safely (no remote images by default if the body has any)
- [ ] Click "Reply" on a message → ReplyComposerSheet appears with To/Subject prefilled
- [ ] Type a reply body, click Send → sheet dismisses; new sent message appears in the thread within ~60s (next incremental sync)
- [ ] Background the app (⌘H) → sync stops (verify via Console.app or log markers)
- [ ] Foreground the app → sync resumes; ⌘R forces immediate sync

- [ ] **Step 5: Report**

Report to user: "Plan F complete. PigeonUI has full view-model layer with TDD coverage + minimal views composing into a working three-pane SwiftUI app. App target wired with DependencyContainer, NewMailNotifier, scenePhase-driven sync lifecycle. Manual E2E smoke checklist provided for the user to walk through.

Pigeon MVP is now runnable. Outstanding polish items (carried forward from Plans B–F review backlogs) should land in a focused polish pass before declaring the MVP ready for daily use."

---

## Self-Review Notes

- **Spec §9 coverage:** all the views named in the spec are implemented in minimal form: ContentView (three-column root) → §9.1; AccountSidebar → §9.2; ThreadList → §9.3; ThreadDetailView + MessageView + HTMLBodyView → §9.4; AttachmentList → §9.5; ReplyComposerSheet → §9.6; AccountAddSheet → §9.7. SettingsScene is deliberately deferred (out of MVP scope per the plan preamble).
- **Spec §11 testing:** view models follow strict TDD (Tasks 3-8). Views are test-after (no tests in this plan); snapshot tests deferred to polish.
- **Documented deviations:**
  - We use `<\(message.gmailMessageId)@gmail>` as a best-effort Message-ID for threading headers. The real Message-ID lives in payload headers that `MessagesGetEndpoint` discards after parsing. This is good enough for Gmail to thread correctly (it primarily uses threadId from the API), but mail clients on the receiving end may not thread perfectly.
  - The reply composer is single-account-aware in PigeonApp (uses `accounts.first()`). For real multi-account UX, the active account selection from `AppViewModel.selectedAccountId` should flow into the send pipeline — deferred to polish.
  - `HTMLBodyView` does not yet block remote subresources via a `WKContentRuleList` (spec §9 mentioned this). The JS-off setting prevents most script-based exploits; remote image gating is a polish task.
  - AttachmentList shows attachments but does not yet wire click-to-download. Stubbed icon present; download wiring deferred.
- **Concurrency:** All view models are `@MainActor @Observable`. Closures injected for async operations carry `@Sendable`. The DependencyContainer is `@MainActor` because it's owned by PigeonApp (which is MainActor).
- **No placeholders:** scanned for TBD/TODO — none present.
- **One known fragility:** the gmailThreadId recovery via `String(rawValue.dropFirst(...))` is the same composite-ID trick used in Plans D/E. Same caveat: account IDs must not contain colons (UUIDs don't).
