# Pigeon MVP — Plan D: PigeonGmail (REST + History API + MIME)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Populate `PigeonGmail` with the Gmail REST API client Pigeon needs: GmailError type, HTTP abstraction, label/message/history/attachment endpoints, MIME builder for plain-text replies, and a `GmailClient` facade. Each endpoint is tested against inline JSON fixtures via a fake HTTP client. Result: `swift test --package-path Packages/PigeonGmail` passes; the client can fetch and parse Gmail responses without network access.

**Architecture:** Same three-layer pattern as PigeonAuth:
1. **Primitives** — `GmailError`, wire-format DTO structs (one per response shape).
2. **I/O abstraction** — `GmailHTTPClient` protocol (real `URLSessionGmailHTTPClient`, test `FakeGmailHTTPClient`).
3. **Orchestration** — per-feature endpoint structs (`LabelsEndpoint`, `MessagesEndpoint`, etc.), the `MIMEBuilder` for outgoing replies, and a `GmailClient` facade that wires concrete endpoints together.

PigeonGmail intentionally does NOT depend on PigeonAuth. Access tokens are passed in to each call. PigeonSync (Plan E) is the orchestrator that fetches a token from `AuthCoordinator` and threads it through `GmailClient`.

**Tech Stack:** Foundation (URLSession), JSONDecoder/JSONEncoder, base64 (RFC 4648), Swift 6 strict concurrency. No third-party HTTP libraries.

**Spec reference:** `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` §7 (Gmail API client), §8 (sync engine — Plan D provides the API surface that §8 consumes), §10 (errors), §11 (testing strategy — strict TDD with fixtures).

---

## File Structure

By the end of this plan, `Packages/PigeonGmail/` contains:

```
Packages/PigeonGmail/
├── Package.swift                          (unchanged from Plan A)
├── Sources/PigeonGmail/
│   ├── GmailError.swift                   GmailError enum, conforms to PigeonError
│   ├── GmailHTTPClient.swift              protocol + URLSessionGmailHTTPClient
│   ├── MIMEBuilder.swift                  build replies as raw RFC 5322 + base64url
│   ├── GmailClient.swift                  public facade composing all endpoints
│   ├── DTOs/
│   │   ├── GmailLabelDTO.swift            wire shape for users.labels
│   │   ├── GmailMessageDTO.swift          wire shape for users.messages (incl. payload tree)
│   │   ├── GmailHistoryDTO.swift          wire shape for users.history.list
│   │   └── GmailMessageListDTO.swift      wire shape for messages list + nextPageToken
│   ├── Payload/
│   │   └── PayloadParser.swift            extract from/to/cc/subject/body/attachments from payload tree
│   └── Endpoints/
│       ├── LabelsEndpoint.swift           users.labels.list
│       ├── MessagesListEndpoint.swift     users.messages.list (paginated by query)
│       ├── MessagesGetEndpoint.swift      users.messages.get → domain Message + attachments
│       ├── MessagesModifyEndpoint.swift   users.messages.modify (add/remove label IDs)
│       ├── MessagesSendEndpoint.swift     users.messages.send (raw MIME)
│       ├── HistoryListEndpoint.swift      users.history.list (with startHistoryId)
│       └── AttachmentsGetEndpoint.swift   users.messages.attachments.get
└── Tests/PigeonGmailTests/
    ├── Helpers/
    │   └── FakeGmailHTTPClient.swift
    ├── GmailErrorTests.swift
    ├── PayloadParserTests.swift
    ├── MIMEBuilderTests.swift
    ├── LabelsEndpointTests.swift
    ├── MessagesListEndpointTests.swift
    ├── MessagesGetEndpointTests.swift
    ├── MessagesModifyEndpointTests.swift
    ├── MessagesSendEndpointTests.swift
    ├── HistoryListEndpointTests.swift
    ├── AttachmentsGetEndpointTests.swift
    └── GmailClientTests.swift
```

The `_PigeonGmail.swift` placeholder from Plan A is deleted in Task 1.

**File-responsibility rules:**

- DTO files only know about wire format (snake_case keys, optional fields). They never reference `PigeonCore.Message` etc.
- `PayloadParser` consumes a `GmailMessageDTO.Payload` and produces a `ParsedMessage` (a value type carrying headers + bodyText + bodyHtml + attachments). It does NOT produce a `PigeonCore.Message` directly — that mapping happens in `MessagesGetEndpoint`.
- `Endpoints/*` each handle one Gmail REST operation, take an access token + parameters, return a domain-friendly result.
- `GmailClient` is the public facade — composes endpoints behind a single interface that PigeonSync calls.

**Fixtures:** All JSON fixtures live inline in test files as triple-quoted strings. This keeps tests self-contained and avoids SPM resource-bundle setup. Synthetic data only — no real Gmail content.

---

## Task 1: GmailError + remove placeholder

**Files:**
- Delete: `Packages/PigeonGmail/Sources/PigeonGmail/_PigeonGmail.swift`
- Delete: `Packages/PigeonGmail/Tests/PigeonGmailTests/_PigeonGmailTests.swift`
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/GmailError.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/GmailErrorTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonGmail/Tests/PigeonGmailTests/GmailErrorTests.swift`:

```swift
import XCTest
import PigeonCore
@testable import PigeonGmail

