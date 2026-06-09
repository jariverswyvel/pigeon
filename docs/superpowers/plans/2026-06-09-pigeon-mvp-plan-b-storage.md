# Pigeon MVP — Plan B: PigeonStorage (GRDB schema + repositories)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Populate `PigeonStorage` with a full GRDB implementation: connection management, v1 schema migration covering all 7 tables from spec §5, GRDB `Record`-style wrappers for each entity, a `ValueObservation`-to-`AsyncStream` live-query bridge, and concrete repository implementations of every protocol defined in `PigeonCore`. Result: `swift test --package-path Packages/PigeonStorage` runs against in-memory SQLite per test and passes.

**Architecture:** Three layers inside the package:
1. **Database layer** — `Database` class owns a GRDB `DatabaseQueue`, runs migrations, exposes read/write access.
2. **Records layer** — one GRDB `FetchableRecord + PersistableRecord` per table, with `toDomain()` / `init(from:)` mapping to and from the `PigeonCore` domain types.
3. **Repository layer** — one struct per protocol, holding a `DatabaseWriter`, performing CRUD via Records, exposing live queries via the AsyncStream bridge.

**Tech Stack:** GRDB 6.x (already declared in Plan A), Swift 6 with strict concurrency, XCTest, in-memory SQLite for all tests.

**Spec reference:** `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` §5 (data model), §10 (errors), §11 (testing strategy).

---

## File Structure

By the end of this plan, `Packages/PigeonStorage/` contains:

```
Packages/PigeonStorage/
├── Package.swift                         (unchanged from Plan A)
├── Sources/PigeonStorage/
│   ├── Database.swift                    Connection + migrator setup
│   ├── StorageError.swift                StorageError enum conforming to PigeonError
│   ├── LiveQueryBridge.swift             ValueObservation → AsyncStream
│   ├── Schema/
│   │   └── MigrationV1.swift             v1: all 7 tables + indexes
│   ├── Records/
│   │   ├── AccountRecord.swift
│   │   ├── LabelRecord.swift
│   │   ├── ThreadRecord.swift
│   │   ├── MessageRecord.swift
│   │   ├── MessageLabelRecord.swift
│   │   ├── AttachmentRecord.swift
│   │   └── SyncStateRecord.swift
│   └── Repositories/
│       ├── GRDBAccountRepository.swift
│       ├── GRDBLabelRepository.swift
│       ├── GRDBThreadRepository.swift
│       ├── GRDBMessageRepository.swift
│       ├── GRDBAttachmentRepository.swift
│       └── GRDBSyncStateRepository.swift
└── Tests/PigeonStorageTests/
    ├── Helpers/
    │   └── TestDatabase.swift            Factory for in-memory test DBs
    ├── DatabaseMigrationTests.swift
    ├── AccountRepositoryTests.swift
    ├── LabelRepositoryTests.swift
    ├── ThreadRepositoryTests.swift
    ├── MessageRepositoryTests.swift
    ├── AttachmentRepositoryTests.swift
    ├── SyncStateRepositoryTests.swift
    └── LiveQueryBridgeTests.swift
```

The `_PigeonStorage.swift` placeholder from Plan A is deleted in Task 1.

**File-responsibility rules:**

- One `Record` per table. Records know about GRDB and have no dependencies on `Repositories/`.
- One `*Repository.swift` per `PigeonCore` repository protocol. Repositories use `Record` for I/O and produce domain types for callers.
- `Database.swift` owns the connection and migrator; it knows nothing about specific records or repositories.
- Tests for a repository live in a single file named after that repository.

---

## Task 1: Remove the placeholder, add StorageError, scaffold Database type

This task replaces the Plan A placeholder source with the foundational types. No real DB content yet — just the StorageError enum and a `Database` struct shell that wraps a GRDB `DatabaseQueue` without any migrations.

**Files:**
- Delete: `Packages/PigeonStorage/Sources/PigeonStorage/_PigeonStorage.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/StorageError.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Database.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/Helpers/TestDatabase.swift`
- Modify: `Packages/PigeonStorage/Tests/PigeonStorageTests/_PigeonStorageTests.swift` (will become real DatabaseTests in Task 4, so we delete it here too)

- [ ] **Step 1: Write the failing test**

Replace `Packages/PigeonStorage/Tests/PigeonStorageTests/_PigeonStorageTests.swift` with `Packages/PigeonStorage/Tests/PigeonStorageTests/StorageErrorTests.swift`:

```swift
import XCTest
import PigeonCore
@testable import PigeonStorage

final class StorageErrorTests: XCTestCase {
    func test_migrationFailed_hasUserFacingProjection() {
        let err = StorageError.migrationFailed(version: 1, underlying: "disk I/O error")
        XCTAssertEqual(err.userFacing.title, "Database error")
        XCTAssertTrue(err.userFacing.message.contains("migration"))
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_notFound_hasUserFacingProjection() {
        let err = StorageError.notFound(entity: "Account", id: "acc-1")
        XCTAssertEqual(err.userFacing.title, "Not found")
        XCTAssertTrue(err.userFacing.message.contains("Account"))
        XCTAssertTrue(err.userFacing.message.contains("acc-1"))
    }

    func test_storageError_isPigeonError() {
        let err: any PigeonError = StorageError.notFound(entity: "X", id: "y")
        XCTAssertEqual(err.userFacing.title, "Not found")
    }
}
```

Also delete `_PigeonStorageTests.swift`:

```bash
rm Packages/PigeonStorage/Tests/PigeonStorageTests/_PigeonStorageTests.swift
```

- [ ] **Step 2: Run the tests to verify failure**

```bash
swift test --package-path Packages/PigeonStorage 2>&1 | tail -15
```
Expected: compile error `cannot find 'StorageError' in scope`.

- [ ] **Step 3: Implement `StorageError.swift`**

```bash
rm Packages/PigeonStorage/Sources/PigeonStorage/_PigeonStorage.swift
```

Create `Packages/PigeonStorage/Sources/PigeonStorage/StorageError.swift`:

```swift
import Foundation
import PigeonCore

public enum StorageError: PigeonError {
    case migrationFailed(version: Int, underlying: String)
    case notFound(entity: String, id: String)
    case constraintViolation(detail: String)
    case other(underlying: String)

    public var userFacing: UserFacingError {
        switch self {
        case .migrationFailed(let v, _):
            return UserFacingError(
                title: "Database error",
                message: "A database migration to version \(v) failed.",
                recoveryAction: nil
            )
        case .notFound(let entity, let id):
            return UserFacingError(
                title: "Not found",
                message: "\(entity) with id \(id) does not exist.",
                recoveryAction: nil
            )
        case .constraintViolation(let detail):
            return UserFacingError(
                title: "Database constraint failed",
                message: detail,
                recoveryAction: nil
            )
        case .other(let underlying):
            return UserFacingError(
                title: "Database error",
                message: underlying,
                recoveryAction: nil
            )
        }
    }
}
```

