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
