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