- [ ] **Step 4: Create the `Database` shell** (no migrations yet — that's Task 3)

Create `Packages/PigeonStorage/Sources/PigeonStorage/Database.swift`:

```swift
import Foundation
import GRDB
import PigeonCore

/// Owns the SQLite connection and runs migrations.
/// Construct once per app launch; the underlying `DatabaseQueue` is
/// the `DatabaseWriter` that every repository uses.
public final class Database: Sendable {
    public let queue: DatabaseQueue

    /// Open an in-memory database. Used by tests.
    public static func inMemory() throws -> Database {
        let queue = try DatabaseQueue()
        return Database(queue: queue)
    }

    /// Open or create a database at `url`. Parent directory must exist.
    public static func atPath(_ url: URL) throws -> Database {
        var configuration = Configuration()
        configuration.label = "PigeonStorage"
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        return Database(queue: queue)
    }

    private init(queue: DatabaseQueue) {
        self.queue = queue
    }
}
```

- [ ] **Step 5: Create the `TestDatabase` helper**

Create directory: `mkdir -p Packages/PigeonStorage/Tests/PigeonStorageTests/Helpers`

Create `Packages/PigeonStorage/Tests/PigeonStorageTests/Helpers/TestDatabase.swift`:

```swift
import Foundation
@testable import PigeonStorage

/// Factory for in-memory databases used in tests. Each call returns a
/// fresh, migrated database. Tests get full isolation — no shared state
/// between tests, no file cleanup needed.
enum TestDatabase {
    /// A pristine in-memory DB with no migrations applied. Useful for
    /// testing the migrator itself.
    static func empty() throws -> Database {
        try Database.inMemory()
    }

    // `migrated()` is added in Task 4 once the migrator exists.
}
```

- [ ] **Step 6: Run the tests to verify the failing tests now pass**

```bash
swift test --package-path Packages/PigeonStorage 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Packages/PigeonStorage
git commit -m "storage: add StorageError, Database shell, TestDatabase helper"
```

---

## Task 2: LiveQueryBridge — ValueObservation to AsyncStream

GRDB's `ValueObservation` is a callback-based API. Our `PigeonCore` repository protocols return `AsyncStream<...>`. This bridge converts one to the other.

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/LiveQueryBridge.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/LiveQueryBridgeTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonStorage/Tests/PigeonStorageTests/LiveQueryBridgeTests.swift`:

```swift
import XCTest
import GRDB
@testable import PigeonStorage

final class LiveQueryBridgeTests: XCTestCase {
    func test_observe_emitsInitialValue() async throws {
        let database = try TestDatabase.empty()
        // Create a tiny table so we have something to observe.
        try await database.queue.write { db in
            try db.execute(sql: "CREATE TABLE numbers (n INTEGER NOT NULL)")
            try db.execute(sql: "INSERT INTO numbers VALUES (1), (2), (3)")
        }

        let observation = ValueObservation.tracking { db in
            try Int.fetchAll(db, sql: "SELECT n FROM numbers ORDER BY n")
        }
        let stream = liveQueryStream(observation: observation, in: database.queue)

        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first, [1, 2, 3])
    }

    func test_observe_emitsUpdatesAfterWrite() async throws {
        let database = try TestDatabase.empty()
        try await database.queue.write { db in
            try db.execute(sql: "CREATE TABLE numbers (n INTEGER NOT NULL)")
            try db.execute(sql: "INSERT INTO numbers VALUES (1)")
        }

        let observation = ValueObservation.tracking { db in
            try Int.fetchAll(db, sql: "SELECT n FROM numbers ORDER BY n")
        }
        let stream = liveQueryStream(observation: observation, in: database.queue)
        var iterator = stream.makeAsyncIterator()

        let first = await iterator.next()
        XCTAssertEqual(first, [1])

        try await database.queue.write { db in
            try db.execute(sql: "INSERT INTO numbers VALUES (2)")
        }

        let second = await iterator.next()
        XCTAssertEqual(second, [1, 2])
    }

    func test_observe_finishesOnCancellation() async throws {
        let database = try TestDatabase.empty()
        try await database.queue.write { db in
            try db.execute(sql: "CREATE TABLE numbers (n INTEGER NOT NULL)")
        }
        let observation = ValueObservation.tracking { db in
            try Int.fetchAll(db, sql: "SELECT n FROM numbers")
        }
        let stream = liveQueryStream(observation: observation, in: database.queue)
        var iterator = stream.makeAsyncIterator()

        _ = await iterator.next()  // consume initial value

        // Drop the iterator and stream — the underlying observation should
        // be cancelled via the AsyncStream termination handler.
        // (We can't observe cancellation directly without instrumentation;
        // this test ensures we don't deadlock on cleanup.)
    }
}
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter LiveQueryBridgeTests 2>&1 | tail -10
```
Expected: compile error `cannot find 'liveQueryStream' in scope`.

- [ ] **Step 3: Implement `LiveQueryBridge.swift`**

```swift
import Foundation
import GRDB

/// Bridges a GRDB `ValueObservation` to an `AsyncStream`. Each emission
/// from the observation becomes a stream element. The stream finishes
/// when the observation reports an error or when its consumer cancels.
///
/// Use this from repository `observe(...)` methods.
public func liveQueryStream<Value: Sendable>(
    observation: ValueObservation<ValueReducers.Fetch<Value>>,
    in dbReader: any DatabaseReader
) -> AsyncStream<Value> {
    AsyncStream { continuation in
        let cancellable = observation.start(
            in: dbReader,
            onError: { _ in
                continuation.finish()
            },
            onChange: { value in
                continuation.yield(value)
            }
        )
        continuation.onTermination = { _ in
            cancellable.cancel()
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonStorage --filter LiveQueryBridgeTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

If Swift 6 strict concurrency complains about `ValueObservation` not being `Sendable`, GRDB 6.x should already declare it as such. If it doesn't, change the parameter from `ValueObservation<...>` to a generic `Observation` type parameter constrained appropriately. Report DONE_WITH_CONCERNS if you have to deviate.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonStorage/Sources/PigeonStorage/LiveQueryBridge.swift Packages/PigeonStorage/Tests/PigeonStorageTests/LiveQueryBridgeTests.swift
git commit -m "storage: add LiveQueryBridge converting ValueObservation to AsyncStream"
```

---

## Task 3: Schema MigrationV1 — all 7 tables + indexes

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Schema/MigrationV1.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/DatabaseMigrationTests.swift`
- Modify: `Packages/PigeonStorage/Sources/PigeonStorage/Database.swift` (wire migrator)
- Modify: `Packages/PigeonStorage/Tests/PigeonStorageTests/Helpers/TestDatabase.swift` (add `migrated()` factory)

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonStorage/Tests/PigeonStorageTests/DatabaseMigrationTests.swift`:

```swift
import XCTest
import GRDB
@testable import PigeonStorage

final class DatabaseMigrationTests: XCTestCase {
    func test_migratedDatabase_hasAllSevenTables() async throws {
        let database = try TestDatabase.migrated()

        let tableNames = try await database.queue.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type='table'
                  AND name NOT LIKE 'sqlite_%'
                  AND name NOT LIKE 'grdb_%'
                ORDER BY name
                """)
        }

        XCTAssertEqual(tableNames, [
            "accounts",
            "attachments",
            "labels",
            "message_labels",
            "messages",
            "sync_state",
            "threads"
        ])
    }

    func test_migratedDatabase_hasExpectedIndexes() async throws {
        let database = try TestDatabase.migrated()

        let indexNames = try await database.queue.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type='index'
                  AND name NOT LIKE 'sqlite_%'
                ORDER BY name
                """)
        }

        XCTAssertTrue(indexNames.contains("idx_threads_account_last_msg"))
        XCTAssertTrue(indexNames.contains("idx_messages_thread"))
        XCTAssertTrue(indexNames.contains("idx_message_labels_label"))
    }

    func test_migrationIsIdempotent() async throws {
        // Running migrations twice on the same DB should be a no-op.
        let database = try TestDatabase.empty()
        try database.runMigrations()
        try database.runMigrations()  // must not throw

        let tableCount = try await database.queue.read { db in
            try Int.fetchOne(db, sql: """
                SELECT count(*) FROM sqlite_master
                WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
                """) ?? 0
        }
        XCTAssertEqual(tableCount, 7)
    }

    func test_accountsTable_hasExpectedColumns() async throws {
        let database = try TestDatabase.migrated()
        let columnNames = try await database.queue.read { db in
            try db.columns(in: "accounts").map(\.name).sorted()
        }
        XCTAssertEqual(columnNames, [
            "created_at",
            "display_name",
            "email",
            "history_id",
            "id",
            "last_full_sync_at",
            "provider"
        ])
    }

    func test_emailIsUnique() async throws {
        let database = try TestDatabase.migrated()
        try await database.queue.write { db in
            try db.execute(sql: """
                INSERT INTO accounts (id, email, provider, created_at)
                VALUES ('a1', 'u@x.com', 'gmail', 1700000000)
                """)
        }
        do {
            try await database.queue.write { db in
                try db.execute(sql: """
                    INSERT INTO accounts (id, email, provider, created_at)
                    VALUES ('a2', 'u@x.com', 'gmail', 1700000000)
                    """)
            }
            XCTFail("Expected UNIQUE constraint failure on email")
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_CONSTRAINT)
        }
    }
}
```

- [ ] **Step 2: Run the tests to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter DatabaseMigrationTests 2>&1 | tail -15
```
Expected: compile error — `runMigrations()` doesn't exist on Database, `TestDatabase.migrated()` doesn't exist.

- [ ] **Step 3: Implement MigrationV1**

Create directory: `mkdir -p Packages/PigeonStorage/Sources/PigeonStorage/Schema`

Create `Packages/PigeonStorage/Sources/PigeonStorage/Schema/MigrationV1.swift`:

