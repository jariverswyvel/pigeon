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
