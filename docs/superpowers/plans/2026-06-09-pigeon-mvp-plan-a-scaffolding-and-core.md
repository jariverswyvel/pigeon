# Pigeon MVP — Plan A: Scaffolding + PigeonCore

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stand up the Pigeon MVP project skeleton: an Xcode app shell that depends on six local Swift packages, with `PigeonCore` fully populated (types, errors, repository protocols, and their tests). Result: `swift test --package-path Packages/PigeonCore` passes; `xcodebuild build -project Pigeon.xcodeproj -scheme Pigeon` succeeds; the app launches showing an empty window.

**Architecture:** Thin Xcode app target that imports `PigeonUI` (which will be built out in Plan F). Six SPM packages live under `Packages/`. `PigeonCore` is the bottom of the dependency tree: pure types, error enums, and repository protocols that `PigeonStorage` implements in Plan B. No Gmail, no OAuth, no UI in this plan.

**Tech Stack:** Xcode 16+ (Swift 6 language mode), macOS 15+ deployment target, Swift Package Manager for module decomposition, GRDB + KeychainAccess + swift-snapshot-testing as later-plan dependencies (declared but not yet imported).

**Spec reference:** `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` §3, §4, §5 (types only), §10 (errors).

---

## File Structure

By the end of this plan, the repository contains:

| Path | Responsibility |
|---|---|
| `Pigeon.xcodeproj/` | Xcode project (committed); single macOS app target `Pigeon` |
| `App/PigeonApp.swift` | App entry point, currently shows an empty window |
| `Configuration/Pigeon.xcconfig` | Deployment target, Swift version, strict concurrency flags |
| `Configuration/OAuthClient.xcconfig.example` | Template for OAuth client ID (committed) |
| `Configuration/OAuthClient.xcconfig` | Real OAuth client ID (gitignored, not in repo) |
| `Packages/PigeonCore/Package.swift` | Manifest; library product `PigeonCore`; no dependencies |
| `Packages/PigeonCore/Sources/PigeonCore/Account.swift` | `Account` struct + `Provider` enum |
| `Packages/PigeonCore/Sources/PigeonCore/Mail.swift` | `Thread`, `Message`, `Label`, `Attachment` structs |
| `Packages/PigeonCore/Sources/PigeonCore/Errors.swift` | `UserFacingError`, base error protocol |
| `Packages/PigeonCore/Sources/PigeonCore/Repositories.swift` | Repository protocols (`AccountRepository`, `ThreadRepository`, `MessageRepository`, `LabelRepository`, `SyncStateRepository`, `AttachmentRepository`) |
| `Packages/PigeonCore/Sources/PigeonCore/IDs.swift` | Strongly-typed ID wrappers (`AccountID`, `MessageID`, `ThreadID`, `LabelID`, `AttachmentID`) |
| `Packages/PigeonCore/Tests/PigeonCoreTests/AccountTests.swift` | Account codable + equality |
| `Packages/PigeonCore/Tests/PigeonCoreTests/MailTests.swift` | Mail-type codable + equality |
| `Packages/PigeonCore/Tests/PigeonCoreTests/ErrorsTests.swift` | UserFacingError construction |
| `Packages/PigeonCore/Tests/PigeonCoreTests/IDsTests.swift` | ID round-trips |
| `Packages/PigeonStorage/Package.swift` | Manifest (skeleton, depends on PigeonCore + GRDB); no sources yet beyond `_PigeonStorage.swift` placeholder so the target compiles |
| `Packages/PigeonAuth/Package.swift` | Manifest (skeleton, depends on PigeonCore + KeychainAccess); placeholder source |
| `Packages/PigeonGmail/Package.swift` | Manifest (skeleton, depends on PigeonCore); placeholder source |
| `Packages/PigeonSync/Package.swift` | Manifest (skeleton, depends on PigeonCore + Storage + Auth + Gmail); placeholder source |
| `Packages/PigeonUI/Package.swift` | Manifest (skeleton, depends on PigeonCore + Sync); placeholder source (just a stub view) |
| `.gitignore` | Extended to exclude `Configuration/OAuthClient.xcconfig` |
| `README.md` | Setup instructions: how to clone, copy the OAuth example, open in Xcode |

`PigeonCore` is the only package with real content in this plan. The other five packages exist as compileable skeletons so that the Xcode project can wire them up; later plans (B–F) fill them in.

---

## Task 1: Create Xcode project (manual prep)

**This is a one-time human step.** The subagent cannot create an `.xcodeproj` from scratch reliably via CLI. After this task, all remaining tasks can be done by a subagent.

**Files:**
- Create: `Pigeon.xcodeproj/` (via Xcode GUI)
- Create: `App/PigeonApp.swift` (via Xcode GUI as part of project template)

- [ ] **Step 1: Open Xcode and create the project**

Launch Xcode 16+. File → New → Project. Pick **macOS → App**.

