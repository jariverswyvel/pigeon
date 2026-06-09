import Foundation
@preconcurrency import GRDB
import PigeonCore

/// Owns the SQLite connection and runs migrations.
/// Construct once per app launch; the underlying `DatabaseQueue` is
/// the `DatabaseWriter` that every repository uses.
public final class Database: Sendable {
    public let queue: DatabaseQueue

    /// Open an in-memory database. Used by tests.
    public static func inMemory() throws -> Database {
        let queue = try DatabaseQueue()
        return Database(queue: queue)
    }

    /// Open or create a database at `url`. Parent directory must exist.
    public static func atPath(_ url: URL) throws -> Database {
        var configuration = Configuration()
        configuration.label = "PigeonStorage"
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        return Database(queue: queue)
    }

    private init(queue: DatabaseQueue) {
        self.queue = queue
    }

    /// Apply all schema migrations. Idempotent — safe to call repeatedly.
    public func runMigrations() throws {
        do {
            try Self.migrator.migrate(queue)
        } catch let error as DatabaseError {
            throw StorageError.migrationFailed(
                version: 1,
                underlying: error.message ?? "DatabaseError code \(error.resultCode)"
            )
        } catch {
            throw StorageError.migrationFailed(
                version: 1,
                underlying: "\(error)"
            )
        }
    }

    /// All known migrations, registered in order.
    private static let migrator: DatabaseMigrator = {
        var migrator = DatabaseMigrator()
        migrator.registerMigration(MigrationV1.identifier, migrate: MigrationV1.migrate(_:))
        return migrator
    }()
}