```swift
import Foundation
import GRDB

/// v1 schema: all seven MVP tables and their indexes.
/// Booleans are stored as INTEGER (SQLite has no boolean type).
enum MigrationV1 {
    static let identifier = "v1_initial_schema"

    static func migrate(_ db: GRDB.Database) throws {
        try db.execute(sql: """
            CREATE TABLE accounts (
              id                TEXT PRIMARY KEY,
              email             TEXT NOT NULL UNIQUE,
              display_name      TEXT,
              provider          TEXT NOT NULL,
              history_id        TEXT,
              last_full_sync_at INTEGER,
              created_at        INTEGER NOT NULL
            )
            """)

        try db.execute(sql: """
            CREATE TABLE labels (
              id              TEXT PRIMARY KEY,
              account_id      TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
              gmail_label_id  TEXT NOT NULL,
              name            TEXT NOT NULL,
              type            TEXT NOT NULL,
              UNIQUE (account_id, gmail_label_id)
            )
            """)

        try db.execute(sql: """
            CREATE TABLE threads (
              id                TEXT PRIMARY KEY,
              account_id        TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
              gmail_thread_id   TEXT NOT NULL,
              subject           TEXT,
              snippet           TEXT,
              last_message_at   INTEGER NOT NULL,
              message_count     INTEGER NOT NULL,
              is_unread         INTEGER NOT NULL DEFAULT 0,
              UNIQUE (account_id, gmail_thread_id)
            )
            """)
        try db.execute(sql: """
            CREATE INDEX idx_threads_account_last_msg
              ON threads(account_id, last_message_at DESC)
            """)

        try db.execute(sql: """
            CREATE TABLE messages (
              id                  TEXT PRIMARY KEY,
              account_id          TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
              thread_id           TEXT NOT NULL REFERENCES threads(id) ON DELETE CASCADE,
              gmail_message_id    TEXT NOT NULL,
              from_address        TEXT,
              from_name           TEXT,
              to_addresses        TEXT,
              cc_addresses        TEXT,
              subject             TEXT,
              snippet             TEXT,
              body_text           TEXT,
              body_html           TEXT,
              received_at         INTEGER NOT NULL,
              is_read             INTEGER NOT NULL DEFAULT 0,
              is_starred          INTEGER NOT NULL DEFAULT 0,
              raw_size            INTEGER,
              UNIQUE (account_id, gmail_message_id)
            )
            """)
        try db.execute(sql: """
            CREATE INDEX idx_messages_thread
              ON messages(thread_id, received_at)
            """)

        try db.execute(sql: """
            CREATE TABLE message_labels (
              message_id  TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
              label_id    TEXT NOT NULL REFERENCES labels(id) ON DELETE CASCADE,
              PRIMARY KEY (message_id, label_id)
            )
            """)
        try db.execute(sql: """
            CREATE INDEX idx_message_labels_label
              ON message_labels(label_id)
            """)

        try db.execute(sql: """
            CREATE TABLE attachments (
              id                    TEXT PRIMARY KEY,
              message_id            TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
              gmail_attachment_id   TEXT NOT NULL,
              filename              TEXT,
              mime_type             TEXT,
              size_bytes            INTEGER,
              local_path            TEXT
            )
            """)

        try db.execute(sql: """
            CREATE TABLE sync_state (
              account_id         TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
              last_history_id    TEXT,
              last_sync_at       INTEGER,
              last_sync_status   TEXT,
              last_sync_error    TEXT
            )
            """)
    }
}
```

- [ ] **Step 4: Wire the migrator into `Database`**

Update `Packages/PigeonStorage/Sources/PigeonStorage/Database.swift`. Replace the whole file with:

```swift
import Foundation
import GRDB
import PigeonCore

/// Owns the SQLite connection and runs migrations.
/// Construct once per app launch; the underlying `DatabaseQueue` is
/// the `DatabaseWriter` that every repository uses.
public final class Database: Sendable {
    public let queue: DatabaseQueue

    /// Open an in-memory database. Used by tests.
    public static func inMemory() throws -> Database {
        let queue = try DatabaseQueue()
        return Database(queue: queue)
    }

    /// Open or create a database at `url`. Parent directory must exist.
    public static func atPath(_ url: URL) throws -> Database {
        var configuration = Configuration()
        configuration.label = "PigeonStorage"
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        return Database(queue: queue)
    }

    private init(queue: DatabaseQueue) {
        self.queue = queue
    }

    /// Apply all schema migrations. Idempotent — safe to call repeatedly.
    public func runMigrations() throws {
        do {
            try Self.migrator.migrate(queue)
        } catch let error as DatabaseError {
            throw StorageError.migrationFailed(
                version: 1,
                underlying: error.message ?? "DatabaseError code \(error.resultCode)"
            )
        } catch {
            throw StorageError.migrationFailed(
                version: 1,
                underlying: "\(error)"
            )
        }
    }

    /// All known migrations, registered in order.
    private static let migrator: DatabaseMigrator = {
        var migrator = DatabaseMigrator()
        // In production, foreign-key checks should pass for every migration.
        // No need to disable them — we're starting fresh.
        migrator.registerMigration(MigrationV1.identifier, migrate: MigrationV1.migrate(_:))
        return migrator
    }()
}
```

- [ ] **Step 5: Extend `TestDatabase` with `migrated()`**

Replace `Packages/PigeonStorage/Tests/PigeonStorageTests/Helpers/TestDatabase.swift` with:

```swift
import Foundation
@testable import PigeonStorage

/// Factory for in-memory databases used in tests. Each call returns a
/// fresh, isolated database. Tests get full isolation — no shared state
/// between tests, no file cleanup needed.
enum TestDatabase {
    /// A pristine in-memory DB with no migrations applied.
    /// Useful for testing the migrator itself.
    static func empty() throws -> Database {
        try Database.inMemory()
    }

    /// A pristine in-memory DB with all migrations applied.
    /// The default factory for repository tests.
    static func migrated() throws -> Database {
        let db = try Database.inMemory()
        try db.runMigrations()
        return db
    }
}
```

- [ ] **Step 6: Run the migration tests**

```bash
swift test --package-path Packages/PigeonStorage --filter DatabaseMigrationTests 2>&1 | tail -15
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Packages/PigeonStorage
git commit -m "storage: add MigrationV1 with all seven MVP tables and indexes"
```

---

## Task 4: AccountRecord + GRDBAccountRepository

The first repository. Establishes the pattern that the remaining five follow.

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Records/AccountRecord.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAccountRepository.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/AccountRepositoryTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonStorage/Tests/PigeonStorageTests/AccountRepositoryTests.swift`:

```swift
import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class AccountRepositoryTests: XCTestCase {
    private func sampleAccount(id: String = "acc-1") -> Account {
        Account(
            id: AccountID(id),
            email: "\(id)@example.com",
            displayName: "User \(id)",
            provider: .gmail,
            historyId: "1000",
            lastFullSyncAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdAt: Date(timeIntervalSince1970: 1_690_000_000)
        )
    }

    func test_insertThenGet_returnsAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        let a = sampleAccount()
        try await repo.insert(a)

        let fetched = try await repo.get(id: a.id)
        XCTAssertEqual(fetched, a)
    }

    func test_get_returnsNilForMissingAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)
        let fetched = try await repo.get(id: AccountID("does-not-exist"))
        XCTAssertNil(fetched)
    }

    func test_all_returnsAllAccountsInCreationOrder() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        try await repo.insert(sampleAccount(id: "acc-1"))
        try await repo.insert(sampleAccount(id: "acc-2"))
        try await repo.insert(sampleAccount(id: "acc-3"))

        let accounts = try await repo.all()
        XCTAssertEqual(accounts.map(\.id.rawValue).sorted(), ["acc-1", "acc-2", "acc-3"])
    }

    func test_update_mutatesPersistedAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        let original = sampleAccount()
        try await repo.insert(original)

        var modified = original
        modified.displayName = "Renamed"
        modified.historyId = "9999"
        try await repo.update(modified)

        let fetched = try await repo.get(id: original.id)
        XCTAssertEqual(fetched?.displayName, "Renamed")
        XCTAssertEqual(fetched?.historyId, "9999")
    }

    func test_delete_removesAccount() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)

        let a = sampleAccount()
        try await repo.insert(a)
        try await repo.delete(id: a.id)

        let fetched = try await repo.get(id: a.id)
        XCTAssertNil(fetched)
    }

    func test_observe_emitsInitialEmptyArray() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)
        let stream = repo.observe()
        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first, [])
    }

    func test_observe_emitsAfterInsert() async throws {
        let database = try TestDatabase.migrated()
        let repo = GRDBAccountRepository(database: database)
        let stream = repo.observe()
        var iterator = stream.makeAsyncIterator()

        let initial = await iterator.next()
        XCTAssertEqual(initial, [])

        try await repo.insert(sampleAccount())
        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
        XCTAssertEqual(next?.first?.id, AccountID("acc-1"))
    }
}
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter AccountRepositoryTests 2>&1 | tail -10
```
Expected: compile error — `GRDBAccountRepository` doesn't exist.

- [ ] **Step 3: Implement `AccountRecord.swift`**

Create directory: `mkdir -p Packages/PigeonStorage/Sources/PigeonStorage/Records`

Create `Packages/PigeonStorage/Sources/PigeonStorage/Records/AccountRecord.swift`:

```swift
import Foundation
import GRDB
import PigeonCore

