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
