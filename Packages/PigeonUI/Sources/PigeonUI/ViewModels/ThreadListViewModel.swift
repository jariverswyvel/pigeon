import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class ThreadListViewModel {
    public private(set) var threads: [PigeonCore.Thread] = []
    public private(set) var error: UserFacingError?

    private let threadsRepo: any ThreadRepository
    private let limit: Int

    public init(threads: any ThreadRepository, limit: Int = 200) {
        self.threadsRepo = threads
        self.limit = limit
    }

    public func load(accountId: AccountID, labelId: LabelID) async throws {
        do {
            self.threads = try await threadsRepo.list(accountId: accountId, labelId: labelId, limit: limit)
        } catch let err as any PigeonError {
            self.error = err.userFacing
            throw err
        }
    }

    public func clear() {
        threads = []
    }
}