/// GRDB persistence shape for the `accounts` table.
/// Use `init(from:)` to lift a domain `Account` into a record,
/// and `toDomain()` to project back.
struct AccountRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "accounts"

    var id: String
    var email: String
    var displayName: String?
    var provider: String
    var historyId: String?
    var lastFullSyncAt: Int64?
    var createdAt: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case email
        case displayName = "display_name"
        case provider
        case historyId = "history_id"
        case lastFullSyncAt = "last_full_sync_at"
        case createdAt = "created_at"
    }

    init(from account: Account) {
        self.id = account.id.rawValue
        self.email = account.email
        self.displayName = account.displayName
        self.provider = account.provider.rawValue
        self.historyId = account.historyId
        self.lastFullSyncAt = account.lastFullSyncAt.map { Int64($0.timeIntervalSince1970) }
        self.createdAt = Int64(account.createdAt.timeIntervalSince1970)
    }

    func toDomain() -> Account {
        Account(
            id: AccountID(id),
            email: email,
            displayName: displayName,
            provider: Provider(rawValue: provider) ?? .gmail,
            historyId: historyId,
            lastFullSyncAt: lastFullSyncAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            createdAt: Date(timeIntervalSince1970: TimeInterval(createdAt))
        )
    }
}
```

- [ ] **Step 4: Implement `GRDBAccountRepository.swift`**

Create directory: `mkdir -p Packages/PigeonStorage/Sources/PigeonStorage/Repositories`

Create `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAccountRepository.swift`:

```swift
import Foundation
import GRDB
import PigeonCore

public struct GRDBAccountRepository: AccountRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func all() async throws -> [Account] {
        try await database.queue.read { db in
            try AccountRecord.fetchAll(db).map { $0.toDomain() }
        }
    }

    public func observe() -> AsyncStream<[Account]> {
        let observation = ValueObservation.tracking { db in
            try AccountRecord.fetchAll(db).map { $0.toDomain() }
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func get(id: AccountID) async throws -> Account? {
        try await database.queue.read { db in
            try AccountRecord.fetchOne(db, key: id.rawValue)?.toDomain()
        }
    }

    public func insert(_ account: Account) async throws {
        try await database.queue.write { db in
            try AccountRecord(from: account).insert(db)
        }
    }

    public func update(_ account: Account) async throws {
        try await database.queue.write { db in
            try AccountRecord(from: account).update(db)
        }
    }

    public func delete(id: AccountID) async throws {
        try await database.queue.write { db in
            _ = try AccountRecord.deleteOne(db, key: id.rawValue)
        }
    }
}
```

- [ ] **Step 5: Run the tests to verify they pass**

```bash
swift test --package-path Packages/PigeonStorage --filter AccountRepositoryTests 2>&1 | tail -15
```
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonStorage/Sources/PigeonStorage/Records/AccountRecord.swift Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAccountRepository.swift Packages/PigeonStorage/Tests/PigeonStorageTests/AccountRepositoryTests.swift
git commit -m "storage: add AccountRecord and GRDBAccountRepository with live observation"
```

---

## Task 5: LabelRecord + GRDBLabelRepository

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Records/LabelRecord.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBLabelRepository.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/LabelRepositoryTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class LabelRepositoryTests: XCTestCase {
    private func makeAccount(in database: Database, id: String = "acc-1") async throws -> AccountID {
        let repo = GRDBAccountRepository(database: database)
        let account = Account(
            id: AccountID(id),
            email: "\(id)@example.com",
            displayName: nil,
            provider: .gmail,
            historyId: nil,
            lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try await repo.insert(account)
        return account.id
    }

    private func inboxLabel(account: AccountID) -> Label {
        Label(
            id: LabelID("\(account.rawValue):INBOX"),
            accountId: account,
            gmailLabelId: "INBOX",
            name: "Inbox",
            type: .system
        )
    }

    private func customLabel(account: AccountID, suffix: String) -> Label {
        Label(
            id: LabelID("\(account.rawValue):\(suffix)"),
            accountId: account,
            gmailLabelId: suffix,
            name: "Custom \(suffix)",
            type: .user
        )
    }

    func test_upsertThenAll_returnsLabelsForAccount() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        try await repo.upsert([
            inboxLabel(account: accountId),
            customLabel(account: accountId, suffix: "Travel")
        ])

        let labels = try await repo.all(accountId: accountId)
        XCTAssertEqual(labels.count, 2)
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "INBOX" }))
        XCTAssertTrue(labels.contains(where: { $0.gmailLabelId == "Travel" }))
    }

    func test_upsertOverwritesExistingLabel() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        var label = inboxLabel(account: accountId)
        try await repo.upsert([label])

        label.name = "Renamed Inbox"
        try await repo.upsert([label])

        let labels = try await repo.all(accountId: accountId)
        XCTAssertEqual(labels.count, 1)
        XCTAssertEqual(labels.first?.name, "Renamed Inbox")
    }

    func test_all_scopedToAccount() async throws {
        let database = try TestDatabase.migrated()
        let acc1 = try await makeAccount(in: database, id: "acc-1")
        let acc2 = try await makeAccount(in: database, id: "acc-2")
        let repo = GRDBLabelRepository(database: database)

        try await repo.upsert([inboxLabel(account: acc1)])
        try await repo.upsert([inboxLabel(account: acc2), customLabel(account: acc2, suffix: "T")])

        let labels1 = try await repo.all(accountId: acc1)
        let labels2 = try await repo.all(accountId: acc2)
        XCTAssertEqual(labels1.count, 1)
        XCTAssertEqual(labels2.count, 2)
    }

    func test_deleteAll_clearsLabelsForAccount() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        try await repo.upsert([
            inboxLabel(account: accountId),
            customLabel(account: accountId, suffix: "Travel")
        ])
        try await repo.deleteAll(accountId: accountId)

        let labels = try await repo.all(accountId: accountId)
        XCTAssertEqual(labels, [])
    }

    func test_observe_emitsUpdatesForAccount() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await makeAccount(in: database)
        let repo = GRDBLabelRepository(database: database)

        let stream = repo.observe(accountId: accountId)
        var iterator = stream.makeAsyncIterator()

        let initial = await iterator.next()
        XCTAssertEqual(initial, [])

        try await repo.upsert([inboxLabel(account: accountId)])
        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
    }
}
```

Save as `Packages/PigeonStorage/Tests/PigeonStorageTests/LabelRepositoryTests.swift`.

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter LabelRepositoryTests 2>&1 | tail -10
```
Expected: compile error — `GRDBLabelRepository` doesn't exist.

- [ ] **Step 3: Implement `LabelRecord.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

struct LabelRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "labels"

    var id: String
    var accountId: String
    var gmailLabelId: String
    var name: String
    var type: String

    enum CodingKeys: String, CodingKey {
        case id
        case accountId = "account_id"
        case gmailLabelId = "gmail_label_id"
        case name
        case type
    }

    init(from label: Label) {
        self.id = label.id.rawValue
        self.accountId = label.accountId.rawValue
        self.gmailLabelId = label.gmailLabelId
        self.name = label.name
        self.type = label.type.rawValue
    }

    func toDomain() -> Label {
        Label(
            id: LabelID(id),
            accountId: AccountID(accountId),
            gmailLabelId: gmailLabelId,
            name: name,
            type: Label.LabelType(rawValue: type) ?? .user
        )
    }
}
```

- [ ] **Step 4: Implement `GRDBLabelRepository.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

public struct GRDBLabelRepository: LabelRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func all(accountId: AccountID) async throws -> [Label] {
        try await database.queue.read { db in
            try LabelRecord
                .filter(Column("account_id") == accountId.rawValue)
                .order(Column("name"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func observe(accountId: AccountID) -> AsyncStream<[Label]> {
        let accountKey = accountId.rawValue
        let observation = ValueObservation.tracking { db in
            try LabelRecord
                .filter(Column("account_id") == accountKey)
                .order(Column("name"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func upsert(_ labels: [Label]) async throws {
        try await database.queue.write { db in
            for label in labels {
                try LabelRecord(from: label).upsert(db)
            }
        }
    }

    public func deleteAll(accountId: AccountID) async throws {
        try await database.queue.write { db in
            _ = try LabelRecord
                .filter(Column("account_id") == accountId.rawValue)
                .deleteAll(db)
        }
    }
}
```

- [ ] **Step 5: Run tests**

```bash
swift test --package-path Packages/PigeonStorage --filter LabelRepositoryTests 2>&1 | tail -15
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonStorage/Sources/PigeonStorage/Records/LabelRecord.swift Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBLabelRepository.swift Packages/PigeonStorage/Tests/PigeonStorageTests/LabelRepositoryTests.swift
git commit -m "storage: add LabelRecord and GRDBLabelRepository"
```

---