final class GmailErrorTests: XCTestCase {
    func test_httpError_hasUserFacingProjection() {
        let err = GmailError.httpError(status: 500, body: "internal")
        XCTAssertEqual(err.userFacing.title, "Gmail error")
        XCTAssertTrue(err.userFacing.message.contains("500"))
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_unauthorized_suggestsRetry() {
        let err = GmailError.unauthorized
        XCTAssertEqual(err.userFacing.title, "Sign-in required")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_rateLimited_hasUserFacingProjection() {
        let err = GmailError.rateLimited
        XCTAssertEqual(err.userFacing.title, "Gmail rate-limited")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_parseFailed_carriesDetail() {
        let err = GmailError.parseFailed(detail: "missing payload")
        XCTAssertEqual(err.userFacing.title, "Couldn't read mail")
        XCTAssertTrue(err.userFacing.message.contains("missing payload"))
        XCTAssertNil(err.userFacing.recoveryAction)
    }

    func test_historyExpired_hasUserFacingProjection() {
        let err = GmailError.historyExpired
        XCTAssertEqual(err.userFacing.title, "Inbox needs a full refresh")
        XCTAssertEqual(err.userFacing.recoveryAction, .retry)
    }

    func test_gmailError_isPigeonError() {
        let err: any PigeonError = GmailError.unauthorized
        XCTAssertEqual(err.userFacing.title, "Sign-in required")
    }
}
```

Also delete the placeholder test:
```bash
rm Packages/PigeonGmail/Tests/PigeonGmailTests/_PigeonGmailTests.swift
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -10
```
Expected: compile error `cannot find 'GmailError' in scope`.

- [ ] **Step 3: Delete placeholder source and implement GmailError**

```bash
rm Packages/PigeonGmail/Sources/PigeonGmail/_PigeonGmail.swift
```

Create `Packages/PigeonGmail/Sources/PigeonGmail/GmailError.swift`:

```swift
import Foundation
import PigeonCore

public enum GmailError: PigeonError {
    case httpError(status: Int, body: String)
    case unauthorized                              // HTTP 401 — token refresh needed
    case rateLimited                               // HTTP 429
    case parseFailed(detail: String)               // JSON or payload malformed
    case historyExpired                            // HTTP 404 from history.list — fall back to full sync
    case configurationMissing(reason: String)

    public var userFacing: UserFacingError {
        switch self {
        case .httpError(let status, _):
            return UserFacingError(
                title: "Gmail error",
                message: "Gmail returned HTTP \(status). Please try again.",
                recoveryAction: .retry
            )
        case .unauthorized:
            return UserFacingError(
                title: "Sign-in required",
                message: "Your Gmail session expired. Please sign in again.",
                recoveryAction: .retry
            )
        case .rateLimited:
            return UserFacingError(
                title: "Gmail rate-limited",
                message: "Too many requests to Gmail. Pausing briefly.",
                recoveryAction: .retry
            )
        case .parseFailed(let detail):
            return UserFacingError(
                title: "Couldn't read mail",
                message: "Pigeon could not parse the Gmail response (\(detail)).",
                recoveryAction: nil
            )
        case .historyExpired:
            return UserFacingError(
                title: "Inbox needs a full refresh",
                message: "Your inbox has been idle long enough that we need to refetch from scratch.",
                recoveryAction: .retry
            )
        case .configurationMissing(let reason):
            return UserFacingError(
                title: "Gmail not configured",
                message: reason,
                recoveryAction: .openSettings
            )
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -10
```
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add GmailError enum conforming to PigeonError"
```

---

## Task 2: GmailHTTPClient + URLSessionGmailHTTPClient + FakeGmailHTTPClient

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/GmailHTTPClient.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/Helpers/FakeGmailHTTPClient.swift`

No unit tests for the URLSession concrete impl (thin wrapper; exercised via every endpoint test). FakeGmailHTTPClient is the helper every endpoint test uses.

- [ ] **Step 1: Create the Helpers directory**

```bash
mkdir -p Packages/PigeonGmail/Tests/PigeonGmailTests/Helpers
```

- [ ] **Step 2: Implement GmailHTTPClient.swift**

```swift
import Foundation

/// HTTP abstraction PigeonGmail uses. Distinct from PigeonAuth's HTTPClient
/// because Gmail POSTs use JSON bodies (PigeonAuth uses form-encoded).
public protocol GmailHTTPClient: Sendable {
    func get(
        url: URL,
        accessToken: String
    ) async throws -> (Data, HTTPURLResponse)

    func post(
        url: URL,
        accessToken: String,
        jsonBody: Data
    ) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionGmailHTTPClient: GmailHTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func get(
        url: URL,
        accessToken: String
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }

    public func post(
        url: URL,
        accessToken: String,
        jsonBody: Data
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonBody
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}
```

- [ ] **Step 3: Implement FakeGmailHTTPClient.swift**

```swift
import Foundation
@testable import PigeonGmail

/// Records every request and returns canned responses in order. Endpoint tests
/// enqueue JSON fixtures, dispatch the endpoint, then inspect `requests`.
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

- [ ] **Step 4: Verify the package builds**

```bash
swift build --package-path Packages/PigeonGmail 2>&1 | tail -5
```
Expected: no errors. If Swift 6 strict concurrency complains about `URLSession.shared` or other Foundation types, apply `@preconcurrency import Foundation` only if necessary.

- [ ] **Step 5: Verify tests still pass**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```
Expected: 6 tests, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail/Sources/PigeonGmail/GmailHTTPClient.swift Packages/PigeonGmail/Tests/PigeonGmailTests/Helpers/FakeGmailHTTPClient.swift
git commit -m "gmail: add GmailHTTPClient protocol with URLSession and Fake implementations"
```

---

## Task 3: GmailLabelDTO + LabelsEndpoint (users.labels.list)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailLabelDTO.swift`
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/LabelsEndpoint.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/LabelsEndpointTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonGmail/Tests/PigeonGmailTests/LabelsEndpointTests.swift`:

```swift
import XCTest
import PigeonCore
@testable import PigeonGmail

final class LabelsEndpointTests: XCTestCase {
    func test_list_parsesSystemAndUserLabels() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "labels": [
                {"id": "INBOX", "name": "INBOX", "type": "system"},
                {"id": "STARRED", "name": "STARRED", "type": "system"},
                {"id": "Label_123", "name": "Travel", "type": "user"}
              ]
            }
            """)
        let endpoint = LabelsEndpoint(http: http)

        let labels = try await endpoint.list(accessToken: "ya29.x", accountId: AccountID("acc-1"))

        XCTAssertEqual(labels.count, 3)
        XCTAssertEqual(labels[0].id, LabelID("acc-1:INBOX"))
        XCTAssertEqual(labels[0].gmailLabelId, "INBOX")
        XCTAssertEqual(labels[0].type, .system)
        XCTAssertEqual(labels[2].id, LabelID("acc-1:Label_123"))
        XCTAssertEqual(labels[2].name, "Travel")
        XCTAssertEqual(labels[2].type, .user)
    }

    func test_list_buildsCorrectURLAndAuth() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"labels": []}""")
        let endpoint = LabelsEndpoint(http: http)
        _ = try await endpoint.list(accessToken: "ya29.test", accountId: AccountID("acc-1"))

        guard case .get(let url, let token) = http.requests.first else {
            return XCTFail("expected GET")
        }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/labels")!)
        XCTAssertEqual(token, "ya29.test")
    }

    func test_list_throwsUnauthorizedOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"error": {"code": 401}}""", status: 401)
        let endpoint = LabelsEndpoint(http: http)

        do {
            _ = try await endpoint.list(accessToken: "bad", accountId: AccountID("acc-1"))
            XCTFail("expected throw")
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail("expected .unauthorized, got \(error)") }
        }
    }

    func test_list_throwsHttpErrorOnOther4xx() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"error": {"code": 403}}""", status: 403)
        let endpoint = LabelsEndpoint(http: http)

        do {
            _ = try await endpoint.list(accessToken: "x", accountId: AccountID("acc-1"))
            XCTFail("expected throw")
        } catch let error as GmailError {
            guard case .httpError(let status, _) = error else { return XCTFail("expected .httpError, got \(error)") }
            XCTAssertEqual(status, 403)
        }
    }
}
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter LabelsEndpointTests 2>&1 | tail -10
```
Expected: compile error — `LabelsEndpoint` doesn't exist.

- [ ] **Step 3: Implement GmailLabelDTO.swift**

```bash
mkdir -p Packages/PigeonGmail/Sources/PigeonGmail/DTOs
```

Create `Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailLabelDTO.swift`:

```swift
import Foundation

struct GmailLabelDTO: Decodable {
    let id: String
    let name: String
    let type: String  // "system" or "user"
}

struct GmailLabelsListResponse: Decodable {
    let labels: [GmailLabelDTO]
}
```

- [ ] **Step 4: Implement LabelsEndpoint.swift**

```bash
mkdir -p Packages/PigeonGmail/Sources/PigeonGmail/Endpoints
```

Create `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/LabelsEndpoint.swift`:

```swift
import Foundation
import PigeonCore

public struct LabelsEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    public func list(accessToken: String, accountId: AccountID) async throws -> [Label] {
        let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/labels")!
        let (data, response) = try await http.get(url: url, accessToken: accessToken)

        try GmailHTTPDispatch.throwIfNotOK(response: response, data: data)

        let parsed: GmailLabelsListResponse
        do {
            parsed = try JSONDecoder().decode(GmailLabelsListResponse.self, from: data)
        } catch {
            throw GmailError.parseFailed(detail: "\(error)")
        }

        return parsed.labels.map { dto in
            Label(
                id: LabelID("\(accountId.rawValue):\(dto.id)"),
                accountId: accountId,
                gmailLabelId: dto.id,
                name: dto.name,
                type: dto.type == "system" ? .system : .user
            )
        }
    }
}

/// Shared HTTP-response interpretation used by every endpoint.
enum GmailHTTPDispatch {
    static func throwIfNotOK(response: HTTPURLResponse, data: Data) throws {
        switch response.statusCode {
        case 200..<300:
            return
        case 401:
            throw GmailError.unauthorized
        case 429:
            throw GmailError.rateLimited
        default:
            let body = String(data: data, encoding: .utf8) ?? ""
            throw GmailError.httpError(status: response.statusCode, body: body)
        }
    }
}
```

- [ ] **Step 5: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter LabelsEndpointTests 2>&1 | tail -10
```
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 6: Verify full suite**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```
Expected: 10 tests (6 + 4).

- [ ] **Step 7: Commit**

```bash
git add Packages/PigeonGmail/Sources/PigeonGmail Packages/PigeonGmail/Tests/PigeonGmailTests/LabelsEndpointTests.swift
git commit -m "gmail: add LabelsEndpoint and GmailHTTPDispatch helper"
```

---

## Task 4: GmailMessageDTO (wire shape only)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageDTO.swift`
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageListDTO.swift`

This task is wire-shape only — no parsing logic, no endpoint. The DTO is exercised by the parser tests in Task 5.

- [ ] **Step 1: Write `Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageDTO.swift`**

```swift
import Foundation

/// The raw `users.messages.get` (format=full) wire shape.
/// Contains a recursive `Payload` tree that PayloadParser walks.
struct GmailMessageDTO: Decodable {
    let id: String
    let threadId: String
    let labelIds: [String]?
    let snippet: String?
    let historyId: String?
    let internalDate: String?    // milliseconds since epoch, as a STRING
    let sizeEstimate: Int?
    let payload: Payload?

    struct Payload: Decodable {
        let partId: String?
        let mimeType: String?
        let filename: String?
        let headers: [Header]?
        let body: Body?
        let parts: [Payload]?    // recursive

        struct Header: Decodable {
            let name: String
            let value: String
        }

        struct Body: Decodable {
            let size: Int?
            let data: String?            // base64url-encoded
            let attachmentId: String?    // present when body is an attachment
        }
    }
}
```

- [ ] **Step 2: Write `Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageListDTO.swift`**

```swift
import Foundation

/// The `users.messages.list` wire shape.
struct GmailMessageListDTO: Decodable {
    let messages: [Reference]?
    let nextPageToken: String?
    let resultSizeEstimate: Int?

    struct Reference: Decodable {
        let id: String
        let threadId: String
    }
}
```

- [ ] **Step 3: Verify the package builds**

```bash
swift build --package-path Packages/PigeonGmail 2>&1 | tail -5
```
Expected: no errors.

- [ ] **Step 4: Verify tests still pass**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```
Expected: 10 tests, 0 failures (no new tests).

- [ ] **Step 5: Commit**

```bash
git add Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageDTO.swift Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageListDTO.swift
git commit -m "gmail: add GmailMessageDTO and GmailMessageListDTO wire shapes"
```

---

## Task 5: PayloadParser (extract headers + body + attachments)