Settings:
- **Product Name:** `Pigeon`
- **Team:** your personal team (or none for dev build)
- **Organization Identifier:** `com.verswyvel`
- **Bundle Identifier:** auto-filled as `com.verswyvel.Pigeon`
- **Interface:** SwiftUI
- **Language:** Swift
- **Storage:** None (we'll add GRDB ourselves)
- **Include Tests:** **NO** (we'll wire up tests via SPM packages)

Save location: `/Users/jariverswyvel/Documents/VERSWYVEL/projects.nosync/Pigeon/`. Make sure "Create Git repository on my Mac" is **UNCHECKED** (we already have a git repo).

- [ ] **Step 2: Verify project structure**

After creation, the directory should contain:
```
Pigeon.xcodeproj/
Pigeon/
├── PigeonApp.swift
├── ContentView.swift
└── Assets.xcassets/
```

Xcode names the source folder `Pigeon/` by default. **Rename this folder to `App/`** in Finder, then in Xcode update the project navigator: right-click the `Pigeon` group → Show in Finder → close Xcode → rename folder to `App` → reopen project → if Xcode shows the group in red, right-click → Identity inspector → set path to `App`.

Also **delete** `App/ContentView.swift` — we'll create our own UI in Plan F.

- [ ] **Step 3: Confirm the project builds and runs**

In Xcode: ⌘B (build). Should succeed with zero warnings/errors.
Then: ⌘R (run). Should launch an empty SwiftUI window titled "Pigeon".
Close the app.

- [ ] **Step 4: Verify from the command line**

Run:
```bash
cd /Users/jariverswyvel/Documents/VERSWYVEL/projects.nosync/Pigeon
xcodebuild -project Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -20
```
Expected: ends with `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add Pigeon.xcodeproj App/
git commit -m "scaffold: bootstrap Xcode project for Pigeon app"
```

---

## Task 2: Add build configuration files

**Files:**
- Create: `Configuration/Pigeon.xcconfig`
- Create: `Configuration/OAuthClient.xcconfig.example`

- [ ] **Step 1: Create the Configuration directory**

```bash
mkdir -p Configuration
```

- [ ] **Step 2: Write `Configuration/Pigeon.xcconfig`**

Create with this exact content:

```
// Pigeon shared build settings.
// Applied to the Debug and Release configurations of the Pigeon target.

MACOSX_DEPLOYMENT_TARGET = 15.0
SWIFT_VERSION = 6.0
SWIFT_STRICT_CONCURRENCY = complete
SWIFT_TREAT_WARNINGS_AS_ERRORS = YES
GCC_TREAT_WARNINGS_AS_ERRORS = YES
CLANG_WARN_DOCUMENTATION_COMMENTS = YES
ENABLE_HARDENED_RUNTIME = YES

// Include the (gitignored) OAuth client config if present.
#include? "OAuthClient.xcconfig"
```

- [ ] **Step 3: Write `Configuration/OAuthClient.xcconfig.example`**

Create with this exact content:

```
// Copy this file to OAuthClient.xcconfig and fill in the OAUTH_CLIENT_ID
// from your Google Cloud Console OAuth 2.0 desktop client.
//
// Steps:
// 1. Go to https://console.cloud.google.com/apis/credentials
// 2. Create OAuth client ID, application type: "Desktop app"
// 3. Copy the client ID below, removing the "REPLACE_ME" placeholder.
//
// OAuthClient.xcconfig is .gitignored. Do not commit your real client ID.

OAUTH_CLIENT_ID = REPLACE_ME
```

- [ ] **Step 4: Wire the xcconfig into the Xcode project**

In Xcode:
1. Open `Pigeon.xcodeproj`.
2. In the project navigator, drag `Configuration/Pigeon.xcconfig` and `Configuration/OAuthClient.xcconfig.example` into the project (drop on the project root, "Create groups", do NOT add to target).
3. Select the project → Pigeon project (not target) → Info tab → Configurations.
4. Expand Debug and Release. Set **Pigeon target's** configuration file to `Pigeon` (i.e. `Configuration/Pigeon.xcconfig`) for both Debug and Release.
5. Save (⌘S).

- [ ] **Step 5: Verify build still works**

Run:
```bash
xcodebuild -project Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -10
```
Expected: `** BUILD SUCCEEDED **`. No warnings about the xcconfig.

- [ ] **Step 6: Commit**

```bash
git add Configuration/ Pigeon.xcodeproj
git commit -m "config: add Pigeon.xcconfig and OAuthClient example template"
```

---

## Task 3: Extend `.gitignore` for OAuth config

**Files:**
- Modify: `.gitignore`

- [ ] **Step 1: Read current .gitignore**

Run: `cat .gitignore` to confirm current contents.

- [ ] **Step 2: Append the OAuth client config exclusion**

Add these lines to the end of `.gitignore`:

```
# OAuth client config — never commit the real client ID
Configuration/OAuthClient.xcconfig
```

- [ ] **Step 3: Verify the rule works**

Create a temporary `Configuration/OAuthClient.xcconfig` to test:
```bash
cp Configuration/OAuthClient.xcconfig.example Configuration/OAuthClient.xcconfig
git status --porcelain Configuration/OAuthClient.xcconfig
```
Expected: empty output (file is ignored).

Then verify the example file is still tracked:
```bash
git ls-files Configuration/
```
Expected: shows `Configuration/Pigeon.xcconfig` and `Configuration/OAuthClient.xcconfig.example`, but NOT `Configuration/OAuthClient.xcconfig`.

- [ ] **Step 4: Commit**

```bash
git add .gitignore
git commit -m "gitignore: exclude Configuration/OAuthClient.xcconfig"
```

Do NOT delete the local `Configuration/OAuthClient.xcconfig` — leave it in place for later plans.

---

## Task 4: Create `PigeonCore` package skeleton

**Files:**
- Create: `Packages/PigeonCore/Package.swift`
- Create: `Packages/PigeonCore/Sources/PigeonCore/PigeonCore.swift` (placeholder)
- Create: `Packages/PigeonCore/Tests/PigeonCoreTests/PigeonCoreTests.swift` (placeholder)

- [ ] **Step 1: Create the directory tree**

```bash
mkdir -p Packages/PigeonCore/Sources/PigeonCore
mkdir -p Packages/PigeonCore/Tests/PigeonCoreTests
```

- [ ] **Step 2: Write `Packages/PigeonCore/Package.swift`**

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonCore",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonCore", targets: ["PigeonCore"])
    ],
    targets: [
        .target(name: "PigeonCore"),
        .testTarget(name: "PigeonCoreTests", dependencies: ["PigeonCore"])
    ],
    swiftLanguageModes: [.v6]
)
```

- [ ] **Step 3: Write the placeholder source**

`Packages/PigeonCore/Sources/PigeonCore/PigeonCore.swift`:

```swift
// PigeonCore — shared types, errors, and repository protocols for Pigeon.
// Content is added in subsequent tasks of Plan A.

public enum PigeonCore {
    public static let version = "0.1.0"
}
```

- [ ] **Step 4: Write the placeholder test**

`Packages/PigeonCore/Tests/PigeonCoreTests/PigeonCoreTests.swift`:

```swift
import XCTest
@testable import PigeonCore

final class PigeonCoreTests: XCTestCase {
    func test_version_isStableString() {
        XCTAssertEqual(PigeonCore.version, "0.1.0")
    }
}
```

- [ ] **Step 5: Verify the package builds and the test runs**

```bash
swift test --package-path Packages/PigeonCore
```
Expected: ends with `Test Suite 'All tests' passed` and a line like `Executed 1 test, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonCore
git commit -m "packages: scaffold PigeonCore with placeholder type and test"
```

---

## Task 5: Add `AccountID`, `MessageID`, `ThreadID`, `LabelID`, `AttachmentID` (TDD)

**Files:**
- Create: `Packages/PigeonCore/Sources/PigeonCore/IDs.swift`
- Create: `Packages/PigeonCore/Tests/PigeonCoreTests/IDsTests.swift`

Strongly-typed ID wrappers prevent accidentally passing a `MessageID` where a `ThreadID` is expected. They're all `RawRepresentable` wrappers around `String` (matching the spec's composite-ID format like `"<account_id>:<gmail_message_id>"`).

- [ ] **Step 1: Write the failing test**

`Packages/PigeonCore/Tests/PigeonCoreTests/IDsTests.swift`:

```swift
import XCTest
@testable import PigeonCore

final class IDsTests: XCTestCase {
    func test_accountID_roundTripsThroughString() {
        let id = AccountID("acc-uuid-123")
        XCTAssertEqual(id.rawValue, "acc-uuid-123")
        XCTAssertEqual(AccountID(rawValue: "acc-uuid-123"), id)
    }

