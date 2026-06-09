import Foundation
@testable import PigeonAuth

/// Records every request and returns canned responses in order.
/// Use from any test that needs to exercise HTTP-dependent code without network.
final class FakeHTTPClient: HTTPClient, @unchecked Sendable {
    enum Recorded: Equatable {
        case post(url: URL, formBody: [String: String], headers: [String: String])
        case get(url: URL, headers: [String: String])
    }

    /// Canned responses are consumed in FIFO order.
    /// Each entry is the response to return for the next request.
    var responses: [(Data, HTTPURLResponse)] = []

    /// All requests issued, in order.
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
        lock.lock()
        responses.append((data, response))
        lock.unlock()
    }

    func enqueueRaw(_ data: Data, status: Int = 200, url: URL = URL(string: "https://example.com")!) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        lock.lock()
        responses.append((data, response))
        lock.unlock()
    }

    func post(
        url: URL,
        formBody: [String: String],
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse) {
        let next = lock.withLock { () -> (Data, HTTPURLResponse) in
            requests.append(.post(url: url, formBody: formBody, headers: headers))
            precondition(!responses.isEmpty, "FakeHTTPClient ran out of canned responses for POST \(url)")
            return responses.removeFirst()
        }
        return next
    }

    func get(
        url: URL,
        headers: [String: String]
    ) async throws -> (Data, HTTPURLResponse) {
        let next = lock.withLock { () -> (Data, HTTPURLResponse) in
            requests.append(.get(url: url, headers: headers))
            precondition(!responses.isEmpty, "FakeHTTPClient ran out of canned responses for GET \(url)")
            return responses.removeFirst()
        }
        return next
    }
}
