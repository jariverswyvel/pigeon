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
