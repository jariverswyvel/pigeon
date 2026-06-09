import Foundation

/// Fetches `users.getProfile` from Gmail. Returns the email + historyId we
/// need to create a Pigeon `Account` row.
public struct GmailProfileClient: Sendable {
    private let http: any HTTPClient

    public init(http: any HTTPClient) {
        self.http = http
    }

    public func getProfile(accessToken: String) async throws -> AccountInfo {
        let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!
        let (data, response) = try await http.get(
            url: url,
            headers: ["Authorization": "Bearer \(accessToken)"]
        )

        guard response.statusCode == 200 else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw AuthError.profileFetchFailed(status: response.statusCode, body: bodyText)
        }

        let parsed = try JSONDecoder().decode(ProfileResponse.self, from: data)
        return AccountInfo(email: parsed.emailAddress, historyId: parsed.historyId)
    }

    private struct ProfileResponse: Decodable {
        let emailAddress: String
        let historyId: String
    }
}
