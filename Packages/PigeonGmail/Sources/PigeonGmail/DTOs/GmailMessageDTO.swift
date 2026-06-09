import Foundation

/// The raw `users.messages.get` (format=full) wire shape.
/// Contains a recursive `Payload` tree that PayloadParser walks.
struct GmailMessageDTO: Decodable {
    let id: String
    let threadId: String
    let labelIds: [String]?
    let snippet: String?
    let historyId: String?
    let internalDate: String?    // milliseconds since epoch, as a STRING
    let sizeEstimate: Int?
    let payload: Payload?

    struct Payload: Decodable {
        let partId: String?
        let mimeType: String?
        let filename: String?
        let headers: [Header]?
        let body: Body?
        let parts: [Payload]?    // recursive

        struct Header: Decodable {
            let name: String
            let value: String
        }

        struct Body: Decodable {
            let size: Int?
            let data: String?            // base64url-encoded
            let attachmentId: String?    // present when body is an attachment
        }
    }
}
