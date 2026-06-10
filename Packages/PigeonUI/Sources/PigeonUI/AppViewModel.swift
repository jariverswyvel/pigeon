import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class AppViewModel {
    public var selectedAccountId: AccountID?
    public var selectedLabelId: LabelID?
    public var selectedThreadId: ThreadID?

    public init() {}

    public func selectAccount(_ accountId: AccountID) {
        selectedAccountId = accountId
        selectedLabelId = LabelID("\(accountId.rawValue):INBOX")
        selectedThreadId = nil
    }

    public func selectLabel(_ labelId: LabelID) {
        selectedLabelId = labelId
        selectedThreadId = nil
    }

    public func selectThread(_ threadId: ThreadID) {
        selectedThreadId = threadId
    }

    public func clearSelection() {
        selectedAccountId = nil
        selectedLabelId = nil
        selectedThreadId = nil
    }
}
