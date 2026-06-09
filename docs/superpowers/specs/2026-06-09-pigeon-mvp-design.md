# Pigeon MVP — Design Spec

**Date:** 2026-06-09
**Status:** Draft, awaiting user review
**Project:** Pigeon (native macOS mail client)
**Scope:** Application MVP — read + reply Gmail client with multi-account support.
**Depends on:** [Pigeon Agent Workflow Spec](2026-06-09-pigeon-agent-workflow-design.md) (defines the dev process used to build this)

---

## 1. Goal

Ship a usable read+reply Gmail client for macOS that supports one or more accounts, syncs inboxes incrementally, renders HTML mail safely, lets the user reply in plain text, and surfaces new mail through native notifications. All credentials in Keychain. All data in a local SQLite database. Dev-build only — no notarization or distribution in this spec.

## 2. Non-goals

The following are deliberately deferred to later specs:

- **Compose from scratch.** Only replies in MVP. Compose is its own spec.
- **Other providers.** No Outlook / Exchange / Office 365 / IMAP fallback in MVP. Each gets its own spec.
- **Search UI** and **label management UI**. Read paths only; no archive/delete/star UI; no creating labels.
- **Drafts persistence.** Composer state is in-memory only. Close = lose.
- **HTML reply composer.** Plain text only. Rich text composing is multi-week work.
- **Push.** No Gmail Watch + Pub/Sub integration. 60-second polling only.
- **Distribution.** No notarization, no Developer ID signing, no App Store.
- **Inline image rendering** in the reader; no QuickLook preview for attachments.
- **iOS / iPadOS.** macOS only.
- **Background sync.** Foreground polling only.
- **Conversation view refinements** like collapsed quoted text, smart timestamps.
- **CI / GitHub Actions.**

## 3. Tech stack