The heaviest task in Plan D. The Gmail message payload is a recursive tree of MIME parts. PayloadParser walks the tree to extract: `from`, `to`, `cc` (parsed addresses), `subject`, `bodyText`, `bodyHtml`, and a list of attachments (filename + mime type + attachmentId). Body parts contain base64url-encoded content that must be decoded.

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Payload/PayloadParser.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/PayloadParserTests.swift`

- [ ] **Step 1: Write the failing test**

Create `Packages/PigeonGmail/Tests/PigeonGmailTests/PayloadParserTests.swift`:

```swift
import XCTest
@testable import PigeonGmail

final class PayloadParserTests: XCTestCase {
    // Helper: build a payload from JSON.
    private func payload(json: String) -> GmailMessageDTO.Payload {
        let data = Data(json.utf8)
        return try! JSONDecoder().decode(GmailMessageDTO.Payload.self, from: data)
    }

    private func parsed(json: String) -> ParsedMessage {
        try! PayloadParser.parse(payload(json: json))
    }

    func test_parse_extractsCommonHeaders() {
        let p = parsed(json: """
        {
          "mimeType": "text/plain",
          "headers": [
            {"name": "From", "value": "Sender <s@example.com>"},
            {"name": "To", "value": "me@gmail.com, other@gmail.com"},
            {"name": "Cc", "value": "cc1@gmail.com"},
            {"name": "Subject", "value": "Hi there"}
          ],
          "body": {"size": 0}
        }
        """)
        XCTAssertEqual(p.fromAddress, "s@example.com")
        XCTAssertEqual(p.fromName, "Sender")
        XCTAssertEqual(p.toAddresses, ["me@gmail.com", "other@gmail.com"])
        XCTAssertEqual(p.ccAddresses, ["cc1@gmail.com"])
        XCTAssertEqual(p.subject, "Hi there")
    }

    func test_parse_handlesFromWithoutDisplayName() {
        let p = parsed(json: """
        {
          "headers": [{"name": "From", "value": "plain@gmail.com"}],
          "body": {"size": 0}
        }
        """)
        XCTAssertEqual(p.fromAddress, "plain@gmail.com")
        XCTAssertNil(p.fromName)
    }

    func test_parse_decodesPlainTextBody() {
        // "Hello world" base64url-encoded = "SGVsbG8gd29ybGQ"
        let p = parsed(json: """
        {
          "mimeType": "text/plain",
          "headers": [],
          "body": {"size": 11, "data": "SGVsbG8gd29ybGQ"}
        }
        """)
        XCTAssertEqual(p.bodyText, "Hello world")
        XCTAssertNil(p.bodyHtml)
    }

    func test_parse_decodesHtmlBody() {
        // "<p>Hi</p>" base64url-encoded = "PHA-SGk8L3A-"
        let p = parsed(json: """
        {
          "mimeType": "text/html",
          "headers": [],
          "body": {"size": 9, "data": "PHA-SGk8L3A-"}
        }
        """)
        XCTAssertEqual(p.bodyHtml, "<p>Hi</p>")
        XCTAssertNil(p.bodyText)
    }

    func test_parse_handlesMultipartAlternative() {
        // text/plain "Hi" = "SGk", text/html "<p>Hi</p>" = "PHA-SGk8L3A-"
        let p = parsed(json: """
        {
          "mimeType": "multipart/alternative",
          "headers": [],
          "body": {"size": 0},
          "parts": [
            {
              "mimeType": "text/plain",
              "headers": [],
              "body": {"size": 2, "data": "SGk"}
            },
            {
              "mimeType": "text/html",
              "headers": [],
              "body": {"size": 9, "data": "PHA-SGk8L3A-"}
            }
          ]
        }
        """)
        XCTAssertEqual(p.bodyText, "Hi")
        XCTAssertEqual(p.bodyHtml, "<p>Hi</p>")
    }

    func test_parse_extractsAttachments() {
        let p = parsed(json: """
        {
          "mimeType": "multipart/mixed",
          "headers": [],
          "body": {"size": 0},
          "parts": [
            {
              "mimeType": "text/plain",
              "headers": [],
              "body": {"size": 2, "data": "SGk"}
            },
            {
              "mimeType": "application/pdf",
              "filename": "report.pdf",
              "headers": [
                {"name": "Content-Disposition", "value": "attachment; filename=\\"report.pdf\\""}
              ],
              "body": {"size": 12345, "attachmentId": "att-id-xxx"}
            }
          ]
        }
        """)
        XCTAssertEqual(p.bodyText, "Hi")
        XCTAssertEqual(p.attachments.count, 1)
        let att = p.attachments[0]
        XCTAssertEqual(att.filename, "report.pdf")
        XCTAssertEqual(att.mimeType, "application/pdf")
        XCTAssertEqual(att.gmailAttachmentId, "att-id-xxx")
        XCTAssertEqual(att.sizeBytes, 12345)
    }

    func test_parse_handlesNestedMultipart() {
        // multipart/mixed containing multipart/alternative + attachment.
        let p = parsed(json: """
        {
          "mimeType": "multipart/mixed",
          "headers": [
            {"name": "Subject", "value": "Mixed"}
          ],
          "body": {"size": 0},
          "parts": [
            {
              "mimeType": "multipart/alternative",
              "headers": [],
              "body": {"size": 0},
              "parts": [
                {"mimeType": "text/plain", "headers": [], "body": {"size": 2, "data": "SGk"}},
                {"mimeType": "text/html", "headers": [], "body": {"size": 9, "data": "PHA-SGk8L3A-"}}
              ]
            },
            {
              "mimeType": "application/pdf",
              "filename": "a.pdf",
              "headers": [],
              "body": {"size": 100, "attachmentId": "att1"}
            }
          ]
        }
        """)
        XCTAssertEqual(p.subject, "Mixed")
        XCTAssertEqual(p.bodyText, "Hi")
        XCTAssertEqual(p.bodyHtml, "<p>Hi</p>")
        XCTAssertEqual(p.attachments.count, 1)
    }

    func test_parse_emptyPayloadHasNoData() {
        let p = parsed(json: """
        {
          "headers": [],
          "body": {"size": 0}
        }
        """)
        XCTAssertNil(p.bodyText)
        XCTAssertNil(p.bodyHtml)
        XCTAssertEqual(p.attachments, [])
        XCTAssertNil(p.subject)
    }
}
```

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter PayloadParserTests 2>&1 | tail -10
```
Expected: compile error — `PayloadParser` and `ParsedMessage` don't exist.

- [ ] **Step 3: Implement PayloadParser.swift**

```bash
mkdir -p Packages/PigeonGmail/Sources/PigeonGmail/Payload
```

Create `Packages/PigeonGmail/Sources/PigeonGmail/Payload/PayloadParser.swift`:

```swift
import Foundation

/// Pure data extracted from a Gmail message payload tree. Not a domain type —
/// `MessagesGetEndpoint` maps this into `PigeonCore.Message` plus attachments.
public struct ParsedMessage: Equatable, Sendable {
    public var subject: String?
    public var fromAddress: String?
    public var fromName: String?
    public var toAddresses: [String]
    public var ccAddresses: [String]
    public var bodyText: String?
    public var bodyHtml: String?
    public var attachments: [ParsedAttachment]
}

public struct ParsedAttachment: Equatable, Sendable {
    public var filename: String?
    public var mimeType: String?
    public var sizeBytes: Int?
    public var gmailAttachmentId: String
}

public enum PayloadParser {
    public static func parse(_ payload: GmailMessageDTO.Payload) throws -> ParsedMessage {
        var result = ParsedMessage(
            subject: nil,
            fromAddress: nil,
            fromName: nil,
            toAddresses: [],
            ccAddresses: [],
            bodyText: nil,
            bodyHtml: nil,
            attachments: []
        )

        // Headers always come from the top-level payload. Nested multipart
        // parts don't typically carry RFC 5322 headers we care about.
        applyHeaders(payload.headers ?? [], to: &result)

        // Walk the tree depth-first; first match wins for body text/html.
        walk(payload, into: &result)

        return result
    }

    private static func walk(_ part: GmailMessageDTO.Payload, into result: inout ParsedMessage) {
        let mimeType = part.mimeType ?? ""
        let isAttachment = (part.filename?.isEmpty == false)
            || (part.body?.attachmentId != nil)

        if isAttachment, let attId = part.body?.attachmentId {
            result.attachments.append(ParsedAttachment(
                filename: part.filename,
                mimeType: mimeType.isEmpty ? nil : mimeType,
                sizeBytes: part.body?.size,
                gmailAttachmentId: attId
            ))
        } else if mimeType == "text/plain", result.bodyText == nil, let data = part.body?.data {
            result.bodyText = decode(data)
        } else if mimeType == "text/html", result.bodyHtml == nil, let data = part.body?.data {
            result.bodyHtml = decode(data)
        }

        for sub in part.parts ?? [] {
            walk(sub, into: &result)
        }
    }

    private static func applyHeaders(_ headers: [GmailMessageDTO.Payload.Header], to result: inout ParsedMessage) {
        for header in headers {
            switch header.name.lowercased() {
            case "subject":
                result.subject = header.value
            case "from":
                let (addr, name) = parseAddress(header.value)
                result.fromAddress = addr
                result.fromName = name
            case "to":
                result.toAddresses = parseAddressList(header.value)
            case "cc":
                result.ccAddresses = parseAddressList(header.value)
            default:
                break
            }
        }
    }

    /// Parse a single address. Handles forms:
    /// - "user@example.com"            → (user@example.com, nil)
    /// - "Display <user@example.com>"  → (user@example.com, "Display")
    /// - "\"Quoted\" <user@example.com>" → (user@example.com, "Quoted")
    private static func parseAddress(_ raw: String) -> (address: String?, name: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let openIdx = trimmed.firstIndex(of: "<"),
              let closeIdx = trimmed.firstIndex(of: ">"),
              openIdx < closeIdx else {
            return (trimmed.isEmpty ? nil : trimmed, nil)
        }
        let address = String(trimmed[trimmed.index(after: openIdx)..<closeIdx])
        var name = String(trimmed[..<openIdx]).trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("\"") && name.hasSuffix("\"") && name.count >= 2 {
            name = String(name.dropFirst().dropLast())
        }
        return (address, name.isEmpty ? nil : name)
    }

    /// Parse a comma-separated address list. Returns just the addresses
    /// (display names dropped — the UI only needs addresses for to/cc).
    private static func parseAddressList(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { String($0) }
            .compactMap { parseAddress($0).address }
    }

    /// Decode base64url-encoded body data into a UTF-8 string.
    /// Gmail uses base64url WITHOUT padding; we must add padding back.
    private static func decode(_ encoded: String) -> String? {
        var s = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder > 0 {
            s.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let data = Data(base64Encoded: s) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter PayloadParserTests 2>&1 | tail -10
```
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```
Expected: 18 tests (10 + 8).

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail/Sources/PigeonGmail/Payload/PayloadParser.swift Packages/PigeonGmail/Tests/PigeonGmailTests/PayloadParserTests.swift
git commit -m "gmail: add PayloadParser extracting headers, bodies, and attachments"
```

