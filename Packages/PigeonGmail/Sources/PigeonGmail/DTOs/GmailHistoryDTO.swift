import Foundation

struct GmailHistoryListDTO: Decodable {
    let history: [Record]?
    let historyId: String?
    let nextPageToken: String?

    struct Record: Decodable {
        let id: String
        let messages: [MessageRef]?
        let messagesAdded: [MessageAdded]?
        let messagesDeleted: [MessageDeleted]?
        let labelsAdded: [LabelChange]?
        let labelsRemoved: [LabelChange]?
    }

    struct MessageRef: Decodable {
        let id: String
        let threadId: String
    }

    struct MessageAdded: Decodable {
        let message: MessageRefWithLabels
    }

    struct MessageDeleted: Decodable {
        let message: MessageRef
    }

    struct LabelChange: Decodable {
        let message: MessageRef
        let labelIds: [String]
    }

    struct MessageRefWithLabels: Decodable {
        let id: String
        let threadId: String
        let labelIds: [String]?
    }
}