- **Deployment:** macOS 15 Sequoia+
- **UI:** SwiftUI 5, `@Observable` view models, `NavigationSplitView` for the three-column layout
- **Language mode:** Swift 6 with strict concurrency enabled
- **Concurrency:** async/await throughout; no `DispatchQueue` except where Apple APIs require it
- **Storage:** SQLite via [GRDB](https://github.com/groue/GRDB.swift) (3rd-party dep, architect-approved)
- **OAuth:** `ASWebAuthenticationSession` with PKCE
- **Keychain:** macOS Security framework via `KeychainAccess` (3rd-party dep, architect-approved)
- **HTML rendering:** `WKWebView` with JavaScript disabled and a content-rule list blocking remote subresources; per-message "Load remote images" toggle
- **Notifications:** `UNUserNotificationCenter` for new-mail banners
- **Logging:** `os.Logger` with subsystem `com.verswyvel.pigeon`; one category per package
- **Snapshot tests:** [`pointfreeco/swift-snapshot-testing`](https://github.com/pointfreeco/swift-snapshot-testing) (3rd-party dep, architect-approved)

## 4. Repository layout

```
Pigeon/
├── Pigeon.xcodeproj            # thin app shell, depends on local SPM packages
├── App/                        # app target sources: PigeonApp.swift, app delegate, DI wiring
├── Packages/
│   ├── PigeonCore/             # shared types: Account, Message, Thread, Label, errors, IDs
│   ├── PigeonStorage/          # GRDB schema, migrations, repositories
│   ├── PigeonAuth/             # OAuth flow, Keychain wrapper, token refresh
│   ├── PigeonGmail/            # Gmail REST + History API client, MIME builders, fixtures
│   ├── PigeonSync/             # sync engine, polling loop, History-delta application
│   └── PigeonUI/               # SwiftUI views, view models, design tokens
├── Configuration/
│   ├── Pigeon.xcconfig         # build settings (deployment target, swift version, etc.)
│   ├── OAuthClient.xcconfig    # embedded GCP OAuth client ID — GITIGNORED
│   └── OAuthClient.xcconfig.example  # template, committed
├── Tests/                      # cross-package integration tests
└── docs/                       # existing
```

**Module dependency rules** (enforced by SPM package manifests):

- `PigeonCore` depends on nothing — pure types and repository **protocols** (e.g. `MessageRepository`, `ThreadRepository`, `AccountRepository`, `LabelRepository`). The protocols live here, not in `PigeonStorage`, so UI can talk to them without pulling GRDB.
- `PigeonStorage` depends on `PigeonCore` only. Implements the repository protocols using GRDB.
- `PigeonAuth`, `PigeonGmail` depend on `PigeonCore` only.
- `PigeonSync` depends on `PigeonCore` + `PigeonStorage` + `PigeonAuth` + `PigeonGmail`.
- `PigeonUI` depends on `PigeonCore` + `PigeonSync` (the latter for sync-status types and triggering actions). Views consume data through `PigeonCore` repository protocols.
- The app target depends on `PigeonUI` and performs all dependency-injection wiring: constructs the concrete `PigeonStorage` repositories, the concrete `SyncManager`, etc., and injects them into view models.

This forces a one-way dependency graph. A view cannot import GRDB directly.

## 5. Data model

GRDB / SQLite schema. All tables account-scoped; cascade deletes on account removal.

```sql
CREATE TABLE accounts (
  id                       TEXT PRIMARY KEY,        -- UUID
  email                    TEXT NOT NULL UNIQUE,
  display_name             TEXT,
  provider                 TEXT NOT NULL,           -- "gmail" in MVP
  history_id               TEXT,                    -- Gmail historyId for incremental sync
  last_full_sync_at        INTEGER,                 -- Unix epoch seconds, nullable
  created_at               INTEGER NOT NULL
);

CREATE TABLE labels (
  id                       TEXT PRIMARY KEY,        -- "<account_id>:<gmail_label_id>"
  account_id               TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  gmail_label_id           TEXT NOT NULL,           -- e.g. "INBOX", "STARRED", "Label_123"
  name                     TEXT NOT NULL,
  type                     TEXT NOT NULL,           -- "system" | "user"
  UNIQUE (account_id, gmail_label_id)
);

CREATE TABLE threads (
  id                       TEXT PRIMARY KEY,        -- "<account_id>:<gmail_thread_id>"
  account_id               TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  gmail_thread_id          TEXT NOT NULL,
  subject                  TEXT,
  snippet                  TEXT,
  last_message_at          INTEGER NOT NULL,
  message_count            INTEGER NOT NULL,
  is_unread                INTEGER NOT NULL DEFAULT 0,
  UNIQUE (account_id, gmail_thread_id)
);
CREATE INDEX idx_threads_account_last_msg ON threads(account_id, last_message_at DESC);

CREATE TABLE messages (
  id                       TEXT PRIMARY KEY,        -- "<account_id>:<gmail_message_id>"
  account_id               TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  thread_id                TEXT NOT NULL REFERENCES threads(id) ON DELETE CASCADE,
  gmail_message_id         TEXT NOT NULL,
  from_address             TEXT,
  from_name                TEXT,
  to_addresses             TEXT,                    -- JSON array
  cc_addresses             TEXT,                    -- JSON array
  subject                  TEXT,
  snippet                  TEXT,
  body_text                TEXT,
  body_html                TEXT,
  received_at              INTEGER NOT NULL,
  is_read                  INTEGER NOT NULL DEFAULT 0,
  is_starred               INTEGER NOT NULL DEFAULT 0,
  raw_size                 INTEGER,
  UNIQUE (account_id, gmail_message_id)
);
CREATE INDEX idx_messages_thread ON messages(thread_id, received_at);

CREATE TABLE message_labels (
  message_id               TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
  label_id                 TEXT NOT NULL REFERENCES labels(id) ON DELETE CASCADE,
  PRIMARY KEY (message_id, label_id)
);
CREATE INDEX idx_message_labels_label ON message_labels(label_id);

CREATE TABLE attachments (
  id                       TEXT PRIMARY KEY,        -- "<message_id>:<gmail_attachment_id>"
  message_id               TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
  gmail_attachment_id      TEXT NOT NULL,
  filename                 TEXT,
  mime_type                TEXT,
  size_bytes               INTEGER,
  local_path               TEXT
);

CREATE TABLE sync_state (
  account_id               TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  last_history_id          TEXT,
  last_sync_at             INTEGER,
  last_sync_status         TEXT,                    -- "success" | "error" | "in_progress"
  last_sync_error          TEXT
);
```

**Booleans** are stored as `INTEGER` (SQLite has no boolean type).

**Tokens are NOT in this DB.** Refresh tokens live in Keychain (`com.verswyvel.pigeon.oauth`, account = email). Access tokens are in memory only and lost on app restart (a refresh always runs before the first request).

**Schema migrations**: every change ships with both a forward migration and a unit test that exercises it against a previous-version DB. `PigeonStorage` exposes `Database.migrator` with named migrations.

## 6. Authentication (`PigeonAuth`)

Standard OAuth 2.0 for desktop applications with PKCE.

**Add-account flow:**

1. UI calls `PigeonAuth.startAddAccountFlow()`.
2. `PigeonAuth` generates a `code_verifier`, derives a `code_challenge` (SHA-256, base64url), and a random `state`.
3. Builds the authorize URL with:
   - Embedded client ID from `OAuthClient.xcconfig`.
   - `redirect_uri = com.verswyvel.pigeon:/oauth-callback`.
   - `scope = https://www.googleapis.com/auth/gmail.readonly https://www.googleapis.com/auth/gmail.modify https://www.googleapis.com/auth/gmail.send`.
   - `response_type=code`, `code_challenge`, `code_challenge_method=S256`, `state`, `access_type=offline`, `prompt=consent`.
4. Opens the URL with `ASWebAuthenticationSession`, callback scheme `com.verswyvel.pigeon`.
5. Google redirects back; `PigeonAuth` verifies `state`.
6. Exchanges `code` + `code_verifier` for access + refresh tokens.
7. Stores refresh token in Keychain (`Service: com.verswyvel.pigeon.oauth`, `Account: <email>`). Access token stays in memory.
8. Fetches profile via Gmail's `users.getProfile` endpoint, which returns `emailAddress` and `historyId`. (This avoids needing the OAuth2 `userinfo` endpoint and its extra `email`/`profile` scopes — Gmail scopes alone suffice.) `display_name` is left null and can be filled later from message headers if needed.
9. Inserts `accounts` row with `email = emailAddress` and `history_id = historyId`, hands off to `SyncManager` to kick off initial sync.

**Token refresh:**

- Any 401 from Gmail → `PigeonAuth.refresh(account:)` → retry the original request once.
- Two consecutive 401s after refresh → mark account `last_sync_status = "error"` with message "Re-authentication required". UI shows a red badge on the account row. Clicking opens re-auth flow.

**Custom URL scheme**: registered in `Info.plist` with `CFBundleURLSchemes = [com.verswyvel.pigeon]`. The app delegate routes incoming `com.verswyvel.pigeon:/oauth-callback?...` URLs to `PigeonAuth`.

## 7. Gmail API client (`PigeonGmail`)

Thin REST client over `URLSession`. Async/await only. No third-party HTTP libraries.

**Endpoints used in MVP:**

| Operation | Endpoint | Purpose |
|---|---|---|
| List labels | `GET users/{userId}/labels` | Initial sync, sidebar |
| List messages | `GET users/{userId}/messages?q=...` | Initial inbox fetch |
| Get message | `GET users/{userId}/messages/{id}?format=full` | Message bodies + headers |
| Batch get | Multipart batch endpoint | Reduce round-trips |
| List history | `GET users/{userId}/history?startHistoryId=...` | Incremental sync |
| Modify message | `POST users/{userId}/messages/{id}/modify` | Mark read/unread |
| Send message | `POST users/{userId}/messages/send` | Reply |
| Get profile | `GET users/{userId}/profile` | Capture initial `historyId` |
| Get attachment | `GET users/{userId}/messages/{messageId}/attachments/{id}` | Attachment download |

`userId` is always `me` (the authenticated account).

**MIME building for replies**: a dedicated `MIMEBuilder` produces an RFC 5322 message with:
- `From: <account.email>`
- `To: <original sender or per user>`
- `Cc: <per user>`
- `Subject: Re: <original subject if not already prefixed>`
- `In-Reply-To: <original Message-ID>`
- `References: <original References, appended with original Message-ID>`
- `Content-Type: text/plain; charset=utf-8`
- Body: user's reply text, followed by a blank line, followed by quoted original (`> ` prefixed line by line).

Base64url-encoded, posted to `users.messages.send` as `{ "raw": "..." }`. The API returns the newly created message; `PigeonSync` upserts it locally.

**Fixtures**: every parser test loads a real Gmail JSON response saved to `Tests/Fixtures/Gmail/` (synthetic addresses only). Live API tests gated by `PIGEON_RUN_LIVE_TESTS=1`.

## 8. Sync engine (`PigeonSync`)

`SyncManager` owns one `AccountSyncCoordinator` per account. Each coordinator runs an independent polling loop while the app is in the foreground.

**Initial sync** (after OAuth, or when `last_history_id` is null):

1. `users.labels.list` → upsert labels.
2. `users.messages.list?q=in:inbox` paginated (page size 100) → collect message IDs.
3. Batch `users.messages.get` (50 IDs per batch) for metadata + body.
4. Upsert threads, messages, message_labels, attachments (metadata only — no blob fetch).
5. `users.getProfile` to capture current `historyId` → store in `sync_state`.
6. Mark sync complete.

**Incremental sync** (every 60s in foreground, or on ⌘R):

1. `users.history.list?startHistoryId=<last_history_id>`.
2. For each `History` record:
   - `messagesAdded`: fetch each message, insert.
   - `messagesDeleted`: delete locally.
   - `labelsAdded`: insert into `message_labels` (and ensure label row exists).
   - `labelsRemoved`: delete from `message_labels`.
3. Update `last_history_id` from the response.
4. Update `last_sync_at`.

**`historyId` expired** (Gmail returns 404): fall back to a full inbox resync (back to step 1 of initial sync).

**Background**: NOT in MVP. App active → loop runs. App inactive → loop pauses. Resume on activate.

**Sending a reply**:

1. `MIMEBuilder` constructs the raw message.
2. POST to `users.messages.send`.
3. On success: upsert the returned message into local store; thread `message_count` and `last_message_at` updated.
4. On error: surface via `UserFacingError` to the composer view; composer stays open with the draft.

**Mark as read** (when a thread is opened):

1. Find all unread messages in the thread.
2. POST `users.messages.modify` with `removeLabelIds: ["UNREAD"]` for each.
3. Update local `messages.is_read = 1` and `threads.is_unread = 0`.
4. On error: surface but don't block the read view (user can still see the message).

**Conflict policy**: Gmail is the source of truth. All local mutations round-trip through Gmail before persisting locally. No optimistic UI in MVP.

## 9. UI architecture (`PigeonUI`)

Three-column `NavigationSplitView`:

```
┌──────────────┬─────────────────────┬───────────────────────────┐
│ Sidebar      │ Thread list         │ Thread reading pane       │
│              │                     │                           │
│ Accounts ▼   │ ── INBOX (3) ───────│ Subject                   │
│  ▾ Account A │ ┌──────────────┐    │ From, date                │
│    INBOX (3) │ │ Sender       │    │ ─────────────────────────│
│    STARRED   │ │ Subject      │    │ [HTML message body]       │
│    SENT      │ │ snippet…     │    │ ─────────────────────────│
│  ▾ Account B │ ├──────────────┤    │ [Attachments: file.pdf]   │
│    INBOX     │ │ …            │    │                           │
│              │ └──────────────┘    │ [Reply ⌘R]                │
│ + Add Account│                     │                           │
└──────────────┴─────────────────────┴───────────────────────────┘
```

**Views:**

- `PigeonApp` (in App target) — app entry, dependency container, scene definitions.
- `ContentView` — `NavigationSplitView` root, owns `AppViewModel`.
- `AccountSidebar` — accounts + per-account collapsible label tree; "+ Add Account" button at bottom.
- `ThreadList` — list of threads in selected `(accountId, labelId)`, sorted `last_message_at DESC`.
- `ThreadDetailView` — message stack for selected thread; oldest at top, newest at bottom; collapsible per message.
- `MessageView` — header (from, to, cc, date) + HTML body in `WKWebView` (JS off, remote subresources blocked by `WKContentRuleList`). Per-message "Load remote images" toggle.
- `AttachmentList` — under each `MessageView`; click → download to `~/Downloads/`.
- `ReplyComposerSheet` — sheet over the detail pane; To/Cc/Subject prefilled; plain-text body; Send/Cancel.
- `AccountAddSheet` — modal that wraps `ASWebAuthenticationSession`; surfaces errors inline.
- `SettingsScene` — preferences: notification mute toggle, default-load-images toggle, accounts list with Remove.

**View models** — all `@Observable`, Swift 6 strict concurrency:

| View model | State | Methods |
|---|---|---|
| `AppViewModel` | `selectedAccountId`, `selectedLabelId`, `selectedThreadId` | selection setters |
| `AccountSidebarViewModel` | accounts list, label trees per account | `addAccount()`, `removeAccount(id:)` |
| `ThreadListViewModel` | threads for the current selection | observes `(accountId, labelId)` and emits a list |
| `ThreadDetailViewModel` | messages for current thread | `markAsRead()` on appear |
| `ReplyComposerViewModel` | to/cc/subject/body fields, send status | `send()` |
| `AccountAddViewModel` | OAuth state, error message | `start()`, `cancel()` |

**Storage access from UI**: views and view models talk to `MessageRepository` / `ThreadRepository` / `AccountRepository` / `LabelRepository` protocols defined in `PigeonCore`. Concrete implementations live in `PigeonStorage` and use GRDB; live queries use `ValueObservation` wrapped as `AsyncSequence`. **No view imports GRDB directly.**

**New-mail notifications**:

- `SyncManager` posts an internal `.newMessagesArrived(accountId, count, messageIds)` after every incremental sync that found new messages.
- A `NewMailNotifier` in the App target subscribes and triggers `UNUserNotificationCenter` banners.
- Suppress banners for messages added to a thread the user has currently open.
- Mute toggle in Settings persists to `UserDefaults`.

**Custom URL scheme handling**: app delegate routes `com.verswyvel.pigeon:/oauth-callback?...` to `PigeonAuth`.

## 10. Error handling and logging

**Error taxonomy** (per-package):

- `PigeonStorage.StorageError`: schema, query, migration failures.
- `PigeonAuth.AuthError`: PKCE, code exchange, refresh failure, missing scope, user cancelled.
- `PigeonGmail.GmailError`: HTTP failure with status + body, parse failure, rate limit hit.
- `PigeonSync.SyncError`: wraps the above with context (which account, which operation).
- `PigeonCore.UserFacingError`: `{ title, message, action? }` — UI never sees raw lower-layer errors.

**Surfacing policy:**

- **Auth errors** (after refresh failure) → account row badged red in sidebar; clicking opens re-auth.
- **Network/sync errors** → retry with exponential backoff (3 attempts: 1s, 3s, 9s). After exhaustion, show a non-modal banner at the top of the affected view with a Retry button.
- **Send errors** → composer sheet stays open; banner inside the sheet with Retry.
- **Storage errors** → these should be programmer errors in practice. Log loudly. Surface a generic "Something went wrong" sheet with the option to copy the log to clipboard.

**Logging:**

- `os.Logger(subsystem: "com.verswyvel.pigeon", category: "<package>")`.
- Never log: access tokens, refresh tokens, email bodies, full email addresses (mask as `j***@example.com`), Keychain values.
- Sync events log at `.debug`. Errors at `.error`. Auth state transitions at `.info`.

## 11. Testing strategy

Per the agent workflow spec's mixed test policy:

- **PigeonCore** — type tests, equality, codable round-trips, repository-protocol contract definitions.
- **PigeonStorage** — in-memory SQLite per test, all repositories, schema migrations forward and (where applicable) backward. `ValueObservation` emits on writes.
- **PigeonAuth** — fake URL session + fake Keychain. PKCE generation, code exchange, refresh, error paths, custom URL scheme parsing.
- **PigeonGmail** — recorded JSON fixtures under `Tests/Fixtures/Gmail/`. Covers list, get, batch, history, send, MIME building. Live tests gated by `PIGEON_RUN_LIVE_TESTS=1`, never run by default.
- **PigeonSync** — fakes of Auth + Gmail + Storage. Covers initial sync, incremental delta application, `historyId` expiry → full resync, label add/remove, 401 retry, error surface, threading reconstruction.
- **PigeonUI** — view models via **strict TDD** (per workflow spec). Views via **snapshot tests** (test-after). Critical flows (account-add, send-reply) via `XCUITest`.

**Test gates:** none in MVP beyond manual `swift test` per package + `xcodebuild test` for the app shell.

## 12. Build configuration

- `Pigeon.xcconfig` carries: deployment target (`MACOSX_DEPLOYMENT_TARGET = 15.0`), Swift language version (`SWIFT_VERSION = 6.0`), strict concurrency (`SWIFT_STRICT_CONCURRENCY = complete`), build flags.
- `OAuthClient.xcconfig` carries: `OAUTH_CLIENT_ID = <user's GCP client ID>` — **gitignored**.
- `OAuthClient.xcconfig.example` is committed with `OAUTH_CLIENT_ID = REPLACE_ME` and a comment explaining where to get a client ID.
- `.gitignore` must be extended to exclude `Configuration/OAuthClient.xcconfig` (the current `.gitignore` does not list it yet — add this in the plan).

## 13. Deliverables

When the implementation plan for this spec is executed, the following must exist and be committed:

1. `Pigeon.xcodeproj` with an app target named `Pigeon` and unit-test target wiring per package.
2. `App/` with `PigeonApp.swift`, app delegate, dependency container, scene definitions, custom URL scheme routing.
3. Six SPM packages under `Packages/` (`PigeonCore`, `PigeonStorage`, `PigeonAuth`, `PigeonGmail`, `PigeonSync`, `PigeonUI`), each with its own `Package.swift`, sources, and `Tests` directory.
4. `Configuration/Pigeon.xcconfig` and `Configuration/OAuthClient.xcconfig.example`.
5. Recorded Gmail fixtures under `Tests/Fixtures/Gmail/`.
6. Updated `.gitignore` to exclude `OAuthClient.xcconfig`.
7. A short `README.md` explaining how to set up a GCP project, copy the example xcconfig, and run the app.
8. Documentation per feature area written by the `ui-ux-designer` (account-add wizard, three-pane layout, reply composer) — these may be authored as part of the plan or in follow-up specs.

The app must be runnable end-to-end at the conclusion of the plan: add a Gmail account, see the inbox sync, click a thread, read messages, send a reply.

## 14. Deferred (revisit in later specs)

- Compose from scratch + drafts persistence
- Outlook / MS Graph provider (`PigeonOutlook` package)
- IMAP / SMTP fallback (`PigeonIMAP` package)
- Search UI with FTS5 over `messages`
- Label management (create / rename / archive flows)
- Gmail Push (Watch + Pub/Sub pull subscription)
- Background sync via launch agent or `NSBackgroundActivityScheduler`
- Inline image rendering and attachment QuickLook preview
- HTML composer + signature handling
- Distribution: Developer ID signing, notarization, auto-update (e.g. Sparkle)
- iOS / iPadOS sibling app
- CI on GitHub Actions
