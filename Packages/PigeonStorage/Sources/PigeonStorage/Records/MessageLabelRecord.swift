import Foundation
@preconcurrency import GRDB

struct MessageLabelRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "message_labels"

    var messageId: String
    var labelId: String

    enum CodingKeys: String, CodingKey {
        case messageId = "message_id"
        case labelId = "label_id"
    }
}
