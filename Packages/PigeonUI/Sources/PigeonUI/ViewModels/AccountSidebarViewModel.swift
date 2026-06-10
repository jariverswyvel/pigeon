import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class AccountSidebarViewModel {
    public private(set) var accounts: [Account] = []
    public private(set) var labelsByAccountId: [AccountID: [Label]] = [:]
    public private(set) var error: UserFacingError?

    private let accountsRepo: any AccountRepository
    private let labelsRepo: any LabelRepository

    public init(
        accounts: any AccountRepository,
        labels: any LabelRepository
    ) {
        self.accountsRepo = accounts
        self.labelsRepo = labels
    }

    public func refresh() async throws {
        do {
            self.accounts = try await accountsRepo.all()
            var byId: [AccountID: [Label]] = [:]
            for account in accounts {
                byId[account.id] = try await labelsRepo.all(accountId: account.id)
            }
            self.labelsByAccountId = byId
        } catch let err as any PigeonError {
            self.error = err.userFacing
            throw err
        }
    }

    public func labels(forAccountId accountId: AccountID) -> [Label] {
        labelsByAccountId[accountId] ?? []
    }
}
