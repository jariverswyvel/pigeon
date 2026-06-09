import Foundation
@testable import PigeonStorage

/// Factory for in-memory databases used in tests. Each call returns a
/// fresh, isolated database. Tests get full isolation — no shared state
/// between tests, no file cleanup needed.
enum TestDatabase {
    /// A pristine in-memory DB with no migrations applied.
    /// Useful for testing the migrator itself.
    static func empty() throws -> Database {
        try Database.inMemory()
    }

    /// A pristine in-memory DB with all migrations applied.
    /// The default factory for repository tests.
    static func migrated() throws -> Database {
        let db = try Database.inMemory()
        try db.runMigrations()
        return db
    }
}
