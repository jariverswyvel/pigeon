import Foundation

/// Public facade composing every Gmail endpoint Pigeon uses.
/// PigeonSync (Plan E) constructs one `GmailClient` per account.
public struct GmailClient: Sendable {
    public let labels: LabelsEndpoint
    public let messagesList: MessagesListEndpoint
    public let messagesGet: MessagesGetEndpoint
    public let messagesModify: MessagesModifyEndpoint
    public let messagesSend: MessagesSendEndpoint
    public let historyList: HistoryListEndpoint
    public let attachmentsGet: AttachmentsGetEndpoint

    public init(http: any GmailHTTPClient) {
        self.labels = LabelsEndpoint(http: http)
        self.messagesList = MessagesListEndpoint(http: http)
        self.messagesGet = MessagesGetEndpoint(http: http)
        self.messagesModify = MessagesModifyEndpoint(http: http)
        self.messagesSend = MessagesSendEndpoint(http: http)
        self.historyList = HistoryListEndpoint(http: http)
        self.attachmentsGet = AttachmentsGetEndpoint(http: http)
    }
}
