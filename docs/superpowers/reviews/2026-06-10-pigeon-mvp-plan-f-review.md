# Review — pigeon-mvp-plan-f — 2026-06-10

**Diff range:** `f0982b3..HEAD` (21 commits)
**Files reviewed:** 32 (incl. 6 view models, 7 SwiftUI views, 6 test files, DI container, app shell, entitlements, xcodeproj, package manifest)
**Verdict:** REQUEST-CHANGES

## Findings

### [BLOCKING] Add-account flow never inserts the `Account` row, so sync never starts for new accounts (confidence: 95)

**File:** `Pigeon/Pigeon/PigeonApp.swift:82-92` (also affects `Pigeon/Pigeon/PigeonApp.swift:115-123`)

`AuthCoordinator.addAccount()` is documented to leave Account-row creation to the caller (`Packages/PigeonAuth/Sources/PigeonAuth/AuthCoordinator.swift:36-38`: "the caller (UI/sync) is responsible for creating the `Account` row in the database"). The `onAccountAdded` closure assumes the row already exists — it calls `container.accounts.all()` and `first(where: { $0.email == email })`, and `guard ... else { return }` silently exits if not found. A `grep -rn "accounts\.insert"` across `Pigeon/Pigeon/**` and `Packages/Pigeon{Auth,Sync,Gmail,Storage,UI}/Sources` confirms **no production code path ever inserts an Account row**. Only test fixtures do.

User-visible effect: the OAuth sheet completes successfully, the access token is cached in `AuthCoordinator`, the refresh token is persisted to Keychain — but the `accounts` table stays empty. `onAccountAdded` falls into the `guard ... else { return }` branch and never calls `registerAccount`, `runInitialIfNeeded`, or `startAll`. The sidebar shows nothing. The next app launch finds no accounts in `ensureContainer()`, so still no sync. The user has no way to make Pigeon work without quitting and editing the SQLite file by hand.

Worse: `AuthCoordinator.addAccount` returns the `historyId` precisely so the caller can persist it as the seed for `IncrementalSync`. That value is currently dropped on the floor (`AccountAddResult` carries it through to `AccountAddViewModel`, but `onAccountAdded` only uses `email`).

**Recommendation:** In `onAccountAdded`, before `registerAccount`, insert the Account row. Roughly:

```swift
onAccountAdded: { email in
    Task {
        // Need the historyId from the auth flow — currently lost.
        // Either: thread it through AccountAddResult -> a new closure parameter,
        // or call profileClient again here. Easiest: pass it through.
        let accountId = AccountID(UUID().uuidString)  // or derived from email
        try await container.accounts.insert(Account(
            id: accountId, email: email, displayName: nil,
            provider: .gmail, historyId: historyId,
            lastFullSyncAt: nil, createdAt: Date()
        ))
        await container.syncManager.registerAccount(accountId: accountId, email: email)
        try await container.syncManager.runInitialIfNeeded(accountId: accountId)
        await container.syncManager.startAll()
    }
}
```

This also requires extending `PigeonRootView.onAccountAdded` and `AccountAddSheet.onComplete` to carry the `historyId` (currently only `String` email). The cleanest fix: change `onAccountAdded`'s signature from `(String) async -> Void` to `(AccountAddResult) async -> Void`, and have `AccountAddSheet.onComplete` pass the whole result.

---

### [BLOCKING] `runInitialIfNeeded` failure inside `Task { }` is propagated as `throws` but swallowed (confidence: 80)

**File:** `Pigeon/Pigeon/PigeonApp.swift:85-91`

The fix above makes Account-row insertion succeed, but `try await container.syncManager.runInitialIfNeeded(accountId: account.id)` on line 89 can still throw (auth, network, partial sync). It sits inside an unstructured `Task { }` whose error escape route is "stored in `Task.result`, never awaited" — effectively swallowed. The user sees no indication that initial sync failed; the UI sits empty forever and they have to relaunch.

The mirror block in `ensureContainer()` at lines 116-123 uses `try?` explicitly. Same silent-failure problem.

**Recommendation:** Either log + surface to `startupError` / a new "syncError" `@State`, or use `do { try await ... } catch { startupError = "Initial sync failed: \(error)" }`. At minimum log to `os.Logger` so the failure is recoverable from Console.app.

---

### [BLOCKING] `.sheet(item:)` binding generates a new UUID on every body re-eval, risking dismiss-and-re-present loops (confidence: 75)

**File:** `Packages/PigeonUI/Sources/PigeonUI/PigeonRootView.swift:55-77, 88-96`

`AccountAddPresentation` and `ReplyComposerPresentation` use `let id = UUID()`, and the inline `Binding<...?>` calls `.map(...Presentation.init)` on every read of the binding. SwiftUI's `.sheet(item:)` diffs by `Identifiable.id`; each time SwiftUI re-evaluates the body and re-evaluates the get-closure, a fresh UUID is produced. This is a well-known SwiftUI footgun: the sheet can dismiss and re-present itself on unrelated state changes (e.g., when `appVM.selectedThreadId` updates, which it will do continuously during normal use).

