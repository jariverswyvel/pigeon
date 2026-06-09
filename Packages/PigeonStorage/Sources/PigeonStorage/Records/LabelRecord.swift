import Foundation
@preconcurrency import GRDB
import PigeonCore

struct LabelRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "labels"

    var id: String
    var accountId: String
    var gmailLabelId: String
    var name: String
    var type: String

    enum CodingKeys: String, CodingKey {
        case id
        case accountId = "account_id"
        case gmailLabelId = "gmail_label_id"
        case name
        case type
    }

    init(from label: Label) {
        self.id = label.id.rawValue
        self.accountId = label.accountId.rawValue
        self.gmailLabelId = label.gmailLabelId
        self.name = label.name
        self.type = label.type.rawValue
    }

    func toDomain() -> Label {
        Label(
            id: LabelID(id),
            accountId: AccountID(accountId),
            gmailLabelId: gmailLabelId,
            name: name,
            type: Label.LabelType(rawValue: type) ?? .user
        )
    }
}