## Task 6: ThreadRecord + GRDBThreadRepository

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Records/ThreadRecord.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBThreadRepository.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/ThreadRepositoryTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class ThreadRepositoryTests: XCTestCase {
    private func setupAccountWithInboxLabel(_ database: Database, id: String = "acc-1") async throws -> (AccountID, LabelID) {
        let accountRepo = GRDBAccountRepository(database: database)
        let labelRepo = GRDBLabelRepository(database: database)
        let accountId = AccountID(id)
        let labelId = LabelID("\(id):INBOX")
        try await accountRepo.insert(Account(
            id: accountId, email: "\(id)@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try await labelRepo.upsert([Label(
            id: labelId, accountId: accountId,
            gmailLabelId: "INBOX", name: "Inbox", type: .system
        )])
        return (accountId, labelId)
    }

    private func thread(account: AccountID, suffix: String, at seconds: TimeInterval) -> Thread {
        Thread(
            id: ThreadID("\(account.rawValue):thr-\(suffix)"),
            accountId: account,
            gmailThreadId: "thr-\(suffix)",
            subject: "Subject \(suffix)",
            snippet: "Snippet \(suffix)",
            lastMessageAt: Date(timeIntervalSince1970: seconds),
            messageCount: 1,
            isUnread: false
        )
    }

    func test_upsertThenGet() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, _) = try await setupAccountWithInboxLabel(database)
        let repo = GRDBThreadRepository(database: database)

        let t = thread(account: accountId, suffix: "1", at: 1_700_000_000)
        try await repo.upsert([t])

        let fetched = try await repo.get(id: t.id)
        XCTAssertEqual(fetched, t)
    }

    func test_listSortsByLastMessageAtDescending() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, labelId) = try await setupAccountWithInboxLabel(database)
        let repo = GRDBThreadRepository(database: database)
        let messageRepo = GRDBMessageRepository(database: database)

        // Note: list filtering by label requires messages linked to labels.
        // For this test we set message_labels directly via threads' first messages.
        // We test the simpler ordering first; full label filtering tested below.
        let t1 = thread(account: accountId, suffix: "1", at: 1_700_000_000)
        let t2 = thread(account: accountId, suffix: "2", at: 1_700_000_100)
        let t3 = thread(account: accountId, suffix: "3", at: 1_700_000_050)
        try await repo.upsert([t1, t2, t3])

        // Add a message in each thread, attached to the INBOX label.
        let messages = [t1, t2, t3].map { t in
            Message(
                id: MessageID("\(accountId.rawValue):msg-\(t.gmailThreadId)"),
                accountId: accountId,
                threadId: t.id,
                gmailMessageId: "msg-\(t.gmailThreadId)",
                fromAddress: nil, fromName: nil,
                toAddresses: [], ccAddresses: [],
                subject: t.subject, snippet: t.snippet,
                bodyText: nil, bodyHtml: nil,
                receivedAt: t.lastMessageAt,
                isRead: false, isStarred: false, rawSize: nil
            )
        }
        try await messageRepo.upsert(messages)
        for m in messages {
            try await messageRepo.addLabels(messageId: m.id, labelIds: [labelId])
        }

        let listed = try await repo.list(accountId: accountId, labelId: labelId, limit: 10)
        XCTAssertEqual(listed.map(\.gmailThreadId), ["thr-2", "thr-3", "thr-1"])
    }

    func test_listRespectsLimit() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, labelId) = try await setupAccountWithInboxLabel(database)
        let threadRepo = GRDBThreadRepository(database: database)
        let messageRepo = GRDBMessageRepository(database: database)

        for i in 0..<5 {
            let t = thread(account: accountId, suffix: "\(i)", at: TimeInterval(1_700_000_000 + i))
            try await threadRepo.upsert([t])
            let m = Message(
                id: MessageID("\(accountId.rawValue):msg-\(i)"),
                accountId: accountId, threadId: t.id,
                gmailMessageId: "msg-\(i)",
                fromAddress: nil, fromName: nil,
                toAddresses: [], ccAddresses: [],
                subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
                receivedAt: t.lastMessageAt,
                isRead: false, isStarred: false, rawSize: nil
            )
            try await messageRepo.upsert([m])
            try await messageRepo.addLabels(messageId: m.id, labelIds: [labelId])
        }

        let listed = try await threadRepo.list(accountId: accountId, labelId: labelId, limit: 3)
        XCTAssertEqual(listed.count, 3)
    }

    func test_delete_removesThread() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, _) = try await setupAccountWithInboxLabel(database)
        let repo = GRDBThreadRepository(database: database)

        let t = thread(account: accountId, suffix: "1", at: 1_700_000_000)
        try await repo.upsert([t])
        try await repo.delete(id: t.id)

        let fetched = try await repo.get(id: t.id)
        XCTAssertNil(fetched)
    }
}
```

Save as `Packages/PigeonStorage/Tests/PigeonStorageTests/ThreadRepositoryTests.swift`.

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter ThreadRepositoryTests 2>&1 | tail -10
```
Expected: compile error — `GRDBThreadRepository` and `GRDBMessageRepository` don't exist.

- [ ] **Step 3: Implement `ThreadRecord.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

struct ThreadRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "threads"

    var id: String
    var accountId: String
    var gmailThreadId: String
    var subject: String?
    var snippet: String?
    var lastMessageAt: Int64
    var messageCount: Int
    var isUnread: Int  // SQLite has no bool; store as 0/1

    enum CodingKeys: String, CodingKey {
        case id
        case accountId = "account_id"
        case gmailThreadId = "gmail_thread_id"
        case subject
        case snippet
        case lastMessageAt = "last_message_at"
        case messageCount = "message_count"
        case isUnread = "is_unread"
    }

    init(from thread: Thread) {
        self.id = thread.id.rawValue
        self.accountId = thread.accountId.rawValue
        self.gmailThreadId = thread.gmailThreadId
        self.subject = thread.subject
        self.snippet = thread.snippet
        self.lastMessageAt = Int64(thread.lastMessageAt.timeIntervalSince1970)
        self.messageCount = thread.messageCount
        self.isUnread = thread.isUnread ? 1 : 0
    }

    func toDomain() -> Thread {
        Thread(
            id: ThreadID(id),
            accountId: AccountID(accountId),
            gmailThreadId: gmailThreadId,
            subject: subject,
            snippet: snippet,
            lastMessageAt: Date(timeIntervalSince1970: TimeInterval(lastMessageAt)),
            messageCount: messageCount,
            isUnread: isUnread != 0
        )
    }
}
```

- [ ] **Step 4: Implement `GRDBThreadRepository.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

public struct GRDBThreadRepository: ThreadRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func list(accountId: AccountID, labelId: LabelID, limit: Int) async throws -> [Thread] {
        try await database.queue.read { db in
            try Self.listSQL(accountId: accountId, labelId: labelId, limit: limit, db: db)
        }
    }

    public func observe(accountId: AccountID, labelId: LabelID, limit: Int) -> AsyncStream<[Thread]> {
        let observation = ValueObservation.tracking { db in
            try Self.listSQL(accountId: accountId, labelId: labelId, limit: limit, db: db)
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func get(id: ThreadID) async throws -> Thread? {
        try await database.queue.read { db in
            try ThreadRecord.fetchOne(db, key: id.rawValue)?.toDomain()
        }
    }

    public func upsert(_ threads: [Thread]) async throws {
        try await database.queue.write { db in
            for thread in threads {
                try ThreadRecord(from: thread).upsert(db)
            }
        }
    }

    public func delete(id: ThreadID) async throws {
        try await database.queue.write { db in
            _ = try ThreadRecord.deleteOne(db, key: id.rawValue)
        }
    }

    /// Threads that have at least one message in the given label,
    /// ordered by `last_message_at DESC`, limited to `limit`.
    private static func listSQL(accountId: AccountID, labelId: LabelID, limit: Int, db: GRDB.Database) throws -> [Thread] {
        let sql = """
            SELECT t.* FROM threads t
            WHERE t.account_id = ?
              AND EXISTS (
                SELECT 1 FROM messages m
                JOIN message_labels ml ON ml.message_id = m.id
                WHERE m.thread_id = t.id AND ml.label_id = ?
              )
            ORDER BY t.last_message_at DESC
            LIMIT ?
            """
        return try ThreadRecord
            .fetchAll(db, sql: sql, arguments: [accountId.rawValue, labelId.rawValue, limit])
            .map { $0.toDomain() }
    }
}
```

- [ ] **Step 5: Run tests**

Note: this task's tests reference `GRDBMessageRepository`, which doesn't exist until Task 7. The compile will fail. **That's expected** — we'll write the message tests AND finish thread tests after Task 7.

For now, just run the build to confirm `GRDBThreadRepository` itself compiles:

```bash
swift build --package-path Packages/PigeonStorage 2>&1 | tail -10
```
Expected: build fails specifically because `ThreadRepositoryTests.swift` references `GRDBMessageRepository`. The non-test target should build cleanly.

Add a TEMPORARY skip mechanism: prepend `func test_listSortsByLastMessageAtDescending()` and `func test_listRespectsLimit()` with `// TEMP: skipped until Task 7's GRDBMessageRepository exists`, and comment out their bodies. Specifically, replace those two test bodies with `func test_listSortsByLastMessageAtDescending() async throws { /* depends on GRDBMessageRepository — completed in Task 7 */ }` (same for the other).

After applying the temporary skip:

