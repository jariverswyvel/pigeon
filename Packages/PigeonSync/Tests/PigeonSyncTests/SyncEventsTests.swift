import XCTest
import PigeonCore
@testable import PigeonSync

final class SyncEventsTests: XCTestCase {
    func test_post_deliversPayloadToObserver() async {
        let center = NotificationCenter()
        let payload = NewMessagesArrived(
            accountId: AccountID("acc-1"),
            messageIds: [MessageID("acc-1:m-1"), MessageID("acc-1:m-2")]
        )

        let received = await withCheckedContinuation { (continuation: CheckedContinuation<NewMessagesArrived?, Never>) in
            let observer = center.addObserver(
                forName: .pigeonNewMessagesArrived,
                object: nil,
                queue: nil
            ) { notification in
                let payload = notification.userInfo?[SyncEvents.payloadKey] as? NewMessagesArrived
                continuation.resume(returning: payload)
            }
            SyncEvents.postNewMessages(payload, in: center)
            _ = observer  // keep alive until callback runs
        }

        XCTAssertEqual(received?.accountId, AccountID("acc-1"))
        XCTAssertEqual(received?.messageIds.count, 2)
    }

    func test_notificationNameIsStable() {
        // Persisted/observed string — changing breaks observers in App target.
        XCTAssertEqual(Notification.Name.pigeonNewMessagesArrived.rawValue, "com.verswyvel.pigeon.newMessagesArrived")
    }

    func test_payloadKeyIsStable() {
        XCTAssertEqual(SyncEvents.payloadKey, "payload")
    }
}