---

## Task 6: MessagesListEndpoint (users.messages.list)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesListEndpoint.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesListEndpointTests.swift`

The list endpoint returns message ID references (id + threadId only), paginated. Callers pass a query (`q=in:inbox`) and an optional page token. Endpoint returns the references + nextPageToken.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonGmail

final class MessagesListEndpointTests: XCTestCase {
    func test_list_returnsReferencesAndPageToken() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "messages": [
                {"id": "msg-1", "threadId": "thr-1"},
                {"id": "msg-2", "threadId": "thr-2"}
              ],
              "nextPageToken": "ptoken-xyz",
              "resultSizeEstimate": 2
            }
            """)
        let endpoint = MessagesListEndpoint(http: http)

        let page = try await endpoint.list(
            accessToken: "ya29.x",
            query: "in:inbox",
            pageToken: nil,
            maxResults: 100
        )

        XCTAssertEqual(page.references.map(\.id), ["msg-1", "msg-2"])
        XCTAssertEqual(page.references.map(\.threadId), ["thr-1", "thr-2"])
        XCTAssertEqual(page.nextPageToken, "ptoken-xyz")
    }

    func test_list_buildsURLWithQueryAndMaxResults() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"messages": [], "resultSizeEstimate": 0}""")
        let endpoint = MessagesListEndpoint(http: http)
        _ = try await endpoint.list(
            accessToken: "t",
            query: "in:inbox",
            pageToken: nil,
            maxResults: 50
        )

        guard case .get(let url, _) = http.requests.first else {
            return XCTFail("expected GET")
        }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(components.path, "/gmail/v1/users/me/messages")
        let items = components.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "q" })?.value, "in:inbox")
        XCTAssertEqual(items.first(where: { $0.name == "maxResults" })?.value, "50")
        XCTAssertNil(items.first(where: { $0.name == "pageToken" }))
    }

    func test_list_includesPageTokenWhenProvided() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"messages": []}""")
        let endpoint = MessagesListEndpoint(http: http)
        _ = try await endpoint.list(
            accessToken: "t",
            query: "in:inbox",
            pageToken: "ptoken-abc",
            maxResults: 100
        )

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "pageToken" })?.value, "ptoken-abc")
    }

    func test_list_emptyResponse_returnsEmptyReferences() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"resultSizeEstimate": 0}""")
        let endpoint = MessagesListEndpoint(http: http)

        let page = try await endpoint.list(accessToken: "t", query: "in:inbox", pageToken: nil, maxResults: 100)

        XCTAssertEqual(page.references, [])
        XCTAssertNil(page.nextPageToken)
    }

    func test_list_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{}""", status: 401)
        let endpoint = MessagesListEndpoint(http: http)
        do {
            _ = try await endpoint.list(accessToken: "x", query: "in:inbox", pageToken: nil, maxResults: 100)
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesListEndpointTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesListEndpointTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement MessagesListEndpoint.swift**

```swift
import Foundation

public struct MessagesListEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    public struct Page: Equatable, Sendable {
        public var references: [MessageReference]
        public var nextPageToken: String?
    }

    public struct MessageReference: Equatable, Sendable {
        public let id: String
        public let threadId: String
    }

    public func list(
        accessToken: String,
        query: String,
        pageToken: String?,
        maxResults: Int
    ) async throws -> Page {
        var components = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: "\(maxResults)")
        ]
        if let pageToken = pageToken {
            items.append(URLQueryItem(name: "pageToken", value: pageToken))
        }
        components.queryItems = items
        let url = components.url!

        let (data, response) = try await http.get(url: url, accessToken: accessToken)
        try GmailHTTPDispatch.throwIfNotOK(response: response, data: data)

        let parsed: GmailMessageListDTO
        do {
            parsed = try JSONDecoder().decode(GmailMessageListDTO.self, from: data)
        } catch {
            throw GmailError.parseFailed(detail: "\(error)")
        }

        let refs = (parsed.messages ?? []).map { MessageReference(id: $0.id, threadId: $0.threadId) }
        return Page(references: refs, nextPageToken: parsed.nextPageToken)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesListEndpointTests 2>&1 | tail -10
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~23 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add MessagesListEndpoint with pagination"
```

---

## Task 7: MessagesGetEndpoint (full message fetch + domain mapping)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesGetEndpoint.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesGetEndpointTests.swift`

This endpoint fetches one full message and maps it into a domain `Message` plus an array of `Attachment`s. The mapping uses PayloadParser.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import PigeonCore
@testable import PigeonGmail

final class MessagesGetEndpointTests: XCTestCase {
    private func sampleResponse(
        id: String = "msg-1",
        threadId: String = "thr-1",
        internalDate: String = "1700000000000"
    ) -> String {
        // text/plain body "Hello" = "SGVsbG8"
        return """
        {
          "id": "\(id)",
          "threadId": "\(threadId)",
          "labelIds": ["INBOX", "UNREAD"],
          "snippet": "Hello…",
          "historyId": "777",
          "internalDate": "\(internalDate)",
          "sizeEstimate": 1234,
          "payload": {
            "mimeType": "text/plain",
            "headers": [
              {"name": "From", "value": "Sender <s@example.com>"},
              {"name": "To", "value": "me@gmail.com"},
              {"name": "Subject", "value": "Greetings"}
            ],
            "body": {"size": 5, "data": "SGVsbG8"}
          }
        }
        """
    }

    func test_get_returnsDomainMessage() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: sampleResponse())
        let endpoint = MessagesGetEndpoint(http: http)

        let result = try await endpoint.get(
            accessToken: "t",
            accountId: AccountID("acc-1"),
            gmailMessageId: "msg-1"
        )

        XCTAssertEqual(result.message.id, MessageID("acc-1:msg-1"))
        XCTAssertEqual(result.message.accountId, AccountID("acc-1"))
        XCTAssertEqual(result.message.threadId, ThreadID("acc-1:thr-1"))
        XCTAssertEqual(result.message.gmailMessageId, "msg-1")
        XCTAssertEqual(result.message.subject, "Greetings")
        XCTAssertEqual(result.message.fromAddress, "s@example.com")
        XCTAssertEqual(result.message.fromName, "Sender")
        XCTAssertEqual(result.message.toAddresses, ["me@gmail.com"])
        XCTAssertEqual(result.message.bodyText, "Hello")
        XCTAssertEqual(result.message.snippet, "Hello…")
        XCTAssertEqual(result.message.rawSize, 1234)
        // internalDate "1700000000000" ms → 1_700_000_000 s
        XCTAssertEqual(result.message.receivedAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(result.attachments, [])
    }

    func test_get_setsIsReadFromLabels() async throws {
        // labelIds without UNREAD means message has been read.
        let json = """
        {
          "id": "msg-1",
          "threadId": "thr-1",
          "labelIds": ["INBOX"],
          "internalDate": "1700000000000",
          "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
        }
        """
        let http = FakeGmailHTTPClient()
        http.enqueue(json: json)
        let endpoint = MessagesGetEndpoint(http: http)
        let result = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")

        XCTAssertEqual(result.message.isRead, true)
    }

    func test_get_setsIsStarredFromLabels() async throws {
        let json = """
        {
          "id": "msg-1",
          "threadId": "thr-1",
          "labelIds": ["INBOX", "STARRED"],
          "internalDate": "1700000000000",
          "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
        }
        """
        let http = FakeGmailHTTPClient()
        http.enqueue(json: json)
        let endpoint = MessagesGetEndpoint(http: http)
        let result = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")
        XCTAssertEqual(result.message.isStarred, true)
    }

    func test_get_buildsURLWithFormatFull() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: sampleResponse())
        let endpoint = MessagesGetEndpoint(http: http)
        _ = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-9")

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(components.path, "/gmail/v1/users/me/messages/msg-9")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "format" })?.value, "full")
    }

    func test_get_returnsAttachmentsAsDomainEntities() async throws {
        // multipart/mixed: text/plain part + PDF attachment
        let json = """
        {
          "id": "msg-1",
          "threadId": "thr-1",
          "labelIds": ["INBOX"],
          "internalDate": "1700000000000",
          "payload": {
            "mimeType": "multipart/mixed",
            "headers": [
              {"name": "Subject", "value": "With attachment"}
            ],
            "body": {"size": 0},
            "parts": [
              {"mimeType": "text/plain", "headers": [], "body": {"size": 2, "data": "SGk"}},
              {
                "mimeType": "application/pdf",
                "filename": "report.pdf",
                "headers": [],
                "body": {"size": 1024, "attachmentId": "att-xyz"}
              }
            ]
          }
        }
        """
        let http = FakeGmailHTTPClient()
        http.enqueue(json: json)
        let endpoint = MessagesGetEndpoint(http: http)
        let result = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")

        XCTAssertEqual(result.attachments.count, 1)
        let a = result.attachments[0]
        XCTAssertEqual(a.id, AttachmentID("acc-1:msg-1:att-xyz"))
        XCTAssertEqual(a.messageId, MessageID("acc-1:msg-1"))
        XCTAssertEqual(a.gmailAttachmentId, "att-xyz")
        XCTAssertEqual(a.filename, "report.pdf")
        XCTAssertEqual(a.mimeType, "application/pdf")
        XCTAssertEqual(a.sizeBytes, 1024)
        XCTAssertNil(a.localPath)
    }

    func test_get_throwsParseFailedOnMissingPayload() async throws {
        // No payload at all.
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"id": "msg-1", "threadId": "thr-1"}""")
        let endpoint = MessagesGetEndpoint(http: http)

        do {
            _ = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")
            XCTFail()
        } catch let error as GmailError {
            guard case .parseFailed = error else { return XCTFail("got \(error)") }
        }
    }

    func test_get_throwsParseFailedOnMissingInternalDate() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "id": "msg-1", "threadId": "thr-1",
              "payload": {"mimeType": "text/plain", "headers": [], "body": {"size": 0}}
            }
            """)
        let endpoint = MessagesGetEndpoint(http: http)
        do {
            _ = try await endpoint.get(accessToken: "t", accountId: AccountID("acc-1"), gmailMessageId: "msg-1")
            XCTFail()
        } catch let error as GmailError {
            guard case .parseFailed = error else { return XCTFail("got \(error)") }
        }
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesGetEndpointTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesGetEndpointTests 2>&1 | tail -10
```
Expected: compile error.

- [ ] **Step 3: Implement MessagesGetEndpoint.swift**

```swift
import Foundation
import PigeonCore

public struct MessagesGetEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    public struct Result: Equatable, Sendable {
        public let message: Message
        public let attachments: [Attachment]
    }

    public func get(
        accessToken: String,
        accountId: AccountID,
        gmailMessageId: String
    ) async throws -> Result {
        var components = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/\(gmailMessageId)")!
        components.queryItems = [URLQueryItem(name: "format", value: "full")]
        let url = components.url!

        let (data, response) = try await http.get(url: url, accessToken: accessToken)
        try GmailHTTPDispatch.throwIfNotOK(response: response, data: data)

        let dto: GmailMessageDTO
        do {
            dto = try JSONDecoder().decode(GmailMessageDTO.self, from: data)
        } catch {
            throw GmailError.parseFailed(detail: "decode failed: \(error)")
        }

        guard let payload = dto.payload else {
            throw GmailError.parseFailed(detail: "missing payload for message \(gmailMessageId)")
        }
        guard let internalDateStr = dto.internalDate, let internalDateMs = Int64(internalDateStr) else {
            throw GmailError.parseFailed(detail: "missing or unparseable internalDate for message \(gmailMessageId)")
        }

        let parsed = try PayloadParser.parse(payload)
        let messageId = MessageID("\(accountId.rawValue):\(dto.id)")
        let labelSet = Set(dto.labelIds ?? [])

        let message = Message(
            id: messageId,
            accountId: accountId,
            threadId: ThreadID("\(accountId.rawValue):\(dto.threadId)"),
            gmailMessageId: dto.id,
            fromAddress: parsed.fromAddress,
            fromName: parsed.fromName,
            toAddresses: parsed.toAddresses,
            ccAddresses: parsed.ccAddresses,
            subject: parsed.subject,
            snippet: dto.snippet,
            bodyText: parsed.bodyText,
            bodyHtml: parsed.bodyHtml,
            receivedAt: Date(timeIntervalSince1970: TimeInterval(internalDateMs) / 1000),
            isRead: !labelSet.contains("UNREAD"),
            isStarred: labelSet.contains("STARRED"),
            rawSize: dto.sizeEstimate
        )

        let attachments = parsed.attachments.map { p in
            Attachment(
                id: AttachmentID("\(messageId.rawValue):\(p.gmailAttachmentId)"),
                messageId: messageId,
                gmailAttachmentId: p.gmailAttachmentId,
                filename: p.filename,
                mimeType: p.mimeType,
                sizeBytes: p.sizeBytes,
                localPath: nil
            )
        }

        return Result(message: message, attachments: attachments)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesGetEndpointTests 2>&1 | tail -10
```
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~30 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add MessagesGetEndpoint mapping wire shape to domain Message"
```

---

## Task 8: HistoryListEndpoint (users.history.list)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailHistoryDTO.swift`
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/HistoryListEndpoint.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/HistoryListEndpointTests.swift`

The history endpoint returns deltas since a `startHistoryId`. Each record is one of `messagesAdded`, `messagesDeleted`, `labelsAdded`, `labelsRemoved`. We translate into a typed `HistoryDelta` enum the sync engine can iterate over.

A 404 means the historyId is too old (Gmail expires history after ~7 days of inactivity). We map 404 → `GmailError.historyExpired` so the sync engine knows to do a full resync.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonGmail

final class HistoryListEndpointTests: XCTestCase {
    func test_list_parsesMessagesAdded() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "1000",
                  "messages": [{"id": "msg-1", "threadId": "thr-1"}],
                  "messagesAdded": [
                    {"message": {"id": "msg-1", "threadId": "thr-1", "labelIds": ["INBOX"]}}
                  ]
                }
              ],
              "historyId": "1001"
            }
            """)
        let endpoint = HistoryListEndpoint(http: http)

        let page = try await endpoint.list(accessToken: "t", startHistoryId: "999", pageToken: nil)

        XCTAssertEqual(page.historyId, "1001")
        XCTAssertEqual(page.deltas.count, 1)
        guard case .messageAdded(let id, let threadId, let labelIds) = page.deltas[0] else {
            return XCTFail("expected .messageAdded, got \(page.deltas[0])")
        }
        XCTAssertEqual(id, "msg-1")
        XCTAssertEqual(threadId, "thr-1")
        XCTAssertEqual(labelIds, ["INBOX"])
    }

    func test_list_parsesMessagesDeleted() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "1000",
                  "messagesDeleted": [
                    {"message": {"id": "msg-deleted", "threadId": "thr-x"}}
                  ]
                }
              ],
              "historyId": "1001"
            }
            """)
        let endpoint = HistoryListEndpoint(http: http)
        let page = try await endpoint.list(accessToken: "t", startHistoryId: "999", pageToken: nil)

        XCTAssertEqual(page.deltas.count, 1)
        guard case .messageDeleted(let id) = page.deltas[0] else { return XCTFail() }
        XCTAssertEqual(id, "msg-deleted")
    }

    func test_list_parsesLabelsAddedAndRemoved() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {
              "history": [
                {
                  "id": "1000",
                  "labelsAdded": [
                    {"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["STARRED"]}
                  ],
                  "labelsRemoved": [
                    {"message": {"id": "msg-1", "threadId": "thr-1"}, "labelIds": ["UNREAD"]}
                  ]
                }
              ],
              "historyId": "1001"
            }
            """)
        let endpoint = HistoryListEndpoint(http: http)
        let page = try await endpoint.list(accessToken: "t", startHistoryId: "999", pageToken: nil)

        XCTAssertEqual(page.deltas.count, 2)
        guard case .labelsAdded(let addedId, let added) = page.deltas[0] else { return XCTFail() }
        XCTAssertEqual(addedId, "msg-1")
        XCTAssertEqual(added, ["STARRED"])

        guard case .labelsRemoved(let removedId, let removed) = page.deltas[1] else { return XCTFail() }
        XCTAssertEqual(removedId, "msg-1")
        XCTAssertEqual(removed, ["UNREAD"])
    }

    func test_list_404_throwsHistoryExpired() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"error": {"code": 404, "message": "Requested entity was not found."}}""", status: 404)
        let endpoint = HistoryListEndpoint(http: http)

        do {
            _ = try await endpoint.list(accessToken: "t", startHistoryId: "old", pageToken: nil)
            XCTFail("expected throw")
        } catch let error as GmailError {
            guard case .historyExpired = error else { return XCTFail("expected .historyExpired, got \(error)") }
        }
    }

    func test_list_includesStartHistoryIdInURL() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"historyId": "1"}""")
        let endpoint = HistoryListEndpoint(http: http)
        _ = try await endpoint.list(accessToken: "t", startHistoryId: "12345", pageToken: nil)

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "startHistoryId" })?.value, "12345")
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/HistoryListEndpointTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter HistoryListEndpointTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement GmailHistoryDTO.swift**

