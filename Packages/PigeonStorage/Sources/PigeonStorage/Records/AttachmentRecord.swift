import Foundation
@preconcurrency import GRDB
import PigeonCore

struct AttachmentRecord: FetchableRecord, PersistableRecord, Codable {
    static let databaseTableName = "attachments"

    var id: String
    var messageId: String
    var gmailAttachmentId: String
    var filename: String?
    var mimeType: String?
    var sizeBytes: Int?
    var localPath: String?

    enum CodingKeys: String, CodingKey {
        case id
        case messageId = "message_id"
        case gmailAttachmentId = "gmail_attachment_id"
        case filename
        case mimeType = "mime_type"
        case sizeBytes = "size_bytes"
        case localPath = "local_path"
    }

    init(from attachment: Attachment) {
        self.id = attachment.id.rawValue
        self.messageId = attachment.messageId.rawValue
        self.gmailAttachmentId = attachment.gmailAttachmentId
        self.filename = attachment.filename
        self.mimeType = attachment.mimeType
        self.sizeBytes = attachment.sizeBytes
        self.localPath = attachment.localPath
    }

    func toDomain() -> Attachment {
        Attachment(
            id: AttachmentID(id),
            messageId: MessageID(messageId),
            gmailAttachmentId: gmailAttachmentId,
            filename: filename,
            mimeType: mimeType,
            sizeBytes: sizeBytes,
            localPath: localPath
        )
    }
}
