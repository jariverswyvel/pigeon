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