In practice this manifests as a sheet that flickers, loses keyboard focus, or — worst case — closes itself mid-OAuth and aborts the `ASWebAuthenticationSession`. Either the OAuth flow or the reply composer can be silently destroyed by an unrelated selection change.

**Recommendation:** Either (a) make the presentation `id` derived from the view-model identity (e.g. `let id = ObjectIdentifier(viewModel)`), or (b) drop the wrapper struct entirely and use `.sheet(isPresented: Binding<Bool>...)` with separate Bool state plus an `if let vm = addAccountVM { AccountAddSheet(vm) }` inside. The wrapper struct adds nothing once `id` is stable.

---

### [ADVISORY] `HTMLBodyView` baseURL=nil only blocks *relative* URLs, not absolute remote images (confidence: 90)

**File:** `Packages/PigeonUI/Sources/PigeonUI/Views/HTMLBodyView.swift:37-39`

The comment claims `nil baseURL prevents remote image loads`. This is incorrect: `baseURL: nil` only prevents the resolution of *relative* URLs in the HTML. Any `<img src="https://tracker.example.com/pixel.gif">` (which is exactly what marketing email tracking pixels look like) will still load and leak the recipient's IP + read-status to the sender. The accepted deviation note acknowledges no `WKContentRuleList` is in place, but the in-code comment misrepresents what nil-baseURL actually does.

**Recommendation:** Two parts. (1) Correct the comment to "baseURL: nil prevents relative URLs from resolving; absolute remote subresources still load and remain a privacy hazard. Remote-image gating via WKContentRuleList is deferred to a polish task." (2) For the actual gate before this ships to a real user, add a `WKContentRuleList` blocking `^https?://` for `image-document` and `raw` resource types. Three-line fix; can sit behind a UserDefaults toggle later.

---

### [ADVISORY] Keyboard navigation in `AccountSidebar` leaves `selectedAccountId` stale across accounts (confidence: 80)

**File:** `Packages/PigeonUI/Sources/PigeonUI/Views/AccountSidebar.swift:10-22`

`List(selection: $appViewModel.selectedLabelId)` is the source of truth for label clicks via mouse OR keyboard. The `.onTapGesture` on each row calls `selectAccount(account.id)` to sync `selectedAccountId`, but that gesture only fires on mouse taps — arrow-key navigation in the List skips it entirely. So a user pressing ↓/↑ to move across labels (a basic accessibility expectation) can land on a label belonging to a different account while `selectedAccountId` still points at the previous one. `reloadThreads()` in `ContentView.swift:55-61` then queries `(staleAccount, freshLabel)` and the list silently goes empty.

**Recommendation:** Add `.onChange(of: appViewModel.selectedLabelId) { _, newId in if let newId, let acc = viewModel.accountId(forLabel: newId) { appViewModel.selectedAccountId = acc } }`. Or derive `selectedAccountId` from `selectedLabelId` (e.g. compute it from the label-namespace prefix) and drop the explicit state. The composite-ID trick already in use (`acc-1:INBOX`) makes the second option trivial.

---

### [ADVISORY] `scenePhase` `.inactive` (window loses focus) thrashes the sync lifecycle (confidence: 80)

**File:** `Pigeon/Pigeon/PigeonApp.swift:129-139`

On macOS, `ScenePhase.inactive` fires whenever the Pigeon window loses key status — e.g. the user clicks into Safari to complete OAuth, or alt-tabs to read a referenced doc. The current handler treats `.inactive` identically to `.background`: it calls `stopAll()`, which cancels every coordinator's polling Task. When the user returns focus, `.active` fires and `startAll()` re-creates the polling loops from scratch.

Two consequences: (1) Every loss of focus aborts whatever incremental sync was in flight (the `Task.isCancelled` check in the poll loop will exit mid-iteration). (2) Adding an account is the worst case — the OAuth browser interaction by definition takes focus away, so polling for *all* other accounts stops during sign-in, then restarts. For two or three accounts this is fine; the polling cadence just gets disrupted.

**Recommendation:** Treat `.inactive` as still-active. Only `.background` should call `stopAll()`. On macOS, `.background` typically means the window has actually been closed/hidden, which is a meaningful "user is done with the app" signal; `.inactive` is just "another window has focus."

---

### [ADVISORY] `AttachmentList` formatter comment is wrong; `ByteCountFormatter.string` is not thread-safe (confidence: 70)

**File:** `Packages/PigeonUI/Sources/PigeonUI/Views/AttachmentList.swift:33-40`

`nonisolated(unsafe)` is correct in practice because SwiftUI Views run on `@MainActor`, so `byteCountFormatter.string(fromByteCount:)` is only ever called from one isolation domain. But the comment claims the formatter is "effectively immutable after initialisation" — that's wrong: `Formatter.string(from:)` mutates internal state on every call. The correct justification is "only called from the main actor (SwiftUI body)", not "immutable."