    func test_messageID_distinctFromThreadID() {
        // Type system check: these MUST NOT compile if passed to the wrong slot.
        let m = MessageID("acc-1:msg-9")
        let t = ThreadID("acc-1:thr-9")
        XCTAssertEqual(m.rawValue, "acc-1:msg-9")
        XCTAssertEqual(t.rawValue, "acc-1:thr-9")
    }

    func test_allIDs_codableRoundTrip() throws {
        struct Wrapper: Codable, Equatable {
            let account: AccountID
            let message: MessageID
            let thread: ThreadID
            let label: LabelID
            let attachment: AttachmentID
        }
        let original = Wrapper(
            account: AccountID("a"),
            message: MessageID("m"),
            thread: ThreadID("t"),
            label: LabelID("l"),
            attachment: AttachmentID("att")
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Wrapper.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
swift test --package-path Packages/PigeonCore --filter IDsTests
```
Expected: fails with `cannot find 'AccountID' in scope` (or similar).

- [ ] **Step 3: Implement `IDs.swift`**

`Packages/PigeonCore/Sources/PigeonCore/IDs.swift`:

```swift
import Foundation

/// A typed identifier wrapping a raw string. Distinct types prevent passing
/// the wrong kind of ID to a function — e.g. you cannot accidentally pass an
/// `AccountID` where a `MessageID` is expected.
public protocol TypedID: RawRepresentable, Hashable, Codable, Sendable
    where RawValue == String {
    init(_ rawValue: String)
}

public extension TypedID {
    init(_ rawValue: String) {
        self.init(rawValue: rawValue)!
    }
}

public struct AccountID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct MessageID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct ThreadID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct LabelID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct AttachmentID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
swift test --package-path Packages/PigeonCore --filter IDsTests
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonCore/Sources/PigeonCore/IDs.swift Packages/PigeonCore/Tests/PigeonCoreTests/IDsTests.swift
git commit -m "core: add typed ID wrappers (Account/Message/Thread/Label/Attachment)"
```

---

## Task 6: Add `Account` and `Provider` (TDD)

**Files:**
- Create: `Packages/PigeonCore/Sources/PigeonCore/Account.swift`
- Create: `Packages/PigeonCore/Tests/PigeonCoreTests/AccountTests.swift`

- [ ] **Step 1: Write the failing test**

`Packages/PigeonCore/Tests/PigeonCoreTests/AccountTests.swift`:

```swift
import XCTest
@testable import PigeonCore

final class AccountTests: XCTestCase {
    func test_account_codableRoundTrip() throws {
        let original = Account(
            id: AccountID("acc-1"),
            email: "user@example.com",
            displayName: "Test User",
            provider: .gmail,
            historyId: "12345",
            lastFullSyncAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdAt: Date(timeIntervalSince1970: 1_690_000_000)
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Account.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_account_displayNameOptional() {
        let a = Account(
            id: AccountID("acc-2"),
            email: "u2@example.com",
            displayName: nil,
            provider: .gmail,
            historyId: nil,
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        XCTAssertNil(a.displayName)
        XCTAssertNil(a.historyId)
        XCTAssertNil(a.lastFullSyncAt)
    }

    func test_provider_rawValueIsStable() {
        // Persisted strings — changing these breaks existing databases.
        XCTAssertEqual(Provider.gmail.rawValue, "gmail")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
swift test --package-path Packages/PigeonCore --filter AccountTests
```
Expected: fails with `cannot find 'Account' in scope`.

- [ ] **Step 3: Implement `Account.swift`**

`Packages/PigeonCore/Sources/PigeonCore/Account.swift`:

```swift
import Foundation

public enum Provider: String, Codable, Hashable, Sendable {
    case gmail
}

public struct Account: Codable, Hashable, Sendable, Identifiable {
    public let id: AccountID
    public var email: String
    public var displayName: String?
    public var provider: Provider
    public var historyId: String?
    public var lastFullSyncAt: Date?
    public var createdAt: Date

    public init(
        id: AccountID,
        email: String,
        displayName: String?,
        provider: Provider,
        historyId: String?,
        lastFullSyncAt: Date?,
        createdAt: Date
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.provider = provider
        self.historyId = historyId
        self.lastFullSyncAt = lastFullSyncAt
        self.createdAt = createdAt
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
swift test --package-path Packages/PigeonCore --filter AccountTests
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonCore/Sources/PigeonCore/Account.swift Packages/PigeonCore/Tests/PigeonCoreTests/AccountTests.swift
git commit -m "core: add Account model and Provider enum"
```

---

## Task 7: Add `Label`, `Thread`, `Message`, `Attachment` (TDD)

**Files:**
- Create: `Packages/PigeonCore/Sources/PigeonCore/Mail.swift`
- Create: `Packages/PigeonCore/Tests/PigeonCoreTests/MailTests.swift`

- [ ] **Step 1: Write the failing test**

`Packages/PigeonCore/Tests/PigeonCoreTests/MailTests.swift`:

```swift
import XCTest
@testable import PigeonCore

final class MailTests: XCTestCase {
    func test_label_codableRoundTrip() throws {
        let l = Label(
            id: LabelID("acc-1:INBOX"),
            accountId: AccountID("acc-1"),
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )
        let data = try JSONEncoder().encode(l)
        let decoded = try JSONDecoder().decode(Label.self, from: data)
        XCTAssertEqual(decoded, l)
    }

    func test_thread_codableRoundTrip() throws {
        let t = Thread(
            id: ThreadID("acc-1:thr-9"),
            accountId: AccountID("acc-1"),
            gmailThreadId: "thr-9",
            subject: "Hi",
            snippet: "Hello world",
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 3,
            isUnread: true
        )
        let data = try JSONEncoder().encode(t)
        let decoded = try JSONDecoder().decode(Thread.self, from: data)
        XCTAssertEqual(decoded, t)
    }

    func test_message_codableRoundTrip() throws {
        let m = Message(
            id: MessageID("acc-1:msg-7"),
            accountId: AccountID("acc-1"),
            threadId: ThreadID("acc-1:thr-9"),
            gmailMessageId: "msg-7",
            fromAddress: "sender@example.com",
            fromName: "Sender",
            toAddresses: ["me@example.com"],
            ccAddresses: [],
            subject: "Hi",
            snippet: "Hello",
            bodyText: "Hello world",
            bodyHtml: "<p>Hello world</p>",
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false,
            isStarred: false,
            rawSize: 1234
        )
        let data = try JSONEncoder().encode(m)
        let decoded = try JSONDecoder().decode(Message.self, from: data)
        XCTAssertEqual(decoded, m)
    }

    func test_attachment_codableRoundTrip() throws {
        let a = Attachment(
            id: AttachmentID("acc-1:msg-7:att-2"),
            messageId: MessageID("acc-1:msg-7"),
            gmailAttachmentId: "att-2",
            filename: "report.pdf",
            mimeType: "application/pdf",
            sizeBytes: 4096,
            localPath: nil
        )
        let data = try JSONEncoder().encode(a)
        let decoded = try JSONDecoder().decode(Attachment.self, from: data)
        XCTAssertEqual(decoded, a)
    }

    func test_label_typeRawValuesStable() {
        // Persisted strings — changing breaks existing databases.
        XCTAssertEqual(Label.LabelType.system.rawValue, "system")
        XCTAssertEqual(Label.LabelType.user.rawValue, "user")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
swift test --package-path Packages/PigeonCore --filter MailTests
```
Expected: fails with `cannot find 'Label' in scope`.

- [ ] **Step 3: Implement `Mail.swift`**

`Packages/PigeonCore/Sources/PigeonCore/Mail.swift`:

```swift
import Foundation

public struct Label: Codable, Hashable, Sendable, Identifiable {
    public enum LabelType: String, Codable, Hashable, Sendable {
        case system
        case user
    }

    public let id: LabelID
    public var accountId: AccountID
    public var gmailLabelId: String
    public var name: String
    public var type: LabelType

    public init(
        id: LabelID,
        accountId: AccountID,
        gmailLabelId: String,
        name: String,
        type: LabelType
    ) {
        self.id = id
        self.accountId = accountId
        self.gmailLabelId = gmailLabelId
        self.name = name
        self.type = type
    }
}

public struct Thread: Codable, Hashable, Sendable, Identifiable {
    public let id: ThreadID
    public var accountId: AccountID
    public var gmailThreadId: String
    public var subject: String?
    public var snippet: String?
    public var lastMessageAt: Date
    public var messageCount: Int
    public var isUnread: Bool

    public init(
        id: ThreadID,
        accountId: AccountID,
        gmailThreadId: String,
        subject: String?,
        snippet: String?,
        lastMessageAt: Date,
        messageCount: Int,
        isUnread: Bool
    ) {
        self.id = id
        self.accountId = accountId
        self.gmailThreadId = gmailThreadId
        self.subject = subject
        self.snippet = snippet
        self.lastMessageAt = lastMessageAt
        self.messageCount = messageCount
        self.isUnread = isUnread
    }
}

public struct Message: Codable, Hashable, Sendable, Identifiable {
    public let id: MessageID
    public var accountId: AccountID
    public var threadId: ThreadID
    public var gmailMessageId: String
    public var fromAddress: String?
    public var fromName: String?
    public var toAddresses: [String]
    public var ccAddresses: [String]
    public var subject: String?
    public var snippet: String?
    public var bodyText: String?
    public var bodyHtml: String?
    public var receivedAt: Date
    public var isRead: Bool
    public var isStarred: Bool
    public var rawSize: Int?

    public init(
        id: MessageID,
        accountId: AccountID,
        threadId: ThreadID,
        gmailMessageId: String,
        fromAddress: String?,
        fromName: String?,
        toAddresses: [String],
        ccAddresses: [String],
        subject: String?,
        snippet: String?,
        bodyText: String?,
        bodyHtml: String?,
        receivedAt: Date,
        isRead: Bool,
        isStarred: Bool,
        rawSize: Int?
    ) {
        self.id = id
        self.accountId = accountId
        self.threadId = threadId
        self.gmailMessageId = gmailMessageId
        self.fromAddress = fromAddress
        self.fromName = fromName
        self.toAddresses = toAddresses
        self.ccAddresses = ccAddresses
        self.subject = subject
        self.snippet = snippet
        self.bodyText = bodyText
        self.bodyHtml = bodyHtml
        self.receivedAt = receivedAt
        self.isRead = isRead
        self.isStarred = isStarred
        self.rawSize = rawSize
    }
}

public struct Attachment: Codable, Hashable, Sendable, Identifiable {
    public let id: AttachmentID
    public var messageId: MessageID
    public var gmailAttachmentId: String
    public var filename: String?
    public var mimeType: String?
    public var sizeBytes: Int?
    public var localPath: String?

    public init(
        id: AttachmentID,
        messageId: MessageID,
        gmailAttachmentId: String,
        filename: String?,
        mimeType: String?,
        sizeBytes: Int?,
        localPath: String?
    ) {
        self.id = id
        self.messageId = messageId
        self.gmailAttachmentId = gmailAttachmentId
        self.filename = filename
        self.mimeType = mimeType
        self.sizeBytes = sizeBytes
        self.localPath = localPath
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
swift test --package-path Packages/PigeonCore --filter MailTests
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonCore/Sources/PigeonCore/Mail.swift Packages/PigeonCore/Tests/PigeonCoreTests/MailTests.swift
git commit -m "core: add Label, Thread, Message, Attachment models"
```

---

## Task 8: Add `UserFacingError` and per-package error protocol (TDD)

**Files:**
- Create: `Packages/PigeonCore/Sources/PigeonCore/Errors.swift`
- Create: `Packages/PigeonCore/Tests/PigeonCoreTests/ErrorsTests.swift`

- [ ] **Step 1: Write the failing test**

`Packages/PigeonCore/Tests/PigeonCoreTests/ErrorsTests.swift`:

```swift
import XCTest
@testable import PigeonCore

final class ErrorsTests: XCTestCase {
    func test_userFacingError_constructWithTitleAndMessage() {
        let err = UserFacingError(
            title: "Couldn't sync inbox",
            message: "Network unavailable.",
            recoveryAction: nil
        )
        XCTAssertEqual(err.title, "Couldn't sync inbox")
        XCTAssertEqual(err.message, "Network unavailable.")
        XCTAssertNil(err.recoveryAction)
    }

    func test_userFacingError_canCarryRecoveryAction() {
        let err = UserFacingError(
            title: "Sign in required",
            message: "Your Gmail session expired.",
            recoveryAction: .reauthenticate(accountId: AccountID("acc-1"))
        )
        if case .reauthenticate(let id) = err.recoveryAction {
            XCTAssertEqual(id.rawValue, "acc-1")
        } else {
            XCTFail("Expected .reauthenticate, got \(String(describing: err.recoveryAction))")
        }
    }

    func test_pigeonError_isErrorWithUserFacingProjection() {
        struct FakeError: PigeonError {
            let userFacing: UserFacingError
        }
        let e = FakeError(userFacing: UserFacingError(
            title: "T", message: "M", recoveryAction: nil
        ))
        // Compiles as Swift.Error.
        let asError: Error = e
        XCTAssertNotNil(asError as? PigeonError)
        XCTAssertEqual((asError as? PigeonError)?.userFacing.title, "T")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
swift test --package-path Packages/PigeonCore --filter ErrorsTests
```
Expected: fails with `cannot find 'UserFacingError' in scope`.

- [ ] **Step 3: Implement `Errors.swift`**

`Packages/PigeonCore/Sources/PigeonCore/Errors.swift`:

```swift
import Foundation

/// A presentation-layer error description. Lower layers wrap their own errors
/// in `UserFacingError` (via the `PigeonError` protocol) before the UI sees them.
public struct UserFacingError: Hashable, Sendable {
    public let title: String
    public let message: String
    public let recoveryAction: RecoveryAction?

    public init(title: String, message: String, recoveryAction: RecoveryAction?) {
        self.title = title
        self.message = message
        self.recoveryAction = recoveryAction
    }

    public enum RecoveryAction: Hashable, Sendable {
        case retry
        case reauthenticate(accountId: AccountID)
        case openSettings
    }
}

/// Adopted by every package-specific error type. Guarantees a UI projection.
public protocol PigeonError: Error, Sendable {
    var userFacing: UserFacingError { get }
}
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
swift test --package-path Packages/PigeonCore --filter ErrorsTests
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonCore/Sources/PigeonCore/Errors.swift Packages/PigeonCore/Tests/PigeonCoreTests/ErrorsTests.swift
git commit -m "core: add UserFacingError and PigeonError protocol"
```

---

## Task 9: Add repository protocols (no test, contract-only)

Repository protocols are contracts implemented in Plan B (`PigeonStorage`). They have no runtime behavior here — just signatures the UI and Sync layers code against. We don't unit-test protocols themselves; their implementations are tested in Plan B.

**Files:**
- Create: `Packages/PigeonCore/Sources/PigeonCore/Repositories.swift`

- [ ] **Step 1: Write `Repositories.swift`**

```swift
import Foundation

// Live-query results are exposed as `AsyncStream<T>`. Each new element is
// the current snapshot of the query result; consumers iterate to get
// updates. Cancelling the stream cancels the underlying observation.
//
// Repository methods that observe state return `AsyncStream<...>` directly,
// not a custom protocol — this avoids fragile AsyncSequence existentials
// under Swift 6 strict concurrency.

public protocol AccountRepository: Sendable {
    func all() async throws -> [Account]
    func observe() -> AsyncStream<[Account]>
    func get(id: AccountID) async throws -> Account?
    func insert(_ account: Account) async throws
    func update(_ account: Account) async throws
    func delete(id: AccountID) async throws
}

public protocol LabelRepository: Sendable {
    func all(accountId: AccountID) async throws -> [Label]
    func observe(accountId: AccountID) -> AsyncStream<[Label]>
    func upsert(_ labels: [Label]) async throws
    func deleteAll(accountId: AccountID) async throws
}

public protocol ThreadRepository: Sendable {
    func list(accountId: AccountID, labelId: LabelID, limit: Int)
        async throws -> [Thread]
    func observe(accountId: AccountID, labelId: LabelID, limit: Int)
        -> AsyncStream<[Thread]>
    func get(id: ThreadID) async throws -> Thread?
    func upsert(_ threads: [Thread]) async throws
    func delete(id: ThreadID) async throws
}

public protocol MessageRepository: Sendable {
    func list(threadId: ThreadID) async throws -> [Message]
    func observe(threadId: ThreadID) -> AsyncStream<[Message]>
    func get(id: MessageID) async throws -> Message?
    func upsert(_ messages: [Message]) async throws
    func setRead(messageId: MessageID, isRead: Bool) async throws
    func setLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws
    func addLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws
    func removeLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws
    func delete(id: MessageID) async throws
}

public protocol AttachmentRepository: Sendable {
    func list(messageId: MessageID) async throws -> [Attachment]
    func upsert(_ attachments: [Attachment]) async throws
    func setLocalPath(id: AttachmentID, localPath: String?) async throws
}

public struct SyncState: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Hashable, Sendable {
        case success
        case error
        case inProgress
    }

    public var accountId: AccountID
    public var lastHistoryId: String?
    public var lastSyncAt: Date?
    public var lastSyncStatus: Status?
    public var lastSyncError: String?

    public init(
        accountId: AccountID,
        lastHistoryId: String?,
        lastSyncAt: Date?,
        lastSyncStatus: Status?,
        lastSyncError: String?
    ) {
        self.accountId = accountId
        self.lastHistoryId = lastHistoryId
        self.lastSyncAt = lastSyncAt
        self.lastSyncStatus = lastSyncStatus
        self.lastSyncError = lastSyncError
    }
}

public protocol SyncStateRepository: Sendable {
    func get(accountId: AccountID) async throws -> SyncState?
    func upsert(_ state: SyncState) async throws
}
```

- [ ] **Step 2: Verify the package still builds**

```bash
swift build --package-path Packages/PigeonCore
```
Expected: no errors. (Warnings about `any LiveQuery<...>` should not appear at Swift 6.)

- [ ] **Step 3: Run all PigeonCore tests**

```bash
swift test --package-path Packages/PigeonCore
```
Expected: `Test Suite 'All tests' passed` with **0 failures**. (Exact test count varies as files are added — what matters is the suite passes cleanly.)

- [ ] **Step 4: Commit**

```bash
git add Packages/PigeonCore/Sources/PigeonCore/Repositories.swift
git commit -m "core: add repository protocols and SyncState type"
```

---

## Task 10: Remove the placeholder `PigeonCore.swift`

Now that real content exists, the placeholder `PigeonCore.version` constant is no longer needed.

**Files:**
- Delete: `Packages/PigeonCore/Sources/PigeonCore/PigeonCore.swift`
- Modify: `Packages/PigeonCore/Tests/PigeonCoreTests/PigeonCoreTests.swift`

- [ ] **Step 1: Delete the placeholder source**

```bash
rm Packages/PigeonCore/Sources/PigeonCore/PigeonCore.swift
```

- [ ] **Step 2: Replace the placeholder test with an "everything compiles together" smoke test**

`Packages/PigeonCore/Tests/PigeonCoreTests/PigeonCoreTests.swift`:

```swift
import XCTest
@testable import PigeonCore

/// Sanity check that every public type from PigeonCore is reachable.
/// If you remove a type that's referenced here, replace it or remove the
/// reference — don't let this test fail silently.
final class PigeonCoreTests: XCTestCase {
    func test_publicAPI_isReachable() {
        _ = AccountID("a")
        _ = MessageID("m")
        _ = ThreadID("t")
        _ = LabelID("l")
        _ = AttachmentID("at")
        _ = Provider.gmail
        _ = Label.LabelType.system
        _ = UserFacingError(title: "t", message: "m", recoveryAction: .retry)
        _ = SyncState.Status.success
        XCTAssertTrue(true)
    }
}
```

- [ ] **Step 3: Run the full PigeonCore test suite**

```bash
swift test --package-path Packages/PigeonCore
```
Expected: all tests pass.

- [ ] **Step 4: Commit**

```bash
git add Packages/PigeonCore
git commit -m "core: remove placeholder type, add public API smoke test"
```

---

## Task 11: Scaffold `PigeonStorage` package (skeleton only)

The remaining five packages exist as compileable skeletons so the Xcode project can wire them up. They have placeholder source files (one per package) so the targets aren't empty. Real content comes in later plans.

**Files:**
- Create: `Packages/PigeonStorage/Package.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/_PigeonStorage.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/_PigeonStorageTests.swift`

- [ ] **Step 1: Create the directories**

```bash
mkdir -p Packages/PigeonStorage/Sources/PigeonStorage
mkdir -p Packages/PigeonStorage/Tests/PigeonStorageTests
```

- [ ] **Step 2: Write `Packages/PigeonStorage/Package.swift`**

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonStorage",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonStorage", targets: ["PigeonStorage"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "6.29.0")
    ],
    targets: [
        .target(
            name: "PigeonStorage",
            dependencies: [
                "PigeonCore",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .testTarget(
            name: "PigeonStorageTests",
            dependencies: ["PigeonStorage"]
        )
    ],
    swiftLanguageModes: [.v6]
)
```

- [ ] **Step 3: Write the placeholder source**

`Packages/PigeonStorage/Sources/PigeonStorage/_PigeonStorage.swift`:

```swift
// PigeonStorage — GRDB-based repository implementations.
// Content is added in Plan B. This file exists only so the target compiles.

import PigeonCore

internal enum _PigeonStoragePlaceholder {
    static let willBeImplementedInPlanB = true
}
```

- [ ] **Step 4: Write the placeholder test**

`Packages/PigeonStorage/Tests/PigeonStorageTests/_PigeonStorageTests.swift`:

```swift
import XCTest
@testable import PigeonStorage

final class _PigeonStorageTests: XCTestCase {
    func test_placeholder_compiles() {
        XCTAssertTrue(_PigeonStoragePlaceholder.willBeImplementedInPlanB)
    }
}
```

- [ ] **Step 5: Resolve dependencies and build**

```bash
swift package --package-path Packages/PigeonStorage resolve
swift build --package-path Packages/PigeonStorage
```
Expected: GRDB downloads, package builds with no errors.

- [ ] **Step 6: Run the placeholder test**

```bash
swift test --package-path Packages/PigeonStorage
```
Expected: 1 test passes.

- [ ] **Step 7: Commit**

```bash
git add Packages/PigeonStorage
git commit -m "packages: scaffold PigeonStorage with GRDB dependency"
```

---

## Task 12: Scaffold `PigeonAuth` package (skeleton only)

**Files:**
- Create: `Packages/PigeonAuth/Package.swift`
- Create: `Packages/PigeonAuth/Sources/PigeonAuth/_PigeonAuth.swift`
- Create: `Packages/PigeonAuth/Tests/PigeonAuthTests/_PigeonAuthTests.swift`

- [ ] **Step 1: Create the directories**

```bash
mkdir -p Packages/PigeonAuth/Sources/PigeonAuth
mkdir -p Packages/PigeonAuth/Tests/PigeonAuthTests
```

- [ ] **Step 2: Write `Packages/PigeonAuth/Package.swift`**

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonAuth",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonAuth", targets: ["PigeonAuth"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess", from: "4.2.2")
    ],
    targets: [
        .target(
            name: "PigeonAuth",
            dependencies: [
                "PigeonCore",
                "KeychainAccess"
            ]
        ),
        .testTarget(
            name: "PigeonAuthTests",
            dependencies: ["PigeonAuth"]
        )
    ],
    swiftLanguageModes: [.v6]
)
```

- [ ] **Step 3: Write the placeholder source**

`Packages/PigeonAuth/Sources/PigeonAuth/_PigeonAuth.swift`:

```swift
// PigeonAuth — OAuth flow, Keychain wrapper, token refresh.
// Content is added in Plan C. This file exists only so the target compiles.

import PigeonCore

internal enum _PigeonAuthPlaceholder {
    static let willBeImplementedInPlanC = true
}
```

- [ ] **Step 4: Write the placeholder test**

`Packages/PigeonAuth/Tests/PigeonAuthTests/_PigeonAuthTests.swift`:

```swift
import XCTest
@testable import PigeonAuth

final class _PigeonAuthTests: XCTestCase {
    func test_placeholder_compiles() {
        XCTAssertTrue(_PigeonAuthPlaceholder.willBeImplementedInPlanC)
    }
}
```

- [ ] **Step 5: Build and test**

```bash
swift package --package-path Packages/PigeonAuth resolve
swift test --package-path Packages/PigeonAuth
```
Expected: 1 test passes.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonAuth
git commit -m "packages: scaffold PigeonAuth with KeychainAccess dependency"
```

---

## Task 13: Scaffold `PigeonGmail` package (skeleton only)

**Files:**
- Create: `Packages/PigeonGmail/Package.swift`
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/_PigeonGmail.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/_PigeonGmailTests.swift`

- [ ] **Step 1: Create the directories**

```bash
mkdir -p Packages/PigeonGmail/Sources/PigeonGmail
mkdir -p Packages/PigeonGmail/Tests/PigeonGmailTests
```

- [ ] **Step 2: Write `Packages/PigeonGmail/Package.swift`**

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonGmail",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonGmail", targets: ["PigeonGmail"])
    ],
    dependencies: [
        .package(path: "../PigeonCore")
    ],
    targets: [
        .target(name: "PigeonGmail", dependencies: ["PigeonCore"]),
        .testTarget(name: "PigeonGmailTests", dependencies: ["PigeonGmail"])
    ],
    swiftLanguageModes: [.v6]
)
```

- [ ] **Step 3: Write the placeholder source**

`Packages/PigeonGmail/Sources/PigeonGmail/_PigeonGmail.swift`:

```swift
// PigeonGmail — REST + History API client, MIME builders.
// Content is added in Plan D. This file exists only so the target compiles.

import PigeonCore

internal enum _PigeonGmailPlaceholder {
    static let willBeImplementedInPlanD = true
}
```

- [ ] **Step 4: Write the placeholder test**

`Packages/PigeonGmail/Tests/PigeonGmailTests/_PigeonGmailTests.swift`:

```swift
import XCTest
@testable import PigeonGmail

final class _PigeonGmailTests: XCTestCase {
    func test_placeholder_compiles() {
        XCTAssertTrue(_PigeonGmailPlaceholder.willBeImplementedInPlanD)
    }
}
```

- [ ] **Step 5: Build and test**

```bash
swift test --package-path Packages/PigeonGmail
```
Expected: 1 test passes.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "packages: scaffold PigeonGmail with PigeonCore dependency"
```

---

## Task 14: Scaffold `PigeonSync` package (skeleton only)

**Files:**
- Create: `Packages/PigeonSync/Package.swift`
- Create: `Packages/PigeonSync/Sources/PigeonSync/_PigeonSync.swift`
- Create: `Packages/PigeonSync/Tests/PigeonSyncTests/_PigeonSyncTests.swift`

- [ ] **Step 1: Create the directories**

```bash
mkdir -p Packages/PigeonSync/Sources/PigeonSync
mkdir -p Packages/PigeonSync/Tests/PigeonSyncTests
```

- [ ] **Step 2: Write `Packages/PigeonSync/Package.swift`**

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonSync",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "PigeonSync", targets: ["PigeonSync"])
    ],
    dependencies: [
        .package(path: "../PigeonCore"),
        .package(path: "../PigeonStorage"),
        .package(path: "../PigeonAuth"),
        .package(path: "../PigeonGmail")
    ],
    targets: [
        .target(
            name: "PigeonSync",
            dependencies: [
                "PigeonCore",
                "PigeonStorage",
                "PigeonAuth",
                "PigeonGmail"
            ]
        ),
        .testTarget(name: "PigeonSyncTests", dependencies: ["PigeonSync"])
    ],
    swiftLanguageModes: [.v6]
)
```

- [ ] **Step 3: Write the placeholder source**

`Packages/PigeonSync/Sources/PigeonSync/_PigeonSync.swift`:

```swift
// PigeonSync — sync engine, polling loop, History delta application.
// Content is added in Plan E. This file exists only so the target compiles.

import PigeonCore
import PigeonStorage
import PigeonAuth
import PigeonGmail

internal enum _PigeonSyncPlaceholder {
    static let willBeImplementedInPlanE = true
}
```

- [ ] **Step 4: Write the placeholder test**

`Packages/PigeonSync/Tests/PigeonSyncTests/_PigeonSyncTests.swift`:

```swift
import XCTest
@testable import PigeonSync

final class _PigeonSyncTests: XCTestCase {
    func test_placeholder_compiles() {
        XCTAssertTrue(_PigeonSyncPlaceholder.willBeImplementedInPlanE)
    }
}
```

- [ ] **Step 5: Build and test**

```bash
swift test --package-path Packages/PigeonSync
```
Expected: 1 test passes.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonSync
git commit -m "packages: scaffold PigeonSync depending on Core/Storage/Auth/Gmail"
```

---

## Task 15: Scaffold `PigeonUI` package (skeleton only)

**Files:**
- Create: `Packages/PigeonUI/Package.swift`
- Create: `Packages/PigeonUI/Sources/PigeonUI/PigeonRootView.swift`
- Create: `Packages/PigeonUI/Tests/PigeonUITests/_PigeonUITests.swift`

- [ ] **Step 1: Create the directories**

```bash
mkdir -p Packages/PigeonUI/Sources/PigeonUI
mkdir -p Packages/PigeonUI/Tests/PigeonUITests
```

- [ ] **Step 2: Write `Packages/PigeonUI/Package.swift`**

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
        .package(path: "../PigeonSync")
    ],
    targets: [
        .target(
            name: "PigeonUI",
            dependencies: [
                "PigeonCore",
                "PigeonSync"
            ]
        ),
        .testTarget(name: "PigeonUITests", dependencies: ["PigeonUI"])
    ],
    swiftLanguageModes: [.v6]
)
```

- [ ] **Step 3: Write a minimal `PigeonRootView` so the app has something to show**

`Packages/PigeonUI/Sources/PigeonUI/PigeonRootView.swift`:

```swift
import SwiftUI

/// The root view exposed by PigeonUI. Currently a stub; the real
/// three-column layout is built in Plan F.
public struct PigeonRootView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 12) {
            Text("Pigeon")
                .font(.largeTitle)
                .fontWeight(.semibold)
            Text("Scaffolding complete. Real UI lands in Plan F.")
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 600, minHeight: 400)
        .padding()
    }
}
```

- [ ] **Step 4: Write the placeholder test**

`Packages/PigeonUI/Tests/PigeonUITests/_PigeonUITests.swift`:

```swift
import XCTest
import SwiftUI
@testable import PigeonUI

final class _PigeonUITests: XCTestCase {
    func test_rootView_isConstructible() {
        _ = PigeonRootView()
        XCTAssertTrue(true)
    }
}
```

- [ ] **Step 5: Build and test**

```bash
swift test --package-path Packages/PigeonUI
```
Expected: 1 test passes.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonUI
git commit -m "packages: scaffold PigeonUI with stub PigeonRootView"
```

---

## Task 16: Wire the Xcode app target to depend on local packages

This must be done in Xcode's GUI — adding local SPM packages to an Xcode project is not reliably scriptable.

**Files:**
- Modify: `Pigeon.xcodeproj/` (via Xcode GUI)

- [ ] **Step 1: Add local packages to the project**

In Xcode:
1. Open `Pigeon.xcodeproj`.
2. Drag the `Packages/` folder from Finder into the Xcode project navigator (drop on the project root, **above** the `App` group). Select "Create groups". Do NOT check any target boxes (we add them as dependencies in the next step, not as compilable source).
3. Confirm that the project navigator now shows `Packages/` containing each of the six packages.

- [ ] **Step 2: Add each package as a dependency of the Pigeon target**

1. Select the project → Pigeon **target** → General tab.
2. Scroll to "Frameworks, Libraries, and Embedded Content".
3. Click `+` → in the dialog, expand each local package (PigeonCore, PigeonStorage, PigeonAuth, PigeonGmail, PigeonSync, PigeonUI) and add each library product. After adding, all six should appear in the list as `PigeonXxx` with "Do Not Embed" (these are static libraries by default — fine for an app target).

- [ ] **Step 3: Save and build**

⌘B. Expected: build succeeds. The first build may take a while as GRDB and KeychainAccess fetch and compile.

If the build fails with `SWIFT_TREAT_WARNINGS_AS_ERRORS` complaining about a third-party dependency (GRDB or KeychainAccess) emitting a concurrency warning: edit `Configuration/Pigeon.xcconfig` to set `SWIFT_TREAT_WARNINGS_AS_ERRORS = NO` (commit separately with message `config: relax warnings-as-errors due to third-party deps`). Do NOT relax `SWIFT_STRICT_CONCURRENCY` — strict mode itself must stay on.

- [ ] **Step 4: Commit**

```bash
git add Pigeon.xcodeproj
git commit -m "xcode: wire local SPM packages as dependencies of the Pigeon target"
```

---

## Task 17: Replace the stub app entry with one that imports `PigeonUI`

**Files:**
- Modify: `App/PigeonApp.swift`

- [ ] **Step 1: Read the current contents**

Run: `cat App/PigeonApp.swift`. Note the existing structure (Xcode template usually has a `@main struct PigeonApp: App { var body: some Scene { WindowGroup { ContentView() } } }`).

- [ ] **Step 2: Rewrite `App/PigeonApp.swift`**

Replace contents with:

```swift
import SwiftUI
import PigeonUI

@main
struct PigeonApp: App {
    var body: some Scene {
        WindowGroup {
            PigeonRootView()
        }
    }
}
```

- [ ] **Step 3: Build and run**

In Xcode: ⌘R.
Expected: app launches showing the "Pigeon — Scaffolding complete." stub view.

From CLI:
```bash
xcodebuild -project Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add App/PigeonApp.swift
git commit -m "app: replace stub ContentView with PigeonRootView from PigeonUI"
```

---

## Task 18: Add the project `README.md`

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write `README.md`**

```markdown
# Pigeon

A native macOS mail client. Currently MVP: read + reply for Gmail, multi-account.

## Status

This repository is in active development per the implementation plans under
`docs/superpowers/plans/`. The spec lives at
`docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md`.

## Requirements

- macOS 15 Sequoia or later
- Xcode 16 or later
- A Google Cloud Console project with an OAuth 2.0 Client ID of type "Desktop app"

## First-time setup

1. Clone this repository.
2. Create a Google Cloud project at <https://console.cloud.google.com/>.
3. Enable the Gmail API.
4. Create an OAuth 2.0 Client ID, application type "Desktop app".
5. Copy the example config and fill in your client ID:

   ```bash
   cp Configuration/OAuthClient.xcconfig.example Configuration/OAuthClient.xcconfig
   # Edit Configuration/OAuthClient.xcconfig and set OAUTH_CLIENT_ID
   ```

   The real `OAuthClient.xcconfig` is `.gitignore`d; never commit your client ID.
6. Open `Pigeon.xcodeproj` in Xcode and Run (⌘R).

## Running tests

Each package has its own test suite:

```bash
swift test --package-path Packages/PigeonCore
swift test --package-path Packages/PigeonStorage
# ...etc for each package
```

App-level integration tests:

```bash
xcodebuild test -project Pigeon.xcodeproj -scheme Pigeon
```

## Architecture

See `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` for the full design.

In brief: the Xcode app target is a thin shell that depends on six Swift packages:

- `PigeonCore` — types, errors, repository protocols
- `PigeonStorage` — GRDB-based repository implementations
- `PigeonAuth` — OAuth + Keychain
- `PigeonGmail` — Gmail REST + History API client, MIME builder
- `PigeonSync` — sync engine
- `PigeonUI` — SwiftUI views and view models

## License

Currently unlicensed. All rights reserved.
```

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: add README with setup, test, and architecture notes"
```

---

## Task 19: Final verification — everything builds, all tests pass

**Files:** none modified; verification only.

- [ ] **Step 1: Verify each package's tests pass**

```bash
for pkg in PigeonCore PigeonStorage PigeonAuth PigeonGmail PigeonSync PigeonUI; do
  echo "=== $pkg ==="
  swift test --package-path "Packages/$pkg" 2>&1 | tail -3
done
```
Expected: each package ends with `Test Suite 'All tests' passed`.

- [ ] **Step 2: Verify the Xcode build**

```bash
xcodebuild -project Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Verify the deliverables checklist**

Run this script to confirm every file the plan promised exists:

```bash
for f in \
  Pigeon.xcodeproj/project.pbxproj \
  App/PigeonApp.swift \
  Configuration/Pigeon.xcconfig \
  Configuration/OAuthClient.xcconfig.example \
  Packages/PigeonCore/Package.swift \
  Packages/PigeonCore/Sources/PigeonCore/IDs.swift \
  Packages/PigeonCore/Sources/PigeonCore/Account.swift \
  Packages/PigeonCore/Sources/PigeonCore/Mail.swift \
  Packages/PigeonCore/Sources/PigeonCore/Errors.swift \
  Packages/PigeonCore/Sources/PigeonCore/Repositories.swift \
  Packages/PigeonStorage/Package.swift \
  Packages/PigeonAuth/Package.swift \
  Packages/PigeonGmail/Package.swift \
  Packages/PigeonSync/Package.swift \
  Packages/PigeonUI/Package.swift \
  Packages/PigeonUI/Sources/PigeonUI/PigeonRootView.swift \
  README.md; do
  test -f "$f" && echo "OK $f" || echo "MISSING $f"
done
```
Expected: 17 lines of `OK ...`.

- [ ] **Step 4: Verify `.gitignore` excludes the secret config**

```bash
git check-ignore -v Configuration/OAuthClient.xcconfig
```
Expected: prints `.gitignore:<line>:Configuration/OAuthClient.xcconfig    Configuration/OAuthClient.xcconfig`.

- [ ] **Step 5: Verify working tree is clean**

```bash
git status --porcelain
```
Expected: empty.

- [ ] **Step 6: Report to architect**

Report: "Plan A complete. Pigeon.xcodeproj builds, all six packages have tests passing, app launches with stub PigeonRootView. Ready for Plan B (PigeonStorage)."

---

## Self-Review Notes

- **Spec coverage:** This plan covers spec §3 (tech stack — declared and depended on), §4 (repository layout — all directories created), §5 (data model — types and IDs defined, schema implementation deferred to Plan B), §10 (errors — `UserFacingError` and `PigeonError` protocol defined). Coverage of §6–§9 is deferred to later plans (C, D, E, F).
- **Manual steps acknowledged:** Tasks 1, 2 (Step 4), and 16 require Xcode GUI interaction that the subagent cannot perform via CLI. Each is clearly flagged. A subagent dispatched on these will need to pause and report blocked; the architect (human) completes the GUI step, then re-dispatches for the verification/commit steps.
- **Placeholders:** No "TBD" / "TODO". All code is complete and runnable as-written.
- **Type consistency:** `AccountID`, `MessageID`, etc. use the same `TypedID` protocol throughout. Repository methods reference these types consistently. The `Codable` and `Sendable` conformances are uniform.
- **Test count check:** PigeonCore should end with ~13 tests across the four test files plus the smoke test in `PigeonCoreTests.swift`. The exact number depends on file structure but the consistent rule is: **all tests pass, 0 failures**.
- **One uncertainty I want to flag for the executor:** the Xcode "strict concurrency" + "warnings as errors" combination may surface issues from GRDB or KeychainAccess at Swift 6 strict mode. Task 16 Step 3 includes guidance to back off the warnings-as-errors flag if a real failure occurs. Do not silently disable `SWIFT_STRICT_CONCURRENCY` — only the warnings-as-errors gate.
