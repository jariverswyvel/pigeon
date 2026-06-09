# Review — pigeon-mvp-plan-e — 2026-06-09

**Diff range:** `5993605..HEAD` (10 commits)
**Files reviewed:** 9 source files in Packages/PigeonSync/Sources/PigeonSync/
**Verdict:** APPROVE-WITH-NOTES

## Findings

### [BLOCKING] ReplySender silently swallows fetch-back failure (confidence: 85)

**File:** `Packages/PigeonSync/Sources/PigeonSync/ReplySender.swift:68-74`

When `messagesGet.get` throws after a successful send, the catch block returns a synthesized `Result` built from the raw `sendResult.id`/`sendResult.threadId` without any namespacing check, and without surfacing the failure. The returned `MessageID`/`ThreadID` are constructed locally via string interpolation, but no `Thread` row, `Message` row, or `Attachment` rows are written — so the UI may receive a "successful" result whose IDs do not yet resolve in storage until the next incremental sync. Any caller that immediately reads the thread (e.g. to scroll to the new reply) will see nothing. The error is also not logged or wrapped, making the failure mode invisible.

**Recommendation:** Either (a) write a minimal placeholder `Message`/`Thread` row from the data we already have (sender, subject, body) so reads are consistent, or (b) treat fetch-back failure as a non-fatal warning surfaced via the existing `SyncError.apiError` channel and let the caller decide. At minimum capture the swallowed error so it is observable.

---

### [BLOCKING] MarkAsRead partial-failure leaves divergent local/remote state (confidence: 80)

**File:** `Packages/PigeonSync/Sources/PigeonSync/MarkAsRead.swift:26-41`

The loop modifies each unread message and updates local state one-by-one. If the third of five `gmail.messagesModify.modify` calls throws, the first two messages are already marked read both remotely and locally, but the function throws and the caller sees a generic `markAsReadFailed`. There's no retry, no partial-success result, and the caller cannot tell how much progress was made. Worse, if the local `setRead` succeeds but a later remote `modify` fails, the local DB shows a message as read while Gmail still has the UNREAD label — the next incremental sync will not re-flip it because there is no `labelsRemoved(UNREAD)` history entry.

**Recommendation:** Either collect per-message results and return a `MarkAsReadResult { succeeded: [MessageID], failed: [(MessageID, Error)] }`, or invert the order (always update local *after* remote ack within a single message) and continue past per-message failures, then throw an aggregated error at the end.

---

### [ADVISORY] IncrementalSync overwrites historyId on a partial-page failure (confidence: 75)

**File:** `Packages/PigeonSync/Sources/PigeonSync/IncrementalSync.swift:33-121`

`latestHistoryId` is updated inside the page loop (line 109), but the `syncState.upsert` only runs after the loop completes successfully (line 113). If `messages.get` throws mid-page (line 72) — which is wrapped as `SyncError.apiError` and re-thrown — `latestHistoryId` already moved past the failed delta in memory, but is discarded because the upsert never happens. That is correct for this run. However, the loop *also* uses the original `startHistoryId` as the API parameter for every page (line 42), so repeated pages re-fetch the same window — fine semantically, but means a single broken `messages.get` will block sync indefinitely. There's no skip/quarantine for a poison message.

**Recommendation:** Consider catching per-message-get failures, recording them (e.g. a `messageId` quarantine list in `syncState` or a log), and advancing past them on the next run. At minimum, document the behaviour: "one bad message id will halt sync until it succeeds or is purged remotely."

---

### [ADVISORY] AccountSyncCoordinator polling has no jitter and no backoff (confidence: 80)

**File:** `Packages/PigeonSync/Sources/PigeonSync/AccountSyncCoordinator.swift:114-124`

`start()` schedules `syncNow()` every `pollInterval` seconds with `try?` swallowing all errors. Consequences: (1) a persistent failure (e.g. expired refresh token, network down) silently burns API quota every 60s with no exponential backoff; (2) all registered accounts started at the same time will hit Gmail in lockstep — fine for two accounts, a problem if the surface grows; (3) `syncNow` errors are completely invisible — even `historyExpired` recovery via the catch block in `syncNow` is fine, but transient auth/api errors deserve at least a sync-state record (note: `IncrementalSync` doesn't write a failure state, unlike `InitialSync`).

**Recommendation:** Add light jitter (`±10%`) to the sleep, add exponential backoff on consecutive failures (cap at e.g. 10 minutes), and persist `lastSyncStatus = .error` from `IncrementalSync` on failure (matching the `InitialSync` pattern).

---

### [ADVISORY] AuthCoordinator+AccessTokenProvider extension is a public conformance with no nominal type (confidence: 70)

**File:** `Packages/PigeonSync/Sources/PigeonSync/AccessTokenProvider.swift:12`

`extension AuthCoordinator: AccessTokenProvider {}` couples `PigeonSync` to `PigeonAuth` purely for the retroactive conformance. This is the right ergonomic call for the app, but it makes `PigeonSync` un-usable without `PigeonAuth` and means PigeonAuth changes to `accessToken(forEmail:)`'s signature would silently break the conformance only at the consumer call site. Consider whether the conformance belongs in a tiny `PigeonSyncAuthGlue` target, or at least an `@retroactive` annotation (Swift 6) to make the intent explicit.

**Recommendation:** Either move the conformance into the app target (where the wiring happens) or annotate as `@retroactive` and add a one-line compile-time check that `AuthCoordinator.accessToken(forEmail:)` resolves to the protocol method.

---

### [ADVISORY] SyncManager has no `runInitialIfNeeded`-on-`startAll` convenience (confidence: 70)

**File:** `Packages/PigeonSync/Sources/PigeonSync/SyncManager.swift:72-76`

`startAll()` starts polling without ensuring `runInitialIfNeeded` ran first. A caller who forgets the explicit `runInitialIfNeeded` call will see `IncrementalSync.run` throw `configurationMissing` ("no last_history_id"), which is then swallowed by `try? await self?.syncNow()` in the polling loop — silent failure, account never syncs. This is a foot-gun for the most likely call sequence.

**Recommendation:** Either make `startAll()` call `runInitialIfNeeded()` on each coordinator first, or have `AccountSyncCoordinator.start()` run `runInitialIfNeeded()` before entering the polling loop.

---

## Praise

- **Error wrapping discipline is exemplary** — every external boundary (auth, gmail, storage) has its own do/catch that wraps into a `SyncError` variant with useful detail; the consistent `wrapStorage`/`wrapStorageReturning` helpers keep noise out of the happy path.
- **Actor topology is right-sized** — one `SyncManager` actor over a dict of per-account `AccountSyncCoordinator` actors is the cleanest possible model for "multi-account, per-account state, shared client"; no shared mutable state escapes.
- **Test seams are first-class** — the `AccessTokenProvider` protocol is small, `Sendable`, focused on the one method PigeonSync needs, and the `GmailClient`/repository protocols flow cleanly into the orchestrators as plain parameters. Easy to substitute fakes, no DI framework needed.
- **`historyExpired` recovery path is correctly implemented** — the type-narrowing on `SyncError.historyExpired` in `AccountSyncCoordinator.syncNow`, followed by re-seeding from `account.historyId` and re-running `InitialSync`, matches the Gmail API contract and degrades gracefully.
- **Public API surface is minimal and intentional** — every public type has a clear job (`SyncError`, `SyncEvents`, `NewMessagesArrived`, `SyncManager`, `AccountSyncCoordinator`, the four namespace enums). No leaking helpers, no unnecessary mutability, all init params explicit. The `coordinator(forAccountId:)` accessor is a nice escape hatch for tests without bloating the API.
