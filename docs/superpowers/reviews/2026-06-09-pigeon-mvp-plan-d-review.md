# Review — Pigeon MVP Plan D (PigeonGmail: Gmail REST API surface) — 2026-06-09

**Diff range:** `0c3e1ec..HEAD` (13 execution commits `4a3b896` → `30ebb82`)
**Files reviewed:** 12 implementation files (`GmailError.swift`, `GmailHTTPClient.swift`, `GmailClient.swift`, `MIMEBuilder.swift`, `DTOs/GmailLabelDTO.swift`, `DTOs/GmailMessageDTO.swift`, `DTOs/GmailMessageListDTO.swift`, `DTOs/GmailHistoryDTO.swift`, `Payload/PayloadParser.swift`, `Endpoints/LabelsEndpoint.swift`, `Endpoints/MessagesListEndpoint.swift`, `Endpoints/MessagesGetEndpoint.swift`, `Endpoints/MessagesModifyEndpoint.swift`, `Endpoints/MessagesSendEndpoint.swift`, `Endpoints/HistoryListEndpoint.swift`, `Endpoints/AttachmentsGetEndpoint.swift`) + 1 test helper (`FakeGmailHTTPClient.swift`) + 10 test files + `PigeonGmail/Package.swift` + cross-reference into `PigeonCore/Mail.swift` and `PigeonCore/Errors.swift` for protocol contracts.
**Verdict:** APPROVE-WITH-NOTES

Plan D delivers a clean, narrowly-scoped Gmail REST client into `PigeonGmail`. Every endpoint required by spec §7 for MVP is present (labels.list, messages.list/get/modify/send, history.list, attachments.get; profile fetch correctly omitted because PigeonAuth.GmailProfileClient owns it). The `GmailHTTPDispatch` helper centralises 401 → `.unauthorized`, 429 → `.rateLimited`, 2xx → return, default → `.httpError` mapping so every endpoint shares one truth source. `HistoryListEndpoint` special-cases 404 → `.historyExpired` *before* the dispatch helper runs, giving PigeonSync (Plan E) a clean signal to fall back to a full resync per spec §8. `PayloadParser` correctly walks recursive multipart trees (`multipart/alternative`, `multipart/mixed`, nested combinations), uses first-match-wins for text/html bodies, and uses presence of either `filename` or `body.attachmentId` to identify attachment parts. `MessagesGetEndpoint` correctly composes the typed IDs (`accountId:gmailId`), derives `isRead = !labelSet.contains("UNREAD")` and `isStarred = labelSet.contains("STARRED")`, and converts internalDate ms-string → `Date` via the standard `TimeInterval(ms) / 1000`. `MIMEBuilder` produces `\r\n`-terminated RFC 5322 plain-text replies and the base64url encoder strips `=` padding and swaps `+` → `-`, `/` → `_` as required by `users.messages.send`. The dep graph is exactly what the spec prescribes: `PigeonGmail` depends ONLY on `PigeonCore` (verified in `Packages/PigeonGmail/Package.swift:12-16`), with access tokens passed in via every method's `accessToken:` parameter — no `PigeonAuth` import anywhere in `Sources/`.