```swift
import Foundation

struct GmailHistoryListDTO: Decodable {
    let history: [Record]?
    let historyId: String?
    let nextPageToken: String?

    struct Record: Decodable {
        let id: String
        let messages: [MessageRef]?
        let messagesAdded: [MessageAdded]?
        let messagesDeleted: [MessageDeleted]?
        let labelsAdded: [LabelChange]?
        let labelsRemoved: [LabelChange]?
    }

    struct MessageRef: Decodable {
        let id: String
        let threadId: String
    }

    struct MessageAdded: Decodable {
        let message: MessageRefWithLabels
    }

    struct MessageDeleted: Decodable {
        let message: MessageRef
    }

    struct LabelChange: Decodable {
        let message: MessageRef
        let labelIds: [String]
    }

    struct MessageRefWithLabels: Decodable {
        let id: String
        let threadId: String
        let labelIds: [String]?
    }
}
```

- [ ] **Step 4: Implement HistoryListEndpoint.swift**

```swift
import Foundation

public struct HistoryListEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    /// Typed history delta. `messageAdded` carries label IDs because Gmail
    /// includes them in the response and the sync engine needs them to seed
    /// the new message's labels without a separate fetch.
    public enum HistoryDelta: Equatable, Sendable {
        case messageAdded(id: String, threadId: String, labelIds: [String])
        case messageDeleted(id: String)
        case labelsAdded(messageId: String, labelIds: [String])
        case labelsRemoved(messageId: String, labelIds: [String])
    }

    public struct Page: Equatable, Sendable {
        public var deltas: [HistoryDelta]
        public var historyId: String?
        public var nextPageToken: String?
    }

    public func list(
        accessToken: String,
        startHistoryId: String,
        pageToken: String?
    ) async throws -> Page {
        var components = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/history")!
        var items: [URLQueryItem] = [URLQueryItem(name: "startHistoryId", value: startHistoryId)]
        if let pageToken = pageToken {
            items.append(URLQueryItem(name: "pageToken", value: pageToken))
        }
        components.queryItems = items
        let url = components.url!

        let (data, response) = try await http.get(url: url, accessToken: accessToken)

        // Special-case 404 → historyExpired (everything else goes through dispatch).
        if response.statusCode == 404 {
            throw GmailError.historyExpired
        }
        try GmailHTTPDispatch.throwIfNotOK(response: response, data: data)

        let parsed: GmailHistoryListDTO
        do {
            parsed = try JSONDecoder().decode(GmailHistoryListDTO.self, from: data)
        } catch {
            throw GmailError.parseFailed(detail: "\(error)")
        }

        var deltas: [HistoryDelta] = []
        for record in parsed.history ?? [] {
            for add in record.messagesAdded ?? [] {
                deltas.append(.messageAdded(
                    id: add.message.id,
                    threadId: add.message.threadId,
                    labelIds: add.message.labelIds ?? []
                ))
            }
            for del in record.messagesDeleted ?? [] {
                deltas.append(.messageDeleted(id: del.message.id))
            }
            for added in record.labelsAdded ?? [] {
                deltas.append(.labelsAdded(messageId: added.message.id, labelIds: added.labelIds))
            }
            for removed in record.labelsRemoved ?? [] {
                deltas.append(.labelsRemoved(messageId: removed.message.id, labelIds: removed.labelIds))
            }
        }

        return Page(deltas: deltas, historyId: parsed.historyId, nextPageToken: parsed.nextPageToken)
    }
}
```

