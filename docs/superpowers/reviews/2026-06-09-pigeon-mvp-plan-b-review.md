# Review — Pigeon MVP Plan B (PigeonStorage: GRDB schema + repositories) — 2026-06-09

**Diff range:** `d747bea..HEAD` (commits `bd29eef` → `0106ab5`, 9 execution commits)
**Files reviewed:** 18 implementation files (`Database.swift`, `StorageError.swift`, `LiveQueryBridge.swift`, `Schema/MigrationV1.swift`, 7 `Records/*.swift`, 6 `Repositories/GRDB*.swift`) + 9 test files (`StorageErrorTests`, `LiveQueryBridgeTests`, `DatabaseMigrationTests`, 6 `*RepositoryTests`, `Helpers/TestDatabase.swift`) + `PigeonCore/Repositories.swift` / `Mail.swift` / `Account.swift` / `IDs.swift` / `Errors.swift` for protocol contracts.
**Verdict:** APPROVE-WITH-NOTES

Plan B is a clean, well-structured delivery. All 7 spec §5 tables are present in `MigrationV1` with correct columns, types, NOT NULL constraints, UNIQUE constraints, and FK cascades; the three required indexes (`idx_threads_account_last_msg`, `idx_messages_thread`, `idx_message_labels_label`) are created. Every protocol method from every `PigeonCore` repository protocol is implemented exactly once with the expected signature, and the records faithfully round-trip every field at second precision. `StorageError` conforms to `PigeonError` and projects sensible `UserFacingError` values. The architecture stayed disciplined: records know GRDB but not repositories; repositories know records but expose only domain types; `liveQueryStream` is the only place that bridges `ValueObservation` to `AsyncStream`, and every `observe(...)` implementation uses it. Test isolation via in-memory DB-per-test is correctly applied. The Task 6 deferred tests for `GRDBThreadRepository.list()` — which depend on the `EXISTS`-based label-join SQL — were restored in Task 7 and actively exercise both the JOIN and the `LIMIT` clause.

No BLOCKING findings. Several ADVISORY notes about error-mapping breadth, test coverage gaps around constraints, and a hardcoded migration version follow.

## Findings

### [ADVISORY] `StorageError.constraintViolation` and `.other` cases are defined but never thrown (confidence: 90)

**File:** `Packages/PigeonStorage/Sources/PigeonStorage/StorageError.swift:7-8` (and call sites across `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDB*.swift`)

`StorageError` exposes four cases — `migrationFailed`, `notFound`, `constraintViolation`, `other` — but only `migrationFailed` is ever constructed in the source. Every repository write call (`insert`, `update`, `upsert`, `delete`, raw `db.execute` UPDATE/DELETE) lets the underlying GRDB `DatabaseError` propagate untouched. Practical impact:

- A UNIQUE-violation in `accounts.email` raised by `repo.insert(...)` surfaces as a raw `GRDB.DatabaseError`, not as `StorageError.constraintViolation(detail:)`.
- Calling `repo.update(_:)` on a row that doesn't exist throws a generic `PersistenceError.recordNotFound`, not `StorageError.notFound(entity:id:)`.
- Spec §10 expects callers to be able to project storage errors into `UserFacingError`. With raw GRDB errors leaking out, the UI's `catch let err as PigeonError` path will miss them and fall to the catch-all "Something went wrong" branch.

This is consistent with the "storage errors should be programmer errors" framing in spec §10, but in that case the unused cases are misleading scaffolding.

**Recommendation:** Either (a) add a small `mapGRDBError` helper used by each `database.queue.write { ... }` block that translates `SQLITE_CONSTRAINT` to `.constraintViolation(detail:)` and other `DatabaseError`s to `.other(underlying:)`, or (b) delete the two unused cases and document in `StorageError.swift` that storage errors are expected to bubble up as raw GRDB errors for log-and-crash treatment. Option (a) is preferred because spec §10 explicitly enumerates `StorageError: schema, query, migration failures` — meaning the layer was designed to wrap, not pass through.

---

### [ADVISORY] FK / UNIQUE constraint violations have no test coverage (confidence: 85)

**File:** `Packages/PigeonStorage/Tests/PigeonStorageTests/*.swift` (all repository tests)

