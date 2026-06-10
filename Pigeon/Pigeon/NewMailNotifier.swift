import Foundation
import UserNotifications
import PigeonCore
import PigeonSync

/// Subscribes to `.pigeonNewMessagesArrived` and posts banner notifications.
/// Owned by the app target; created in `PigeonApp.init`.
@MainActor
final class NewMailNotifier {
    nonisolated(unsafe) private var observer: NSObjectProtocol?

    init() {
        Task {
            // Request authorization on first launch (no-op if already granted).
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }

        observer = NotificationCenter.default.addObserver(
            forName: .pigeonNewMessagesArrived,
            object: nil,
            queue: .main
        ) { notification in
            guard let payload = notification.userInfo?[SyncEvents.payloadKey] as? NewMessagesArrived else {
                return
            }
            Task { @MainActor in
                Self.postBanner(for: payload)
            }
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private static func postBanner(for payload: NewMessagesArrived) {
        let content = UNMutableNotificationContent()
        let count = payload.messageIds.count
        content.title = count == 1 ? "New message" : "\(count) new messages"
        content.body = "in \(payload.accountId.rawValue)"

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