If a future engineer reads this comment and concludes it's safe to share the formatter to a background queue, they'll introduce a race. The fix is a one-line comment correction.

**Recommendation:** Replace the comment with `// Safe under nonisolated(unsafe) because all callers (SwiftUI View body) are MainActor-isolated; a single isolation domain means no concurrent mutation.` Or, simpler: move the formatter inside the View body's computed-property scope and let it be reconstructed (the cost is negligible for a few attachments per message).

---

## Accepted deviations (noted, not blocking)

The architect's dispatch flagged six known deviations; the diff confirms each. Logging for the record:

1. `NewMailNotifier` uses `.alert` instead of `.banner` — verified at `Pigeon/Pigeon/NewMailNotifier.swift:16`. Correct: `.banner` belongs to `UNNotificationPresentationOptions`, not `UNAuthorizationOptions`. `.alert` is the right token in the auth-options enum.
2. `nonisolated(unsafe) private var observer` in `NewMailNotifier.swift:10` — sound: the only write happens in `init` before the object is shared, and `deinit` runs after all references are gone.
3. The `_ = threadId` dead code in `PigeonApp.swift:63-64` — present as expected, intentional MVP placeholder.
4. `OAUTH_CLIENT_ID` defaults to `"REPLACE_ME"` at `DependencyContainer.swift:40` — fine for the unconfigured-clone case; will throw `redirect_mismatch` at Google rather than crash the app, which is the desired soft-fail.
5. `HTMLBodyView` uses `baseURL: nil` with no `WKContentRuleList` — confirmed, but see the BLOCKING-adjacent advisory above about the misleading comment.
6. Reply MIME uses `<\(messageId)@gmail>` Message-ID — confirmed at `PigeonRootView.swift:48-49`. Acceptable best-effort.

## Verification

- `swift test --package-path Packages/PigeonUI` → 20 tests, 0 failures (re-run during review).
- The architect-supplied verification (`xcodebuild ... build` → `BUILD SUCCEEDED`, all 6 packages clean, working tree clean) is consistent with what I see locally.
- `git diff f0982b3..HEAD -- Pigeon/Pigeon.xcodeproj/project.pbxproj` shows only entitlement-related changes (`CODE_SIGN_ENTITLEMENTS`, `ENABLE_OUTGOING_NETWORK_CONNECTIONS`, the `ENABLE_RESOURCE_ACCESS_*` defaults, and harmless label corrections on the four `XCLocalSwiftPackageReference` entries). Nothing snuck in.
- `Pigeon/Pigeon/Pigeon.entitlements` is well-formed, minimal, correct: app-sandbox + network.client + keychain-access-groups with the team-ID-prefixed bundle identifier. Bundle id matches `PRODUCT_BUNDLE_IDENTIFIER = com.verswyvel.Pigeon` in the pbxproj.

## Praise

- **DI container is dead-simple and right-sized** — `DependencyContainer.swift` is 79 lines that construct exactly the object graph you need, in clearly numbered phases (Storage → Auth → Gmail → Sync). No DI framework, no service-locator pattern, no over-abstraction. The `@MainActor` annotation correctly matches who owns it (PigeonApp).
- **View-model TDD discipline is exemplary** — all six view models have failing-test-first commits in the git history (visible in commit-by-commit log), every test runs deterministically against an in-memory `Database`, and the `UITestStorage` helper makes seeding readable. The `BoolBox`/`DraftBox`/`Box` `@unchecked Sendable` workarounds are awkward but correct: the boxes are only mutated under `MainActor.run`, so there's no actual race.
- **`@Sendable` boundary discipline** — every async closure injected into a view model (`markAsRead`, `send`, `addAccount`) carries `@escaping @Sendable`, and every captured `let container = container` shadows the actor-aware reference safely. This is the right Swift-6 hygiene for a SwiftUI-on-MainActor + actor-backed-services topology.
- **Entitlements + xcodeproj diff is minimal** — exactly the two settings the plan called for (`CODE_SIGN_ENTITLEMENTS`, `ENABLE_OUTGOING_NETWORK_CONNECTIONS = YES`) plus the auto-generated `ENABLE_RESOURCE_ACCESS_*` denies. No sneaky build-setting flips, no accidental sandbox loosening.
- **App-shell error-handling defaults to "show the user something" instead of crashing** — `init() {}` deferring container creation to `onAppear`, then surfacing `startupError` in a fallback view, is the right pattern for an MVP. The next iteration just needs the same treatment for post-startup sync failures (covered in finding #2 above).

---

## Summary

**Verdict:** REQUEST-CHANGES
**Blocking findings:** 3
**Advisory findings:** 4
**Most important blocker:** The app never inserts the `Account` row after a successful OAuth flow — `onAccountAdded` then silently `return`s because `accounts.all()` is empty, so sync never starts and the user-facing demo loop ("add account → see inbox") is broken end-to-end. Plan F is not runnable as a Gmail client until this is fixed.