Only `DatabaseMigrationTests.test_emailIsUnique` exercises a constraint violation — and it does so against the raw schema using `db.execute`, not through any repository. None of the repository test files assert what happens when:

- `GRDBAccountRepository.insert` is called twice with the same email (UNIQUE on `accounts.email`).
- `GRDBLabelRepository.upsert` writes a label whose `account_id` doesn't exist in `accounts` (FK violation).
- `GRDBMessageRepository.addLabels` / `setLabels` is called with a `LabelID` that doesn't exist (FK violation on `message_labels.label_id`).
- `GRDBMessageRepository.upsert` writes a message whose `thread_id` doesn't exist (FK violation on `messages.thread_id`).
- `GRDBThreadRepository.upsert` writes a thread whose `account_id` doesn't exist (FK violation on `threads.account_id`).
- Cascading delete: deleting an `Account` actually wipes its dependent labels/threads/messages/message_labels/attachments/sync_state.

The cascade-delete behavior in particular is load-bearing for the "Remove account" flow in spec §5 ("All tables account-scoped; cascade deletes on account removal") and §9 (Settings → Remove account). Right now there is no test proving the schema actually cascades the way the spec promises.

**Recommendation:** Add one test per repository that asserts the expected `DatabaseError` (or `StorageError` once the previous finding is addressed) on its primary FK/UNIQUE violation, plus a single `CascadeDeleteTests.test_deletingAccount_cascadesToAllDependentTables` that seeds one account + one row in every other table and asserts they are all gone after `accountRepo.delete(id:)`. That last test alone catches both schema regressions and any future migration that forgets a `ON DELETE CASCADE`.

---

### [ADVISORY] `runMigrations` hard-codes `version: 1` in the error payload (confidence: 80)

**File:** `Packages/PigeonStorage/Sources/PigeonStorage/Database.swift:35,40`

`StorageError.migrationFailed(version: 1, ...)` is constructed unconditionally inside `runMigrations`, regardless of which registered migration actually failed. Today there is only one migration so this is harmless, but the migrator is the central extension point for future v2/v3 migrations (spec §5: "every change ships with both a forward migration and a unit test"). When a v2 migration is added and fails, the user-facing message will incorrectly say "A database migration to version 1 failed."

**Recommendation:** Either iterate registered migration identifiers and report the latest one in the message, or change the case to `migrationFailed(identifier: String, underlying: String)` and pass `MigrationV1.identifier` (and future identifiers). The latter aligns better with GRDB's named-migration model — the version is an internal numbering convention the user does not see.

---

### [ADVISORY] `liveQueryStream` silently swallows `ValueObservation` errors (confidence: 80)

**File:** `Packages/PigeonStorage/Sources/PigeonStorage/LiveQueryBridge.swift:16-18`

```swift
onError: { _ in
    continuation.finish()
},
```

The error parameter is discarded. From a consumer's perspective, an underlying database failure (disk full, schema mismatch, corrupted store, FK violation triggered by a concurrent writer the observation can't reconcile) is indistinguishable from normal stream completion. Every UI view model that subscribes to `repo.observe(...)` will see the list go stale forever with no logged signal. This is a quiet failure mode that will be very hard to diagnose in the field.

`AsyncStream<Value>` itself can't carry an error, so the fix is necessarily either (a) switch the API to `AsyncThrowingStream<Value, Error>` (and update the four `PigeonCore` `observe*` protocol return types), or (b) log the error via `os.Logger` before finishing the stream. Option (b) is the minimum acceptable bar: spec §10 says "Sync events log at `.debug`. Errors at `.error`." — silent observation termination is the opposite of that policy.

**Recommendation:** Inject (or `@preconcurrency import os` and instantiate) a `Logger(subsystem: "com.verswyvel.pigeon", category: "storage")` in `LiveQueryBridge.swift` and log `error("liveQueryStream terminated: \(error)")` before finishing. Revisit (a) when `PigeonUI` is built in Plan F — view models will likely want explicit error surfaces.

---

### [ADVISORY] `Provider`/`LabelType` decode fall back silently to a default (confidence: 75)

**File:** `Packages/PigeonStorage/Sources/PigeonStorage/Records/AccountRecord.swift:44`, `Packages/PigeonStorage/Sources/PigeonStorage/Records/LabelRecord.swift:36`

