import Foundation

/// The `users.messages.list` wire shape.
struct GmailMessageListDTO: Decodable {
    let messages: [Reference]?
    let nextPageToken: String?
    let resultSizeEstimate: Int?

    struct Reference: Decodable {
        let id: String
        let threadId: String
    }
}