```bash
swift test --package-path Packages/PigeonStorage --filter ThreadRepositoryTests 2>&1 | tail -10
```
Expected: `Executed 2 tests, with 0 failures` (the two tests that don't depend on messages: `test_upsertThenGet` and `test_delete_removesThread`).

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonStorage/Sources/PigeonStorage/Records/ThreadRecord.swift Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBThreadRepository.swift Packages/PigeonStorage/Tests/PigeonStorageTests/ThreadRepositoryTests.swift
git commit -m "storage: add ThreadRecord and GRDBThreadRepository

Two label-filter tests are temporarily stubbed; they're restored
in Task 7 once GRDBMessageRepository exists to seed message_labels."
```

---

## Task 7: MessageRecord + MessageLabelRecord + GRDBMessageRepository

The most complex repository: CRUD on messages plus four label-mutation methods (`setLabels`, `addLabels`, `removeLabels`).

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Records/MessageRecord.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Records/MessageLabelRecord.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBMessageRepository.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/MessageRepositoryTests.swift`
- Modify: `Packages/PigeonStorage/Tests/PigeonStorageTests/ThreadRepositoryTests.swift` (restore the two stubbed tests from Task 6)

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonStorage/Tests/PigeonStorageTests/MessageRepositoryTests.swift`:

```swift
import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class MessageRepositoryTests: XCTestCase {
    private func seedAccountThreadAndLabels(_ database: Database) async throws -> (AccountID, ThreadID, LabelID, LabelID) {
        let accountId = AccountID("acc-1")
        let threadId = ThreadID("acc-1:thr-1")
        let inbox = LabelID("acc-1:INBOX")
        let starred = LabelID("acc-1:STARRED")

        try await GRDBAccountRepository(database: database).insert(Account(
            id: accountId, email: "u@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try await GRDBLabelRepository(database: database).upsert([
            Label(id: inbox, accountId: accountId, gmailLabelId: "INBOX", name: "Inbox", type: .system),
            Label(id: starred, accountId: accountId, gmailLabelId: "STARRED", name: "Starred", type: .system)
        ])
        try await GRDBThreadRepository(database: database).upsert([Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: "Hi", snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        return (accountId, threadId, inbox, starred)
    }

    private func sampleMessage(accountId: AccountID, threadId: ThreadID, suffix: String = "1") -> Message {
        Message(
            id: MessageID("\(accountId.rawValue):msg-\(suffix)"),
            accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-\(suffix)",
            fromAddress: "sender@example.com", fromName: "Sender",
            toAddresses: ["me@example.com"], ccAddresses: [],
            subject: "Hi", snippet: "Hello",
            bodyText: "Hello world", bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: 1234
        )
    }

    func test_upsertThenGet() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])

        let fetched = try await repo.get(id: m.id)
        XCTAssertEqual(fetched?.id, m.id)
        XCTAssertEqual(fetched?.bodyText, "Hello world")
    }

    func test_listByThread_returnsMessagesInReceivedOrder() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        var m1 = sampleMessage(accountId: accountId, threadId: threadId, suffix: "1")
        m1.receivedAt = Date(timeIntervalSince1970: 1_700_000_000)
        var m2 = sampleMessage(accountId: accountId, threadId: threadId, suffix: "2")
        m2.receivedAt = Date(timeIntervalSince1970: 1_700_000_100)
        try await repo.upsert([m2, m1])  // intentionally out of order

        let listed = try await repo.list(threadId: threadId)
        XCTAssertEqual(listed.map(\.id.rawValue), ["acc-1:msg-1", "acc-1:msg-2"])
    }

    func test_setRead_togglesIsRead() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        XCTAssertEqual(try await repo.get(id: m.id)?.isRead, false)

        try await repo.setRead(messageId: m.id, isRead: true)
        XCTAssertEqual(try await repo.get(id: m.id)?.isRead, true)

        try await repo.setRead(messageId: m.id, isRead: false)
        XCTAssertEqual(try await repo.get(id: m.id)?.isRead, false)
    }

    func test_addLabels_appendsToMessageLabels() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, inbox, starred) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])

        try await repo.addLabels(messageId: m.id, labelIds: [inbox])
        try await repo.addLabels(messageId: m.id, labelIds: [starred])

        let labels = try await database.queue.read { db in
            try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_id = ?", arguments: [m.id.rawValue]).sorted()
        }
        XCTAssertEqual(labels, [inbox.rawValue, starred.rawValue].sorted())
    }

    func test_removeLabels_removesFromMessageLabels() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, inbox, starred) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        try await repo.addLabels(messageId: m.id, labelIds: [inbox, starred])
        try await repo.removeLabels(messageId: m.id, labelIds: [starred])

        let labels = try await database.queue.read { db in
            try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_id = ?", arguments: [m.id.rawValue])
        }
        XCTAssertEqual(labels, [inbox.rawValue])
    }

    func test_setLabels_replacesExistingSet() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, inbox, starred) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        try await repo.addLabels(messageId: m.id, labelIds: [inbox])

        try await repo.setLabels(messageId: m.id, labelIds: [starred])

        let labels = try await database.queue.read { db in
            try String.fetchAll(db, sql: "SELECT label_id FROM message_labels WHERE message_id = ?", arguments: [m.id.rawValue])
        }
        XCTAssertEqual(labels, [starred.rawValue])
    }

    func test_delete_removesMessage() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let m = sampleMessage(accountId: accountId, threadId: threadId)
        try await repo.upsert([m])
        try await repo.delete(id: m.id)

        let fetched = try await repo.get(id: m.id)
        XCTAssertNil(fetched)
    }

    func test_observe_emitsInitialAndUpdates() async throws {
        let database = try TestDatabase.migrated()
        let (accountId, threadId, _, _) = try await seedAccountThreadAndLabels(database)
        let repo = GRDBMessageRepository(database: database)

        let stream = repo.observe(threadId: threadId)
        var iterator = stream.makeAsyncIterator()
        let initial = await iterator.next()
        XCTAssertEqual(initial, [])

        try await repo.upsert([sampleMessage(accountId: accountId, threadId: threadId)])
        let next = await iterator.next()
        XCTAssertEqual(next?.count, 1)
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter MessageRepositoryTests 2>&1 | tail -15
```
Expected: compile error — `GRDBMessageRepository` doesn't exist.

- [ ] **Step 3: Implement `MessageRecord.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

struct MessageRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "messages"

    var id: String
    var accountId: String
    var threadId: String
    var gmailMessageId: String
    var fromAddress: String?
    var fromName: String?
    var toAddresses: String?     // JSON array
    var ccAddresses: String?     // JSON array
    var subject: String?
    var snippet: String?
    var bodyText: String?
    var bodyHtml: String?
    var receivedAt: Int64
    var isRead: Int
    var isStarred: Int
    var rawSize: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case accountId = "account_id"
        case threadId = "thread_id"
        case gmailMessageId = "gmail_message_id"
        case fromAddress = "from_address"
        case fromName = "from_name"
        case toAddresses = "to_addresses"
        case ccAddresses = "cc_addresses"
        case subject
        case snippet
        case bodyText = "body_text"
        case bodyHtml = "body_html"
        case receivedAt = "received_at"
        case isRead = "is_read"
        case isStarred = "is_starred"
        case rawSize = "raw_size"
    }

    init(from message: Message) {
        self.id = message.id.rawValue
        self.accountId = message.accountId.rawValue
        self.threadId = message.threadId.rawValue
        self.gmailMessageId = message.gmailMessageId
        self.fromAddress = message.fromAddress
        self.fromName = message.fromName
        self.toAddresses = Self.encodeAddresses(message.toAddresses)
        self.ccAddresses = Self.encodeAddresses(message.ccAddresses)
        self.subject = message.subject
        self.snippet = message.snippet
        self.bodyText = message.bodyText
        self.bodyHtml = message.bodyHtml
        self.receivedAt = Int64(message.receivedAt.timeIntervalSince1970)
        self.isRead = message.isRead ? 1 : 0
        self.isStarred = message.isStarred ? 1 : 0
        self.rawSize = message.rawSize
    }

    func toDomain() -> Message {
        Message(
            id: MessageID(id),
            accountId: AccountID(accountId),
            threadId: ThreadID(threadId),
            gmailMessageId: gmailMessageId,
            fromAddress: fromAddress,
            fromName: fromName,
            toAddresses: Self.decodeAddresses(toAddresses),
            ccAddresses: Self.decodeAddresses(ccAddresses),
            subject: subject,
            snippet: snippet,
            bodyText: bodyText,
            bodyHtml: bodyHtml,
            receivedAt: Date(timeIntervalSince1970: TimeInterval(receivedAt)),
            isRead: isRead != 0,
            isStarred: isStarred != 0,
            rawSize: rawSize
        )
    }

    private static func encodeAddresses(_ addresses: [String]) -> String? {
        guard let data = try? JSONEncoder().encode(addresses) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeAddresses(_ raw: String?) -> [String] {
        guard let raw = raw, let data = raw.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
}
```

- [ ] **Step 4: Implement `MessageLabelRecord.swift`**

```swift
import Foundation
import GRDB

struct MessageLabelRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "message_labels"

    var messageId: String
    var labelId: String

    enum CodingKeys: String, CodingKey {
        case messageId = "message_id"
        case labelId = "label_id"
    }
}
```

- [ ] **Step 5: Implement `GRDBMessageRepository.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