```swift
provider: Provider(rawValue: provider) ?? .gmail,
type: Label.LabelType(rawValue: type) ?? .user
```

If a future migration writes a `provider` value other than `"gmail"` (Outlook is in the deferred list per spec §14), or a `type` value other than `"system"`/`"user"`, these records silently coerce to `.gmail` / `.user`. The corruption is undetectable from outside the record. The MVP scope is gmail-only so the immediate risk is zero, but the same pattern will be copy-pasted into `OutlookRecord` later and will quietly drop Outlook accounts as gmail.

**Recommendation:** Either throw `StorageError.other(underlying: "unknown provider value: \(provider)")` from `toDomain()` (would require making `toDomain` throwing), or log at `.error` before defaulting. At minimum, add a `// TODO: Plan G — replace fallback with throw when Outlook lands` comment so the next implementer sees the trap.

---

### [ADVISORY] `MessageRecord` JSON address encoding silently produces `nil` on encode failure and `[]` on decode failure (confidence: 70)

**File:** `Packages/PigeonStorage/Sources/PigeonStorage/Records/MessageRecord.swift:84-92`

```swift
private static func encodeAddresses(_ addresses: [String]) -> String? {
    guard let data = try? JSONEncoder().encode(addresses) else { return nil }
    return String(data: data, encoding: .utf8)
}

private static func decodeAddresses(_ raw: String?) -> [String] {
    guard let raw = raw, let data = raw.data(using: .utf8) else { return [] }
    return (try? JSONDecoder().decode([String].self, from: data)) ?? []
}
```

Two `try?` swallows mask two real failures: (a) `JSONEncoder` failing on an array of `String` is practically impossible but the silent path means the column ends up `NULL` and the message looks like it has no recipients on re-read; (b) `JSONDecoder` failing means a malformed cell (legacy data, corruption, schema drift) silently becomes "this message was sent to nobody", which will then propagate into the reply composer's To/Cc fields. Empty `[]` and "decode failed" are indistinguishable from the caller's perspective.

Also worth noting: there is no round-trip test that proves `["a@x", "b@x"]` survives the JSON encode/decode cycle through SQLite. Every test that touches addresses uses `[]` or a single address; the only "real" address test (`MessageRepositoryTests.test_upsertThenGet`) sets `toAddresses: ["me@example.com"]` and asserts only `bodyText`, not the addresses.

**Recommendation:** Add one explicit round-trip test in `MessageRepositoryTests` that inserts a message with `toAddresses: ["a@x.com", "b@x.com"]` and `ccAddresses: ["c@x.com"]` and asserts `fetched?.toAddresses == ["a@x.com", "b@x.com"]` after a `repo.get(id:)`. Separately, consider logging the decode failure at `.error` rather than swallowing it.

---

### [ADVISORY] `AccountRepository.all()` test name claims "creation order" but the SQL has no ORDER BY (confidence: 70)

**File:** `Packages/PigeonStorage/Tests/PigeonStorageTests/AccountRepositoryTests.swift:37-47`; `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAccountRepository.swift:12-16`

The test `test_all_returnsAllAccountsInCreationOrder` calls `.sorted()` on the result before asserting, which means it does not actually verify creation-order semantics — any return order would pass. The repository implementation matches: `AccountRecord.fetchAll(db)` returns rows in unspecified order (SQLite is free to return them in any order; in practice it's insertion order for a single-page table, but that's not guaranteed and definitely not "creation order"). The protocol does not specify an order either, so this is not a correctness bug — but the test name is actively misleading and gives false confidence.

**Recommendation:** Either (a) add `ORDER BY created_at` to `GRDBAccountRepository.all()` and `observe()` and drop the `.sorted()` in the test (matches the test name and gives the sidebar a stable ordering), or (b) rename the test to `test_all_returnsAllAccounts` and remove the ordering claim from the test name. Option (a) is mildly preferable because spec §9's `AccountSidebar` clearly expects a stable order.

---

### [ADVISORY] Soft-delete behavior: `delete(id:)` on a missing key succeeds silently (confidence: 70)

