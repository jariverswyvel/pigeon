import Foundation
import Observation
import PigeonCore

public struct AccountAddResult: Sendable {
    public let email: String
    public let historyId: String

    public init(email: String, historyId: String) {
        self.email = email
        self.historyId = historyId
    }
}

@MainActor
@Observable
public final class AccountAddViewModel {
    public private(set) var isWorking: Bool = false
    public private(set) var error: UserFacingError?
    public private(set) var addedResult: AccountAddResult?

    /// Convenience accessor preserved for compatibility with existing callers
    /// that only care about the email side of `addedResult`.
    public var addedEmail: String? { addedResult?.email }

    private let addAccountImpl: @Sendable () async throws -> AccountAddResult

    public init(addAccount: @escaping @Sendable () async throws -> AccountAddResult) {
        self.addAccountImpl = addAccount
    }

    public func start() async {
        isWorking = true
        error = nil
        do {
            let result = try await addAccountImpl()
            addedResult = result
        } catch let err as any PigeonError {
            error = err.userFacing
        } catch {
            self.error = UserFacingError(
                title: "Sign-in failed",
                message: "\(error)",
                recoveryAction: .retry
            )
        }
        isWorking = false
    }

    public func reset() {
        isWorking = false
        error = nil
        addedResult = nil
    }
}