public struct GRDBMessageRepository: MessageRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func list(threadId: ThreadID) async throws -> [Message] {
        try await database.queue.read { db in
            try MessageRecord
                .filter(Column("thread_id") == threadId.rawValue)
                .order(Column("received_at"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func observe(threadId: ThreadID) -> AsyncStream<[Message]> {
        let key = threadId.rawValue
        let observation = ValueObservation.tracking { db in
            try MessageRecord
                .filter(Column("thread_id") == key)
                .order(Column("received_at"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
        return liveQueryStream(observation: observation, in: database.queue)
    }

    public func get(id: MessageID) async throws -> Message? {
        try await database.queue.read { db in
            try MessageRecord.fetchOne(db, key: id.rawValue)?.toDomain()
        }
    }

    public func upsert(_ messages: [Message]) async throws {
        try await database.queue.write { db in
            for m in messages {
                try MessageRecord(from: m).upsert(db)
            }
        }
    }

    public func setRead(messageId: MessageID, isRead: Bool) async throws {
        try await database.queue.write { db in
            try db.execute(
                sql: "UPDATE messages SET is_read = ? WHERE id = ?",
                arguments: [isRead ? 1 : 0, messageId.rawValue]
            )
        }
    }

    public func setLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws {
        try await database.queue.write { db in
            try db.execute(
                sql: "DELETE FROM message_labels WHERE message_id = ?",
                arguments: [messageId.rawValue]
            )
            for labelId in labelIds {
                try MessageLabelRecord(messageId: messageId.rawValue, labelId: labelId.rawValue).insert(db)
            }
        }
    }

    public func addLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws {
        try await database.queue.write { db in
            for labelId in labelIds {
                let record = MessageLabelRecord(messageId: messageId.rawValue, labelId: labelId.rawValue)
                try record.upsert(db)
            }
        }
    }

    public func removeLabels(messageId: MessageID, labelIds: Set<LabelID>) async throws {
        try await database.queue.write { db in
            for labelId in labelIds {
                try db.execute(
                    sql: "DELETE FROM message_labels WHERE message_id = ? AND label_id = ?",
                    arguments: [messageId.rawValue, labelId.rawValue]
                )
            }
        }
    }

    public func delete(id: MessageID) async throws {
        try await database.queue.write { db in
            _ = try MessageRecord.deleteOne(db, key: id.rawValue)
        }
    }
}
```

- [ ] **Step 6: Restore the stubbed tests in ThreadRepositoryTests**

Open `Packages/PigeonStorage/Tests/PigeonStorageTests/ThreadRepositoryTests.swift` and restore the bodies of `test_listSortsByLastMessageAtDescending` and `test_listRespectsLimit` to their original full implementations from Task 6 Step 1 (the ones that reference `GRDBMessageRepository`). Remove the `// TEMP: skipped` comment.

- [ ] **Step 7: Run all PigeonStorage tests**

```bash
swift test --package-path Packages/PigeonStorage 2>&1 | tail -15
```
Expected: all tests pass — 3 (storage error) + 3 (live query) + 5 (migration) + 7 (account) + 5 (label) + 4 (thread) + 8 (message) ≈ 35 tests.

- [ ] **Step 8: Commit**

```bash
git add Packages/PigeonStorage
git commit -m "storage: add MessageRecord, MessageLabelRecord, GRDBMessageRepository

Restores the two ThreadRepositoryTests that depend on messages and
label junctions; the full thread-list-by-label flow now works
end-to-end against in-memory SQLite."
```

---

## Task 8: AttachmentRecord + GRDBAttachmentRepository

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Records/AttachmentRecord.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAttachmentRepository.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/AttachmentRepositoryTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class AttachmentRepositoryTests: XCTestCase {
    private func seedAccountThreadMessage(_ database: Database) async throws -> MessageID {
        let accountId = AccountID("acc-1")
        let threadId = ThreadID("acc-1:thr-1")
        let messageId = MessageID("acc-1:msg-1")
        try await GRDBAccountRepository(database: database).insert(Account(
            id: accountId, email: "u@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        try await GRDBThreadRepository(database: database).upsert([Thread(
            id: threadId, accountId: accountId, gmailThreadId: "thr-1",
            subject: nil, snippet: nil,
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            messageCount: 1, isUnread: false
        )])
        try await GRDBMessageRepository(database: database).upsert([Message(
            id: messageId, accountId: accountId, threadId: threadId,
            gmailMessageId: "msg-1",
            fromAddress: nil, fromName: nil,
            toAddresses: [], ccAddresses: [],
            subject: nil, snippet: nil, bodyText: nil, bodyHtml: nil,
            receivedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isRead: false, isStarred: false, rawSize: nil
        )])
        return messageId
    }

    private func attachment(messageId: MessageID, suffix: String = "1") -> Attachment {
        Attachment(
            id: AttachmentID("\(messageId.rawValue):att-\(suffix)"),
            messageId: messageId,
            gmailAttachmentId: "att-\(suffix)",
            filename: "file\(suffix).pdf",
            mimeType: "application/pdf",
            sizeBytes: 1024,
            localPath: nil
        )
    }

    func test_upsertThenList() async throws {
        let database = try TestDatabase.migrated()
        let messageId = try await seedAccountThreadMessage(database)
        let repo = GRDBAttachmentRepository(database: database)

        try await repo.upsert([
            attachment(messageId: messageId, suffix: "1"),
            attachment(messageId: messageId, suffix: "2")
        ])

        let list = try await repo.list(messageId: messageId)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list.map(\.filename).sorted(), ["file1.pdf", "file2.pdf"])
    }

    func test_setLocalPath_updatesPersistedAttachment() async throws {
        let database = try TestDatabase.migrated()
        let messageId = try await seedAccountThreadMessage(database)
        let repo = GRDBAttachmentRepository(database: database)

        let a = attachment(messageId: messageId)
        try await repo.upsert([a])

        try await repo.setLocalPath(id: a.id, localPath: "/tmp/file1.pdf")
        let list = try await repo.list(messageId: messageId)
        XCTAssertEqual(list.first?.localPath, "/tmp/file1.pdf")

        try await repo.setLocalPath(id: a.id, localPath: nil)
        let cleared = try await repo.list(messageId: messageId)
        XCTAssertNil(cleared.first?.localPath)
    }

    func test_upsert_isIdempotent() async throws {
        let database = try TestDatabase.migrated()
        let messageId = try await seedAccountThreadMessage(database)
        let repo = GRDBAttachmentRepository(database: database)

        let a = attachment(messageId: messageId)
        try await repo.upsert([a])
        try await repo.upsert([a])  // second call must not throw
        try await repo.upsert([a])

        let list = try await repo.list(messageId: messageId)
        XCTAssertEqual(list.count, 1)
    }
}
```

Save as `Packages/PigeonStorage/Tests/PigeonStorageTests/AttachmentRepositoryTests.swift`.

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter AttachmentRepositoryTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement `AttachmentRecord.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

struct AttachmentRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "attachments"

    var id: String
    var messageId: String
    var gmailAttachmentId: String
    var filename: String?
    var mimeType: String?
    var sizeBytes: Int?
    var localPath: String?

    enum CodingKeys: String, CodingKey {
        case id
        case messageId = "message_id"
        case gmailAttachmentId = "gmail_attachment_id"
        case filename
        case mimeType = "mime_type"
        case sizeBytes = "size_bytes"
        case localPath = "local_path"
    }

    init(from attachment: Attachment) {
        self.id = attachment.id.rawValue
        self.messageId = attachment.messageId.rawValue
        self.gmailAttachmentId = attachment.gmailAttachmentId
        self.filename = attachment.filename
        self.mimeType = attachment.mimeType
        self.sizeBytes = attachment.sizeBytes
        self.localPath = attachment.localPath
    }

    func toDomain() -> Attachment {
        Attachment(
            id: AttachmentID(id),
            messageId: MessageID(messageId),
            gmailAttachmentId: gmailAttachmentId,
            filename: filename,
            mimeType: mimeType,
            sizeBytes: sizeBytes,
            localPath: localPath
        )
    }
}
```

- [ ] **Step 4: Implement `GRDBAttachmentRepository.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

public struct GRDBAttachmentRepository: AttachmentRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func list(messageId: MessageID) async throws -> [Attachment] {
        try await database.queue.read { db in
            try AttachmentRecord
                .filter(Column("message_id") == messageId.rawValue)
                .order(Column("filename"))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func upsert(_ attachments: [Attachment]) async throws {
        try await database.queue.write { db in
            for a in attachments {
                try AttachmentRecord(from: a).upsert(db)
            }
        }
    }

    public func setLocalPath(id: AttachmentID, localPath: String?) async throws {
        try await database.queue.write { db in
            try db.execute(
                sql: "UPDATE attachments SET local_path = ? WHERE id = ?",
                arguments: [localPath, id.rawValue]
            )
        }
    }
}
```

- [ ] **Step 5: Run tests**

```bash
swift test --package-path Packages/PigeonStorage --filter AttachmentRepositoryTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonStorage/Sources/PigeonStorage/Records/AttachmentRecord.swift Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAttachmentRepository.swift Packages/PigeonStorage/Tests/PigeonStorageTests/AttachmentRepositoryTests.swift
git commit -m "storage: add AttachmentRecord and GRDBAttachmentRepository"
```

---

## Task 9: SyncStateRecord + GRDBSyncStateRepository

**Files:**
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Records/SyncStateRecord.swift`
- Create: `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBSyncStateRepository.swift`
- Create: `Packages/PigeonStorage/Tests/PigeonStorageTests/SyncStateRepositoryTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import Foundation
import PigeonCore
@testable import PigeonStorage

final class SyncStateRepositoryTests: XCTestCase {
    private func seedAccount(_ database: Database, id: String = "acc-1") async throws -> AccountID {
        let accountId = AccountID(id)
        try await GRDBAccountRepository(database: database).insert(Account(
            id: accountId, email: "\(id)@example.com", displayName: nil,
            provider: .gmail, historyId: nil, lastFullSyncAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        return accountId
    }

    func test_get_returnsNilWhenNoState() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await seedAccount(database)
        let repo = GRDBSyncStateRepository(database: database)

        let fetched = try await repo.get(accountId: accountId)
        XCTAssertNil(fetched)
    }

    func test_upsertThenGet_roundTripsAllFields() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await seedAccount(database)
        let repo = GRDBSyncStateRepository(database: database)

        let state = SyncState(
            accountId: accountId,
            lastHistoryId: "12345",
            lastSyncAt: Date(timeIntervalSince1970: 1_700_000_100),
            lastSyncStatus: .success,
            lastSyncError: nil
        )
        try await repo.upsert(state)

        let fetched = try await repo.get(accountId: accountId)
        XCTAssertEqual(fetched, state)
    }

    func test_upsertOverwrites() async throws {
        let database = try TestDatabase.migrated()
        let accountId = try await seedAccount(database)
        let repo = GRDBSyncStateRepository(database: database)

        try await repo.upsert(SyncState(
            accountId: accountId, lastHistoryId: "1",
            lastSyncAt: Date(timeIntervalSince1970: 1), lastSyncStatus: .success, lastSyncError: nil
        ))
        try await repo.upsert(SyncState(
            accountId: accountId, lastHistoryId: "2",
            lastSyncAt: Date(timeIntervalSince1970: 2), lastSyncStatus: .error, lastSyncError: "boom"
        ))

        let fetched = try await repo.get(accountId: accountId)
        XCTAssertEqual(fetched?.lastHistoryId, "2")
        XCTAssertEqual(fetched?.lastSyncStatus, .error)
        XCTAssertEqual(fetched?.lastSyncError, "boom")
    }
}
```

Save as `Packages/PigeonStorage/Tests/PigeonStorageTests/SyncStateRepositoryTests.swift`.

- [ ] **Step 2: Run to verify failure**

```bash
swift test --package-path Packages/PigeonStorage --filter SyncStateRepositoryTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement `SyncStateRecord.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

struct SyncStateRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "sync_state"

    var accountId: String
    var lastHistoryId: String?
    var lastSyncAt: Int64?
    var lastSyncStatus: String?
    var lastSyncError: String?

    enum CodingKeys: String, CodingKey {
        case accountId = "account_id"
        case lastHistoryId = "last_history_id"
        case lastSyncAt = "last_sync_at"
        case lastSyncStatus = "last_sync_status"
        case lastSyncError = "last_sync_error"
    }

    init(from state: SyncState) {
        self.accountId = state.accountId.rawValue
        self.lastHistoryId = state.lastHistoryId
        self.lastSyncAt = state.lastSyncAt.map { Int64($0.timeIntervalSince1970) }
        self.lastSyncStatus = state.lastSyncStatus?.rawValue
        self.lastSyncError = state.lastSyncError
    }

    func toDomain() -> SyncState {
        SyncState(
            accountId: AccountID(accountId),
            lastHistoryId: lastHistoryId,
            lastSyncAt: lastSyncAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            lastSyncStatus: lastSyncStatus.flatMap { SyncState.Status(rawValue: $0) },
            lastSyncError: lastSyncError
        )
    }
}
```

- [ ] **Step 4: Implement `GRDBSyncStateRepository.swift`**

```swift
import Foundation
import GRDB
import PigeonCore

public struct GRDBSyncStateRepository: SyncStateRepository {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func get(accountId: AccountID) async throws -> SyncState? {
        try await database.queue.read { db in
            try SyncStateRecord.fetchOne(db, key: accountId.rawValue)?.toDomain()
        }
    }

    public func upsert(_ state: SyncState) async throws {
        try await database.queue.write { db in
            try SyncStateRecord(from: state).upsert(db)
        }
    }
}
```

- [ ] **Step 5: Run tests**

```bash
swift test --package-path Packages/PigeonStorage --filter SyncStateRepositoryTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonStorage/Sources/PigeonStorage/Records/SyncStateRecord.swift Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBSyncStateRepository.swift Packages/PigeonStorage/Tests/PigeonStorageTests/SyncStateRepositoryTests.swift
git commit -m "storage: add SyncStateRecord and GRDBSyncStateRepository"
```

---

## Task 10: Final verification — full suite + app build

**Files:** none modified.

- [ ] **Step 1: Run all PigeonStorage tests**

```bash
swift test --package-path Packages/PigeonStorage 2>&1 | tail -10
```
Expected: all suites pass (~35+ tests total), 0 failures.

- [ ] **Step 2: Verify the app still builds**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Inventory check**

```bash
for f in \
  Packages/PigeonStorage/Sources/PigeonStorage/Database.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/StorageError.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/LiveQueryBridge.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Schema/MigrationV1.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Records/AccountRecord.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Records/LabelRecord.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Records/ThreadRecord.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Records/MessageRecord.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Records/MessageLabelRecord.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Records/AttachmentRecord.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Records/SyncStateRecord.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAccountRepository.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBLabelRepository.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBThreadRepository.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBMessageRepository.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAttachmentRepository.swift \
  Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBSyncStateRepository.swift \
  Packages/PigeonStorage/Tests/PigeonStorageTests/Helpers/TestDatabase.swift; do
  test -f "$f" && echo "OK $f" || echo "MISSING $f"
done
```
Expected: 18 lines of `OK ...`.

- [ ] **Step 4: Confirm placeholder is gone**

```bash
test ! -f Packages/PigeonStorage/Sources/PigeonStorage/_PigeonStorage.swift && echo "OK: placeholder removed" || echo "FAIL: placeholder still present"
test ! -f Packages/PigeonStorage/Tests/PigeonStorageTests/_PigeonStorageTests.swift && echo "OK: placeholder test removed" || echo "FAIL: placeholder test still present"
```
Expected: two `OK` lines.

- [ ] **Step 5: Confirm working tree is clean**

```bash
git status --porcelain
```
Expected: empty.

- [ ] **Step 6: Report to architect**

Report: "Plan B complete. PigeonStorage has full GRDB-based implementations of all 6 repositories, schema v1 covers all 7 tables, in-memory tests pass across ~35 cases, the app target still builds. Ready for Plan C (PigeonAuth)."

---

## Self-Review Notes

- **Spec coverage:** Plan B covers spec §5 (data model — all 7 tables created in MigrationV1), §10 errors (StorageError conforms to PigeonError), §11 testing strategy (in-memory SQLite per test, no mocks of DB). Repository protocols from PigeonCore (Plan A §4.3 of agent workflow spec) all get concrete implementations.
- **TDD discipline:** every task has the failing-test-first → run-to-fail → implement → run-to-pass → commit cycle. The strict-TDD requirement from the agent workflow spec (§5.3, applies to all `PigeonStorage` work) is honored throughout.
- **Type consistency:** All Record types use snake_case column names matching MigrationV1. All `toDomain()` round-trips have been verified by writing the test before the implementation. AsyncStream is used uniformly for live queries.
- **Booleans:** stored as `INTEGER` 0/1 in SQLite, mapped to Swift `Bool` in records, exposed as `Bool` in domain types. Pattern is consistent across Thread, Message records.
- **Date handling:** all dates stored as `Int64` Unix epoch seconds. Records convert via `Int64(date.timeIntervalSince1970)` ↔ `Date(timeIntervalSince1970:)`. Sub-second precision is dropped intentionally — Gmail timestamps are second-precision.
- **The one cross-task dependency** (Task 6 thread tests depending on Task 7 messages) is explicitly handled with a temporary stub + restore in Task 7. The plan reader doesn't have to discover this — Task 6 Step 5 calls it out.
- **No placeholders:** scanned for TBD/TODO; none present.
- **Things deliberately deferred:** no schema v2 (no migration logic to test rollforward yet), no full-text search index (FTS5 added in a later spec when search UI lands), no encrypted databases (Keychain protects tokens; message bodies sit unencrypted in SQLite per spec §3).
