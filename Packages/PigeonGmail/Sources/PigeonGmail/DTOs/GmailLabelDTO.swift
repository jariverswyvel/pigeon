import Foundation

struct GmailLabelDTO: Decodable {
    let id: String
    let name: String
    let type: String  // "system" or "user"
}

struct GmailLabelsListResponse: Decodable {
    let labels: [GmailLabelDTO]
}
