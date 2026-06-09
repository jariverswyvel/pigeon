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
