import Foundation
import PigeonCore

extension Notification.Name {
    /// Posted by PigeonSync after an incremental sync that delivered at least
    /// one new message. The `userInfo[SyncEvents.payloadKey]` is a `NewMessagesArrived`.
    public static let pigeonNewMessagesArrived = Notification.Name("com.verswyvel.pigeon.newMessagesArrived")

    /// Posted by the app target after an account is added/removed or its
    /// labels change (e.g. after an initial sync writes labels). UI layers
    /// that pull lazily from repositories should re-fetch on this signal.
    public static let pigeonAccountListChanged = Notification.Name("com.verswyvel.pigeon.accountListChanged")
}

/// Payload for `.pigeonNewMessagesArrived`. Carries which account and which
/// message IDs landed so the app-layer notifier can decide whether to show
/// a banner.
public struct NewMessagesArrived: Sendable {
    public let accountId: AccountID
    public let messageIds: [MessageID]

    public init(accountId: AccountID, messageIds: [MessageID]) {
        self.accountId = accountId
        self.messageIds = messageIds
    }
}

public enum SyncEvents {
    /// userInfo key used when posting `.pigeonNewMessagesArrived`.
    public static let payloadKey = "payload"

    public static func postNewMessages(
        _ payload: NewMessagesArrived,
        in center: NotificationCenter = .default
    ) {
        center.post(
            name: .pigeonNewMessagesArrived,
            object: nil,
            userInfo: [payloadKey: payload]
        )
    }
}
