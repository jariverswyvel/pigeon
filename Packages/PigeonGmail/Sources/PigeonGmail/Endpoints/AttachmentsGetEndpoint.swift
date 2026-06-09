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