- [ ] **Step 5: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter HistoryListEndpointTests 2>&1 | tail -10
```
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 6: Verify full suite (~35 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 7: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add HistoryListEndpoint with typed deltas and historyExpired mapping"
```

---

## Task 9: MessagesModifyEndpoint (mark as read)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesModifyEndpoint.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesModifyEndpointTests.swift`

Used to add/remove label IDs on a message. The MVP uses this to remove `UNREAD` when a thread is opened.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonGmail

final class MessagesModifyEndpointTests: XCTestCase {
    func test_modify_postsExpectedBody() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"id": "msg-1", "threadId": "thr-1", "labelIds": ["INBOX"]}""")
        let endpoint = MessagesModifyEndpoint(http: http)

        try await endpoint.modify(
            accessToken: "t",
            gmailMessageId: "msg-1",
            addLabelIds: ["STARRED"],
            removeLabelIds: ["UNREAD"]
        )

        guard case .post(let url, _, let body) = http.requests.first else {
            return XCTFail("expected POST")
        }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/msg-1/modify")!)

        struct Body: Decodable {
            let addLabelIds: [String]?
            let removeLabelIds: [String]?
        }
        let parsedBody = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertEqual(parsedBody.addLabelIds, ["STARRED"])
        XCTAssertEqual(parsedBody.removeLabelIds, ["UNREAD"])
    }

    func test_modify_omitsEmptyArrays() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"id": "msg-1"}""")
        let endpoint = MessagesModifyEndpoint(http: http)

        try await endpoint.modify(
            accessToken: "t",
            gmailMessageId: "msg-1",
            addLabelIds: [],
            removeLabelIds: ["UNREAD"]
        )

        guard case .post(_, _, let body) = http.requests.first else { return XCTFail() }
        struct Body: Decodable {
            let addLabelIds: [String]?
            let removeLabelIds: [String]?
        }
        let parsedBody = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertNil(parsedBody.addLabelIds)
        XCTAssertEqual(parsedBody.removeLabelIds, ["UNREAD"])
    }

    func test_modify_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{}""", status: 401)
        let endpoint = MessagesModifyEndpoint(http: http)
        do {
            try await endpoint.modify(accessToken: "x", gmailMessageId: "msg-1", addLabelIds: [], removeLabelIds: ["UNREAD"])
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesModifyEndpointTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesModifyEndpointTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement MessagesModifyEndpoint.swift**

```swift
import Foundation

public struct MessagesModifyEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    public func modify(
        accessToken: String,
        gmailMessageId: String,
        addLabelIds: [String],
        removeLabelIds: [String]
    ) async throws {
        let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/\(gmailMessageId)/modify")!

        struct Body: Encodable {
            let addLabelIds: [String]?
            let removeLabelIds: [String]?
        }
        let body = Body(
            addLabelIds: addLabelIds.isEmpty ? nil : addLabelIds,
            removeLabelIds: removeLabelIds.isEmpty ? nil : removeLabelIds
        )
        let jsonBody = try JSONEncoder().encode(body)

        let (data, response) = try await http.post(url: url, accessToken: accessToken, jsonBody: jsonBody)
        try GmailHTTPDispatch.throwIfNotOK(response: response, data: data)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesModifyEndpointTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~38 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add MessagesModifyEndpoint for label add/remove"
```

---

## Task 10: MIMEBuilder for replies

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/MIMEBuilder.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/MIMEBuilderTests.swift`

Builds an RFC 5322 message ready for `users.messages.send`. Plain text only (MVP). Threading headers (`In-Reply-To`, `References`) make Gmail attach the reply to the original thread.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonGmail

final class MIMEBuilderTests: XCTestCase {
    func test_buildReply_includesRequiredHeaders() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["sender@example.com"],
            cc: [],
            subject: "Re: Hello",
            inReplyToMessageId: "<original-1@gmail.com>",
            references: ["<original-1@gmail.com>"],
            body: "Hi back"
        )

        XCTAssertTrue(mime.contains("From: me@gmail.com\r\n"))
        XCTAssertTrue(mime.contains("To: sender@example.com\r\n"))
        XCTAssertTrue(mime.contains("Subject: Re: Hello\r\n"))
        XCTAssertTrue(mime.contains("In-Reply-To: <original-1@gmail.com>\r\n"))
        XCTAssertTrue(mime.contains("References: <original-1@gmail.com>\r\n"))
        XCTAssertTrue(mime.contains("Content-Type: text/plain; charset=utf-8\r\n"))
        XCTAssertTrue(mime.contains("Content-Transfer-Encoding: 7bit\r\n"))
        XCTAssertTrue(mime.hasSuffix("\r\n\r\nHi back"))
    }

    func test_buildReply_joinsToAddressesWithComma() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com", "b@x.com"],
            cc: [],
            subject: "Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            body: ""
        )
        XCTAssertTrue(mime.contains("To: a@x.com, b@x.com\r\n"))
    }

    func test_buildReply_includesCcWhenProvided() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com"],
            cc: ["c@x.com", "d@x.com"],
            subject: "Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            body: "body"
        )
        XCTAssertTrue(mime.contains("Cc: c@x.com, d@x.com\r\n"))
    }

    func test_buildReply_omitsCcHeaderWhenEmpty() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com"],
            cc: [],
            subject: "Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            body: "body"
        )
        XCTAssertFalse(mime.contains("Cc:"))
    }

    func test_buildReply_joinsMultipleReferencesWithSpaces() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com"],
            cc: [],
            subject: "Hi",
            inReplyToMessageId: "<m2@x>",
            references: ["<m1@x>", "<m2@x>"],
            body: "body"
        )
        XCTAssertTrue(mime.contains("References: <m1@x> <m2@x>\r\n"))
    }

    func test_encodeBase64URL_returnsValidBase64Url() throws {
        let mime = "From: a\r\n\r\nbody"
        let encoded = MIMEBuilder.encodeBase64URL(mime)
        XCTAssertFalse(encoded.contains("="))
        XCTAssertFalse(encoded.contains("+"))
        XCTAssertFalse(encoded.contains("/"))
        XCTAssertFalse(encoded.isEmpty)
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/MIMEBuilderTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter MIMEBuilderTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement MIMEBuilder.swift**

```swift
import Foundation

/// Builds RFC 5322 messages for `users.messages.send`. Plain text only in MVP.
public enum MIMEBuilder {
    /// Build a reply message. Caller is responsible for any subject `Re:`
    /// prefixing (we just emit what's given).
    public static func buildReply(
        from: String,
        to: [String],
        cc: [String],
        subject: String,
        inReplyToMessageId: String,
        references: [String],
        body: String
    ) throws -> String {
        var lines: [String] = [
            "From: \(from)",
            "To: \(to.joined(separator: ", "))"
        ]
        if !cc.isEmpty {
            lines.append("Cc: \(cc.joined(separator: ", "))")
        }
        lines.append("Subject: \(subject)")
        lines.append("In-Reply-To: \(inReplyToMessageId)")
        lines.append("References: \(references.joined(separator: " "))")
        lines.append("Content-Type: text/plain; charset=utf-8")
        lines.append("Content-Transfer-Encoding: 7bit")
        let header = lines.joined(separator: "\r\n")
        return header + "\r\n\r\n" + body
    }

    /// Encode a UTF-8 string as base64url without padding.
    /// Gmail's `users.messages.send` expects the raw message in this form.
    public static func encodeBase64URL(_ input: String) -> String {
        let data = Data(input.utf8)
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter MIMEBuilderTests 2>&1 | tail -10
```
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~44 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add MIMEBuilder for plain-text reply construction"
```

---

## Task 11: MessagesSendEndpoint (users.messages.send)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesSendEndpoint.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesSendEndpointTests.swift`

Sends a previously built MIME message. Gmail returns the newly created message; we surface its id + threadId + labelIds so the sync engine can upsert it locally without an extra `get` round-trip.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonGmail

final class MessagesSendEndpointTests: XCTestCase {
    func test_send_postsBase64UrlEncodedRaw() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """
            {"id": "msg-sent-1", "threadId": "thr-9", "labelIds": ["SENT"]}
            """)
        let endpoint = MessagesSendEndpoint(http: http)

        let mime = "From: me@x\r\nTo: you@x\r\n\r\nHi"
        let result = try await endpoint.send(
            accessToken: "t",
            rawMime: mime,
            threadId: "thr-9"
        )

        XCTAssertEqual(result.id, "msg-sent-1")
        XCTAssertEqual(result.threadId, "thr-9")
        XCTAssertEqual(result.labelIds, ["SENT"])

        guard case .post(let url, _, let body) = http.requests.first else {
            return XCTFail("expected POST")
        }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/send")!)

        struct Body: Decodable {
            let raw: String
            let threadId: String?
        }
        let parsed = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertEqual(parsed.threadId, "thr-9")
        XCTAssertEqual(parsed.raw, MIMEBuilder.encodeBase64URL(mime))
    }

    func test_send_omitsThreadIdWhenNil() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"id": "msg-1", "threadId": "thr-1", "labelIds": ["SENT"]}""")
        let endpoint = MessagesSendEndpoint(http: http)

        _ = try await endpoint.send(accessToken: "t", rawMime: "x", threadId: nil)

        guard case .post(_, _, let body) = http.requests.first else { return XCTFail() }
        struct Body: Decodable {
            let raw: String
            let threadId: String?
        }
        let parsed = try JSONDecoder().decode(Body.self, from: body)
        XCTAssertNil(parsed.threadId)
    }

    func test_send_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{}""", status: 401)
        let endpoint = MessagesSendEndpoint(http: http)
        do {
            _ = try await endpoint.send(accessToken: "x", rawMime: "x", threadId: nil)
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/MessagesSendEndpointTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesSendEndpointTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement MessagesSendEndpoint.swift**

```swift
import Foundation

public struct MessagesSendEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    public struct SendResult: Equatable, Sendable {
        public let id: String
        public let threadId: String
        public let labelIds: [String]
    }

    public func send(
        accessToken: String,
        rawMime: String,
        threadId: String?
    ) async throws -> SendResult {
        let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/send")!

        struct Body: Encodable {
            let raw: String
            let threadId: String?
        }
        let body = Body(raw: MIMEBuilder.encodeBase64URL(rawMime), threadId: threadId)
        let jsonBody = try JSONEncoder().encode(body)

        let (data, response) = try await http.post(url: url, accessToken: accessToken, jsonBody: jsonBody)
        try GmailHTTPDispatch.throwIfNotOK(response: response, data: data)

        struct ResponseDTO: Decodable {
            let id: String
            let threadId: String
            let labelIds: [String]?
        }
        do {
            let parsed = try JSONDecoder().decode(ResponseDTO.self, from: data)
            return SendResult(id: parsed.id, threadId: parsed.threadId, labelIds: parsed.labelIds ?? [])
        } catch {
            throw GmailError.parseFailed(detail: "\(error)")
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter MessagesSendEndpointTests 2>&1 | tail -10
```
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~47 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add MessagesSendEndpoint with base64url-encoded raw MIME"
```

---

## Task 12: AttachmentsGetEndpoint (download attachment bytes)

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/AttachmentsGetEndpoint.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/AttachmentsGetEndpointTests.swift`

Returns the raw decoded bytes for an attachment. The wire format is base64url-encoded; we decode here so the UI just receives `Data`.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonGmail

final class AttachmentsGetEndpointTests: XCTestCase {
    func test_get_returnsDecodedBytes() async throws {
        // "Hello PDF" base64url = "SGVsbG8gUERG"
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"size": 9, "data": "SGVsbG8gUERG"}""")
        let endpoint = AttachmentsGetEndpoint(http: http)

        let data = try await endpoint.get(
            accessToken: "t",
            gmailMessageId: "msg-1",
            gmailAttachmentId: "att-xyz"
        )

        XCTAssertEqual(String(data: data, encoding: .utf8), "Hello PDF")
    }

    func test_get_buildsCorrectURL() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"size": 0, "data": ""}""")
        let endpoint = AttachmentsGetEndpoint(http: http)
        _ = try await endpoint.get(accessToken: "t", gmailMessageId: "msg-1", gmailAttachmentId: "att-x")

        guard case .get(let url, _) = http.requests.first else { return XCTFail() }
        XCTAssertEqual(url, URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/msg-1/attachments/att-x")!)
    }

    func test_get_throwsParseFailedOnMissingData() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"size": 0}""")
        let endpoint = AttachmentsGetEndpoint(http: http)

        do {
            _ = try await endpoint.get(accessToken: "t", gmailMessageId: "msg-1", gmailAttachmentId: "att-x")
            XCTFail()
        } catch let error as GmailError {
            guard case .parseFailed = error else { return XCTFail() }
        }
    }

    func test_get_throwsOn401() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{}""", status: 401)
        let endpoint = AttachmentsGetEndpoint(http: http)
        do {
            _ = try await endpoint.get(accessToken: "x", gmailMessageId: "msg-1", gmailAttachmentId: "att-x")
            XCTFail()
        } catch let error as GmailError {
            guard case .unauthorized = error else { return XCTFail() }
        }
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/AttachmentsGetEndpointTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter AttachmentsGetEndpointTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement AttachmentsGetEndpoint.swift**

```swift
import Foundation

public struct AttachmentsGetEndpoint: Sendable {
    private let http: any GmailHTTPClient

    public init(http: any GmailHTTPClient) {
        self.http = http
    }

    public func get(
        accessToken: String,
        gmailMessageId: String,
        gmailAttachmentId: String
    ) async throws -> Data {
        let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/\(gmailMessageId)/attachments/\(gmailAttachmentId)")!

        let (responseData, response) = try await http.get(url: url, accessToken: accessToken)
        try GmailHTTPDispatch.throwIfNotOK(response: response, data: responseData)

        struct ResponseDTO: Decodable {
            let size: Int
            let data: String?
        }
        let parsed: ResponseDTO
        do {
            parsed = try JSONDecoder().decode(ResponseDTO.self, from: responseData)
        } catch {
            throw GmailError.parseFailed(detail: "\(error)")
        }
        guard let raw = parsed.data else {
            throw GmailError.parseFailed(detail: "missing data in attachment response")
        }
        guard let decoded = Self.decodeBase64URL(raw) else {
            throw GmailError.parseFailed(detail: "could not base64url-decode attachment payload")
        }
        return decoded
    }

    /// Decode base64url-encoded data (no padding) → `Data`.
    private static func decodeBase64URL(_ encoded: String) -> Data? {
        var s = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder > 0 {
            s.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: s)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter AttachmentsGetEndpointTests 2>&1 | tail -10
```
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~51 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add AttachmentsGetEndpoint returning decoded bytes"
```

---

## Task 13: GmailClient facade

**Files:**
- Create: `Packages/PigeonGmail/Sources/PigeonGmail/GmailClient.swift`
- Create: `Packages/PigeonGmail/Tests/PigeonGmailTests/GmailClientTests.swift`

A thin facade that owns one instance of each endpoint and exposes them through a single object. PigeonSync (Plan E) will construct one `GmailClient` per account and call into it.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import PigeonGmail

final class GmailClientTests: XCTestCase {
    func test_init_exposesAllEndpoints() {
        let http = FakeGmailHTTPClient()
        let client = GmailClient(http: http)
        // Smoke test: each endpoint accessor is non-nil and reachable.
        // (The endpoints themselves are struct values, so we just check we can name them.)
        _ = client.labels
        _ = client.messagesList
        _ = client.messagesGet
        _ = client.messagesModify
        _ = client.messagesSend
        _ = client.historyList
        _ = client.attachmentsGet
        XCTAssertTrue(true)
    }

    func test_facade_dispatchesThroughGivenHTTPClient() async throws {
        let http = FakeGmailHTTPClient()
        http.enqueue(json: """{"labels": []}""")
        let client = GmailClient(http: http)

        _ = try await client.labels.list(accessToken: "t", accountId: .init("acc-1"))

        XCTAssertEqual(http.requests.count, 1)
    }
}
```

Save as `Packages/PigeonGmail/Tests/PigeonGmailTests/GmailClientTests.swift`.

- [ ] **Step 2: Run tests to verify failure**

```bash
swift test --package-path Packages/PigeonGmail --filter GmailClientTests 2>&1 | tail -10
```

- [ ] **Step 3: Implement GmailClient.swift**

```swift
import Foundation

/// Public facade composing every Gmail endpoint Pigeon uses.
/// PigeonSync (Plan E) constructs one `GmailClient` per account.
public struct GmailClient: Sendable {
    public let labels: LabelsEndpoint
    public let messagesList: MessagesListEndpoint
    public let messagesGet: MessagesGetEndpoint
    public let messagesModify: MessagesModifyEndpoint
    public let messagesSend: MessagesSendEndpoint
    public let historyList: HistoryListEndpoint
    public let attachmentsGet: AttachmentsGetEndpoint

    public init(http: any GmailHTTPClient) {
        self.labels = LabelsEndpoint(http: http)
        self.messagesList = MessagesListEndpoint(http: http)
        self.messagesGet = MessagesGetEndpoint(http: http)
        self.messagesModify = MessagesModifyEndpoint(http: http)
        self.messagesSend = MessagesSendEndpoint(http: http)
        self.historyList = HistoryListEndpoint(http: http)
        self.attachmentsGet = AttachmentsGetEndpoint(http: http)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
swift test --package-path Packages/PigeonGmail --filter GmailClientTests 2>&1 | tail -10
```
Expected: `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Verify full suite (~53 tests)**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -3
```

- [ ] **Step 6: Commit**

```bash
git add Packages/PigeonGmail
git commit -m "gmail: add GmailClient facade composing all endpoints"
```

---

## Task 14: Final verification — full suite + app build + inventory

**Files:** none modified.

- [ ] **Step 1: Run the full PigeonGmail test suite**

```bash
swift test --package-path Packages/PigeonGmail 2>&1 | tail -10
```
Expected: ~53 tests, 0 failures.

- [ ] **Step 2: Verify the app still builds**

```bash
xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -configuration Debug build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Inventory check**

```bash
for f in \
  Packages/PigeonGmail/Sources/PigeonGmail/GmailError.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/GmailHTTPClient.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/MIMEBuilder.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/GmailClient.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailLabelDTO.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageDTO.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailMessageListDTO.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/DTOs/GmailHistoryDTO.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Payload/PayloadParser.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/LabelsEndpoint.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesListEndpoint.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesGetEndpoint.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesModifyEndpoint.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/MessagesSendEndpoint.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/HistoryListEndpoint.swift \
  Packages/PigeonGmail/Sources/PigeonGmail/Endpoints/AttachmentsGetEndpoint.swift \
  Packages/PigeonGmail/Tests/PigeonGmailTests/Helpers/FakeGmailHTTPClient.swift; do
  test -f "$f" && echo "OK $f" || echo "MISSING $f"
done
```
Expected: 17 lines of `OK ...`.

- [ ] **Step 4: Confirm placeholder removed**

```bash
test ! -f Packages/PigeonGmail/Sources/PigeonGmail/_PigeonGmail.swift && echo "OK source placeholder gone" || echo "FAIL"
test ! -f Packages/PigeonGmail/Tests/PigeonGmailTests/_PigeonGmailTests.swift && echo "OK test placeholder gone" || echo "FAIL"
```

- [ ] **Step 5: Verify working tree is clean**

```bash
git status --porcelain
```
Expected: empty.

- [ ] **Step 6: Report back**

Report: "Plan D complete. PigeonGmail has full REST + History API + MIME builder coverage across ~53 tests with FakeGmailHTTPClient. Ready for Plan E (PigeonSync)."

---

## Self-Review Notes

- **Spec §7 coverage:** Every endpoint listed in spec §7's table is implemented (labels.list → Task 3; messages.list → Task 6; messages.get → Task 7; history.list → Task 8; messages.modify → Task 9; messages.send → Task 11; attachments.get → Task 12). Profile is intentionally not in PigeonGmail — PigeonAuth's `GmailProfileClient` handles it (Plan C). Batch get is deliberately deferred; Plan E will issue sequential gets until proven too slow.
- **Spec §8 sync requirements:** PigeonGmail provides the API surface §8 consumes. Typed `HistoryListEndpoint.HistoryDelta` makes the sync engine's delta application straightforward. The 404 → `GmailError.historyExpired` mapping is what lets §8's "historyId expired → fall back to full sync" rule fire.
- **Spec §10 errors:** `GmailError` conforms to `PigeonError` with recovery actions matching the spec's surfacing rules: `.retry` for transient (http/rate-limited/unauthorized — though 401 specifically signals a refresh up the stack), `nil` for parse failures (programmer error), `.openSettings` for configuration issues.
- **Spec §11 testing:** every endpoint test uses `FakeGmailHTTPClient` with inline JSON fixtures. No live API calls. PayloadParser gets 8 focused tests covering the recursive payload tree, multipart cases, attachments, base64url decoding, header parsing (including display-name extraction).
- **Type consistency:** Every endpoint returns either a domain type from PigeonCore (`Label`, `Message`, `Attachment`) or a Plan-D-defined value type (`MessagesListEndpoint.Page`, `HistoryListEndpoint.HistoryDelta`). DTO types are internal and never leak past their endpoint.
- **Sendable hygiene:** All endpoint structs and the facade are `Sendable`. `FakeGmailHTTPClient` is `@unchecked Sendable` with `NSLock.withLock` (established pattern). If GRDB-style preconcurrency imports are needed, apply per file.
- **Security non-negotiables:** access tokens flow through method arguments only (never stored in any endpoint struct). No tokens are logged. No bodies of received messages or attachments are logged. The body of `messages.modify` is JSON of label IDs only.
- **Things deliberately deferred:** batch message-get (would need a multipart request — defer until profiled), Cloud Pub/Sub push (not in MVP), threads.get (we use messages.get since the sync engine fetches per-message anyway), drafts (no draft persistence in MVP per spec §2).
- **No placeholders:** scanned for TBD/TODO — none present.
- **The one known fragility:** `MessagesGetEndpoint`'s `isRead` is derived as "labels do not contain UNREAD". If Gmail ever changes how unread is signaled, this becomes a bug. Acceptable for MVP because the unread semantics have been stable for a decade.