All 12 source files are `Sendable` (every endpoint is a `public struct ... : Sendable`, `GmailClient` and `URLSessionGmailHTTPClient` are `Sendable`). The test fake is `@unchecked Sendable` with `NSLock.withLock`-guarded mutable state. 53 tests across 10 test files; every test routes through `FakeGmailHTTPClient` with inline JSON fixtures, and no test touches a real socket. Each endpoint is covered by at least a happy-path test, a 401 test, and one additional error case (404 for history-list, parse-failure for get/attachments, omit-empty-array for modify, omit-threadId for send). DTOs are correctly `internal` (never leak the wire shape), and `PayloadParser` / `ParsedMessage` are `internal` by design (intentional and documented — `GmailMessageDTO.Payload` is internal so the parser can't be public; same-module callers only).

No BLOCKING findings. Four ADVISORY notes follow: a structural concern about `MessagesSendEndpoint` discarding the full `Message` returned by `users.messages.send` (forcing Plan E to do a follow-up `messages.get`), the complete absence of `os.Logger` calls (spec §10 logging policy not yet implemented — same finding as Plan C), a soft mismatch between `GmailError.unauthorized.userFacing.recoveryAction = .retry` and the spec §10 "auth errors badge red in sidebar; clicking opens re-auth" surfacing policy, and a small parse-vs-attachment edge case in `PayloadParser` where a text/plain part that also has an `attachmentId` (inline part) would be classified as attachment and skip body extraction.

## Findings

### [ADVISORY] `MessagesSendEndpoint.SendResult` discards the full message body Gmail returned (confidence: 85)

**File:** `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesSendEndpoint.swift:10-14,33-40`

```swift
public struct SendResult: Equatable, Sendable {
    public let id: String
    public let threadId: String
    public let labelIds: [String]
}
// ...
struct ResponseDTO: Decodable {
    let id: String
    let threadId: String
    let labelIds: [String]?
}
let parsed = try JSONDecoder().decode(ResponseDTO.self, from: data)
return SendResult(id: parsed.id, threadId: parsed.threadId, labelIds: parsed.labelIds ?? [])
```

Gmail's `users.messages.send` returns the **full** `Message` resource (the same shape as `messages.get` would return for that ID — `id`, `threadId`, `labelIds`, `snippet`, `historyId`, `internalDate`, `sizeEstimate`, `payload`). The current `ResponseDTO` only pulls out three top-level scalars and throws everything else away.

Spec §8 sending flow step 3 is explicit: "On success: **upsert the returned message** into local store; thread `message_count` and `last_message_at` updated." With the current `SendResult` shape, PigeonSync (Plan E) cannot upsert from the send response — it will have to immediately call `MessagesGetEndpoint.get(...)` against the just-returned `id` to actually obtain the parsed `Message` and `[Attachment]`. That's a wasted round-trip + extra latency on every send, and it widens the window in which a fast incremental sync could observe the new sent message before the local upsert lands.

The cheap fix is to decode the full response with `GmailMessageDTO` (already exists) and run it through `MessagesGetEndpoint`'s mapping pipeline (extract `PayloadParser.parse` + the `Message`/`Attachment` construction into a small `internal func makeMessage(from dto: GmailMessageDTO, accountId: AccountID) throws -> (Message, [Attachment])` helper inside `PigeonGmail` and reuse it from both endpoints). Then `SendResult` becomes `(message: Message, attachments: [Attachment])` and Plan E can upsert in one trip.

**Recommendation:** Extract the DTO → domain mapping currently inlined in `MessagesGetEndpoint.get` (lines 28-77) into an internal helper (e.g. `MessageMapper.map(dto:accountId:)`). Have both `MessagesGetEndpoint` and `MessagesSendEndpoint` call it. Update `SendResult` to expose `message: Message` and `attachments: [Attachment]`. The change is local, the test surface grows by one happy-path test on the send endpoint that asserts the parsed `Message`, and Plan E no longer needs a redundant `get` after every `send`.

---

### [ADVISORY] No `os.Logger` calls anywhere in `PigeonGmail` — spec §10 logging policy not yet implemented (confidence: 85)

**File:** `Packages/PigeonGmail/Sources/PigeonGmail/` (entire module — verified by `grep -r "Logger\|import os"` returning zero matches)

Spec §10 is explicit: "`os.Logger(subsystem: \"com.verswyvel.pigeon\", category: \"<package>\")`. Sync events log at `.debug`. Errors at `.error`. Auth state transitions at `.info`. Never log: access tokens, refresh tokens, email bodies, full email addresses (mask as `j***@example.com`)." Plan D's source tree contains zero `import os`, zero `Logger`, and zero log calls. The result is that every interesting Gmail interaction is invisible in Console.app and from a captured `os_log` archive:

- `GmailHTTPDispatch.throwIfNotOK` doesn't log the HTTP status before throwing — once Plan E is running, a 401 → refresh → retry loop will be invisible.
- `HistoryListEndpoint` doesn't log the 404 → `historyExpired` transition, which is one of the most important diagnostic signals in incremental sync (it means a user was offline long enough that incremental sync gave up).
- `MessagesSendEndpoint` doesn't log the send attempt at all — when a send fails in the field, there's no breadcrumb.
- `PayloadParser`'s base64url decode failures (which throw `.parseFailed`) are silent.

This is the same finding I raised on Plan C; flagging again here because spec §10 names `PigeonGmail` specifically and because PigeonSync (Plan E) is the most natural place for the sync-side logs but will need PigeonGmail to log the request-level events. Nothing here blocks Plan D shipping (no consumer reads these logs today), but the field-diagnostic path remains dead and the gap will be expensive to back-fill once Plan E + Plan F are wired up and engineers actually need to debug a stuck account.

**Recommendation:** Add a small `internal` `Logger` factory in `PigeonGmail` — one line at the top of each endpoint file or a shared `Logging.swift`:

```swift
import os
let logger = Logger(subsystem: "com.verswyvel.pigeon", category: "gmail")
```

Plus a re-export / reuse of the email-masking helper PigeonAuth will eventually grow (or land it in `PigeonCore` so both packages share one impl). Log at `.debug` on every request URL + status, at `.error` on every `throw GmailError.*` site. Defer to Plan E whether the per-account `accountId` should be included in the log message — but the subsystem/category is settable now.

---

### [ADVISORY] `GmailError.unauthorized.userFacing.recoveryAction` is `.retry`, not `.reauthenticate` (confidence: 80)

**File:** `Packages/PigeonGmail/Sources/PigeonGmail/GmailError.swift:20-25`

```swift
case .unauthorized:
    return UserFacingError(
        title: "Sign-in required",
        message: "Your Gmail session expired. Please sign in again.",
        recoveryAction: .retry
    )
```

Spec §10 surfacing policy: "**Auth errors** (after refresh failure) → account row badged red in sidebar; clicking opens re-auth." `PigeonCore.RecoveryAction` already has the dedicated `.reauthenticate(accountId: AccountID)` case (verified at `Packages/PigeonCore/Sources/PigeonCore/Errors.swift:18`) — that's exactly the signal the UI needs to badge the account and route the click into the OAuth flow. Emitting `.retry` instead means the UI's recovery handler will think "show a Retry button" and the user will hit retry repeatedly without ever being routed back through the OAuth flow.

The current shape is also internally inconsistent: the title says "Sign-in required" and the message says "Please sign in again" — both pointing the user at re-auth — but the action is `.retry`. The UI would have to special-case "title contains 'Sign-in'" to decide whether to actually open the OAuth flow, which is fragile.

There's a real reason this might be left as `.retry`: `GmailError.unauthorized` doesn't carry an `accountId` and `.reauthenticate` requires one. That's the same modeling tension I flagged on Plan C (`AuthError.refreshFailed`). The cleanest fix is for `PigeonSync` (Plan E) to wrap `GmailError.unauthorized` in `SyncError` with the account context and project *that* through `.userFacing` with `.reauthenticate(accountId:)`. In that case `GmailError.unauthorized.userFacing` is essentially never user-visible because the sync layer always re-wraps. That's a defensible design — but it should be documented in `GmailError.swift` (a one-line `///` comment on the case) so a future engineer doesn't accidentally surface `GmailError.userFacing` directly to a view.

**Recommendation:** Pick one of: (a) leave the projection as `.retry` and add a doc comment explaining "this projection is a placeholder — PigeonSync re-wraps with account context to emit `.reauthenticate(accountId:)`"; or (b) add `case unauthorized(accountId: AccountID?)` and emit `.reauthenticate(accountId:)` when set, `.retry` when not. Option (a) is cheaper and consistent with the spec's wrapping policy (§10: "`PigeonSync.SyncError`: wraps the above with context"). Either way, the current `.retry` action is at odds with the title/message text and will surprise the engineer who wires this up in Plan F.

---

### [ADVISORY] `PayloadParser.walk` treats any part with `attachmentId` as an attachment, even text/plain inline parts (confidence: 75)

**File:** `Packages/PigeonGmail/Sources/PigeonGmail/Payload/PayloadParser.swift:46-67`

```swift
private static func walk(_ part: GmailMessageDTO.Payload, into result: inout ParsedMessage) {
    let mimeType = part.mimeType ?? ""
    let isAttachment = (part.filename?.isEmpty == false)
        || (part.body?.attachmentId != nil)

    if isAttachment, let attId = part.body?.attachmentId {
        result.attachments.append(ParsedAttachment(...))
    } else if mimeType == "text/plain", result.bodyText == nil, let data = part.body?.data {
        result.bodyText = decode(data)
    }
    ...
}
```

The `isAttachment` check uses **either** "has a non-empty filename" **or** "has an attachmentId". For most Gmail messages this is correct — but there's one specific edge case: large text/plain or text/html parts that Gmail decides to store out-of-line and return as an attachment reference instead of inline `body.data`. In that case the part has `mimeType: "text/plain"`, no `filename`, and `body.attachmentId` is set with no inline `body.data`. The parser will currently classify it as an attachment with no filename and no body, and the resulting `Message.bodyText` will be `nil` even though the body **is** available (via a follow-up `attachments.get` call).

Per Gmail's API docs, this happens when the body part is larger than ~5MB, which is rare for plain-text bodies but more common for HTML bodies (newsletters with inline images encoded as data URIs, very long auto-generated reports). When it happens, the user sees a message with a blank body and a mysterious attachment with no filename.

The fix is small: split the predicate. A part is an "attachment" only if it has either a `filename` OR is non-text MIME (`!mimeType.hasPrefix("text/")`). If it's text/* with `attachmentId` but no `data`, leave a TODO / surface as `bodyText: "[Body too large — fetch via attachmentId \(...)]"` or fetch it inline. For MVP, the simplest correct shape is to recognise text/* parts with `attachmentId` as a "body that needs a follow-up fetch" and either fetch it inline at parse time (would require `PayloadParser` becoming async + taking an `AttachmentsGetEndpoint`) or surface an `oversizedBodyAttachmentId: String?` field on `ParsedMessage` for `MessagesGetEndpoint` to chase.

The current behaviour is not a correctness bug for any of the test fixtures (they're all inline `body.data`), but it is observable on real Gmail traffic. Flagging for Plan E to keep in mind when it sees a `Message` with `bodyText == nil && bodyHtml == nil` despite a non-empty `snippet`.

**Recommendation:** Two options. (1) Cheap: add a `/// TODO: handle text/* parts with attachmentId but no inline data` doc comment to `PayloadParser.walk` and a `parsed.oversizedBodyAttachmentIds: [String]` field on `ParsedMessage`. Plan E can decide what to do. (2) Less cheap: tighten the `isAttachment` predicate to `(part.filename?.isEmpty == false) || (!mimeType.hasPrefix("text/") && part.body?.attachmentId != nil)`. Add a test fixture for the text/* + attachmentId case asserting it's not classified as an attachment. (2) is preferable because it stops creating bogus attachments.

---

## Praise

- **Spec §7 fidelity.** Every endpoint in the spec §7 table is present (the omitted `Get profile` lives in `PigeonAuth.GmailProfileClient` by design — Plan C). Each endpoint URL is hard-coded to `https://gmail.googleapis.com/gmail/v1/users/me/...` with `me` matching the spec's "`userId` is always `me` (the authenticated account)". Verified across `LabelsEndpoint:12`, `MessagesListEndpoint:26`, `MessagesGetEndpoint:21`, `MessagesModifyEndpoint:16`, `MessagesSendEndpoint:21`, `HistoryListEndpoint:31`, `AttachmentsGetEndpoint:15`.
- **Centralised HTTP dispatch.** `GmailHTTPDispatch.throwIfNotOK` (`LabelsEndpoint.swift:37-51`) is the single chokepoint for HTTP-status → `GmailError` translation. Every endpoint calls it. There's no per-endpoint divergence in how a 401 or 429 maps. The 404 → `historyExpired` carve-out is implemented as a check **before** `throwIfNotOK` runs (`HistoryListEndpoint.swift:42-44`), keeping the dispatch helper generic.
- **Typed history deltas.** `HistoryListEndpoint.HistoryDelta` (`HistoryListEndpoint.swift:13-18`) is exactly the surface PigeonSync needs — four enum cases mapping 1:1 to the four operations spec §8 enumerates (messagesAdded, messagesDeleted, labelsAdded, labelsRemoved). `.messageAdded` correctly carries `labelIds` so PigeonSync can seed labels for the new row without a follow-up `messages.get` per label.
- **Domain mapping correctness in `MessagesGetEndpoint`.** Three subtle pieces all done right: (1) `MessageID("\(accountId.rawValue):\(dto.id)")` composition matches the convention from Plan B's `AccountRecord` schema. (2) `isRead = !labelSet.contains("UNREAD")` — Gmail's UNREAD label is the source of truth; absence means read. (3) `internalDate` is correctly parsed as milliseconds-since-epoch (the API returns it as a string for precision), then divided by 1000 to get `TimeInterval`. The two explicit `.parseFailed` throws (missing payload, missing/unparseable internalDate) are exactly the right guard points.
- **`MessagesModifyEndpoint` omits empty arrays.** `addLabelIds: addLabelIds.isEmpty ? nil : addLabelIds` (`MessagesModifyEndpoint.swift:23`) means Gmail receives `{"removeLabelIds": ["UNREAD"]}` instead of `{"addLabelIds": [], "removeLabelIds": ["UNREAD"]}` for the mark-as-read case. Gmail accepts both forms, but the cleaner form is conventional and `test_modify_omitsEmptyArrays` (`MessagesModifyEndpointTests.swift:31-51`) pins the behaviour.
- **`MIMEBuilder.encodeBase64URL` strips padding correctly.** `users.messages.send` requires base64url-without-padding for the `raw` field. The impl (`MIMEBuilder.swift:34-40`) does `+` → `-`, `/` → `_`, and removes `=`. `test_encodeBase64URL_returnsValidBase64Url` asserts all three substitutions hold. `MessagesSendEndpoint.send` (`MessagesSendEndpoint.swift:27`) feeds the raw MIME through this encoder before posting — the call site is correct.
- **Symmetric base64url decode in `PayloadParser` and `AttachmentsGetEndpoint`.** Both decode helpers (`PayloadParser.swift:117-127`, `AttachmentsGetEndpoint.swift:40-49`) handle the `mod 4` padding re-addition correctly: compute `s.count % 4`, then append `4 - remainder` `=` chars (if remainder is non-zero). This is the canonical base64url-decode shape and avoids the off-by-one mistake of always appending two `=` chars.
- **`FakeGmailHTTPClient` is minimal and correct.** 59 lines, `@unchecked Sendable` with `NSLock.withLock`-guarded mutable state, `enqueue(json:)` for the common case + `enqueueRaw(_:)` escape hatch, and a `precondition(!responses.isEmpty)` that produces a clear failure when a test forgets to enqueue a response. The recorded-request enum supports both `.get` and `.post` with the auth header captured for assertion. Every endpoint test enqueues inline JSON — no file-based fixtures, so tests stay self-contained and grep-friendly.
- **Test coverage matches plan §53.** 53 tests across 10 test files. Every endpoint has a happy-path test + 401 test + at least one structural test (URL building, body shape, or parse-failure). `PayloadParser` is tested independently of the endpoints with 8 tests covering text/plain, text/html, multipart/alternative, multipart/mixed, nested multipart, attachments, header parsing (including `"Display <addr>"` and bare-address forms), and empty payloads. `MIMEBuilder` has 6 tests including the empty-`Cc` omission, multi-To joining, and multi-Reference joining.
- **Dep graph correctness.** `Packages/PigeonGmail/Package.swift:12-16` declares exactly `["PigeonCore"]` as the dep — no `PigeonAuth`, no `PigeonStorage`, no Foundation extension. Access tokens flow in via every method's `accessToken: String` parameter. This is the spec's intended decoupling and is what will let PigeonSync (Plan E) own the token-refresh-on-401 retry loop cleanly.