**File:** `Packages/PigeonStorage/Sources/PigeonStorage/Repositories/GRDBAccountRepository.swift:43-47` (and the analogous `delete` / `setLocalPath` / `setRead` methods across all repositories)

```swift
public func delete(id: AccountID) async throws {
    try await database.queue.write { db in
        _ = try AccountRecord.deleteOne(db, key: id.rawValue)
    }
}
```

`deleteOne` returns a `Bool` indicating whether anything was deleted; the return value is discarded with `_ =`. The same pattern recurs in `GRDBThreadRepository.delete`, `GRDBMessageRepository.delete`, and in the raw-SQL `UPDATE` helpers (`setRead`, `setLocalPath`, `removeLabels`, etc.) that don't check `db.changesCount`. None of these surface `StorageError.notFound` when the target row is absent. This is a deliberate idempotent choice and is fine for MVP, but it means callers can never distinguish "I deleted X" from "X didn't exist to begin with" — which matters for the sync engine's reconciliation logic in Plan E (e.g. when applying a `messagesDeleted` history event for a message that was already locally deleted).

**Recommendation:** Document the idempotent-delete contract explicitly in the `PigeonCore` repository protocols (`/// Deleting a missing id is a no-op.`) so Plan E doesn't have to rediscover this empirically. No code change required in Plan B itself.

---

### [ADVISORY] `liveQueryStream` is exposed as `public` but only repositories call it (confidence: 70)

**File:** `Packages/PigeonStorage/Sources/PigeonStorage/LiveQueryBridge.swift:9`

```swift
public func liveQueryStream<Value: Sendable>(
    observation: ValueObservation<ValueReducers.Fetch<Value>>,
    in dbReader: any DatabaseReader
) -> AsyncStream<Value>
```

The function is `public`, but its first parameter is a GRDB `ValueObservation` and its second is `any DatabaseReader` — both GRDB types. Per the architecture rule in spec §4 ("A view cannot import GRDB directly"), no consumer outside `PigeonStorage` can construct the inputs. The function only needs to be visible inside the package. Making it `public` widens the API surface for no caller benefit and means future package-internal refactors will be source-breaking to other packages even though nothing actually imports it.

**Recommendation:** Drop the `public` modifier (defaults to `internal`). Same for `Database.queue` — it's `public let queue: DatabaseQueue` but only the in-package repositories read it. If keeping it public is intentional (e.g. for a future migration-utility CLI), leave a `// public for X` comment so future readers know.

---

## Praise

- **Schema fidelity.** `MigrationV1.swift` is a near-byte-for-byte transcription of spec §5 down to column order, default values, and the three named indexes. The `is_unread INTEGER NOT NULL DEFAULT 0` pattern is consistent across `threads.is_unread`, `messages.is_read`, `messages.is_starred`. No drift.
- **`EXISTS`-based thread-list SQL.** `GRDBThreadRepository.listSQL` correctly uses `EXISTS (SELECT 1 FROM messages JOIN message_labels ...)` rather than a `DISTINCT` join, which keeps the result set small and lets the `idx_message_labels_label` index do real work. And the two restored tests (`test_listSortsByLastMessageAtDescending`, `test_listRespectsLimit`) genuinely exercise both ordering and the `LIMIT` clause through the full label-join path.
- **Test isolation discipline.** Every repository test starts from `TestDatabase.migrated()`. No shared state, no `setUp`-style leakage, no temp-file cleanup needed. The `Helpers/TestDatabase` factory is small and clear.
- **Sendable boundary kept narrow.** `@preconcurrency import GRDB` appears exactly in the files that need it (every record, every repository, `Database.swift`, `LiveQueryBridge.swift`); it does not bleed into `StorageError.swift` (which has no GRDB types) or any test file that doesn't directly need GRDB symbols.
- **Records are internal, repositories are public structs.** The access-modifier discipline is correct: GRDB persistence shapes never leak across the module boundary; only `GRDB*Repository` structs and the `Database` factory are visible from outside `PigeonStorage`.
- **TDD trail is intact.** Each of the nine commits adds tests first (per the plan's Step 1) and the commit messages are accurate and minimal. The Task 6 → Task 7 "temporarily stub two tests, restore them in the next commit" handoff is visible in the commit history and the restored tests are the originally-specified ones — no shortcuts were taken.
