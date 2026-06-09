import XCTest
import GRDB
@testable import PigeonStorage

final class DatabaseMigrationTests: XCTestCase {
    func test_migratedDatabase_hasAllSevenTables() async throws {
        let database = try TestDatabase.migrated()

        let tableNames = try await database.queue.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type='table'
                  AND name NOT LIKE 'sqlite_%'
                  AND name NOT LIKE 'grdb_%'
                ORDER BY name
                """)
        }

        XCTAssertEqual(tableNames, [
            "accounts",
            "attachments",
            "labels",
            "message_labels",
            "messages",
            "sync_state",
            "threads"
        ])
    }

    func test_migratedDatabase_hasExpectedIndexes() async throws {
        let database = try TestDatabase.migrated()

        let indexNames = try await database.queue.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type='index'
                  AND name NOT LIKE 'sqlite_%'
                ORDER BY name
                """)
        }

        XCTAssertTrue(indexNames.contains("idx_threads_account_last_msg"))
        XCTAssertTrue(indexNames.contains("idx_messages_thread"))
        XCTAssertTrue(indexNames.contains("idx_message_labels_label"))
    }

    func test_migrationIsIdempotent() async throws {
        // Running migrations twice on the same DB should be a no-op.
        let database = try TestDatabase.empty()
        try database.runMigrations()
        try database.runMigrations()  // must not throw

        let tableCount = try await database.queue.read { db in
            try Int.fetchOne(db, sql: """
                SELECT count(*) FROM sqlite_master
                WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
                """) ?? 0
        }
        XCTAssertEqual(tableCount, 7)
    }

    func test_accountsTable_hasExpectedColumns() async throws {
        let database = try TestDatabase.migrated()
        let columnNames = try await database.queue.read { db in
            try db.columns(in: "accounts").map(\.name).sorted()
        }
        XCTAssertEqual(columnNames, [
            "created_at",
            "display_name",
            "email",
            "history_id",
            "id",
            "last_full_sync_at",
            "provider"
        ])
    }

    func test_emailIsUnique() async throws {
        let database = try TestDatabase.migrated()
        try await database.queue.write { db in
            try db.execute(sql: """
                INSERT INTO accounts (id, email, provider, created_at)
                VALUES ('a1', 'u@x.com', 'gmail', 1700000000)
                """)
        }
        do {
            try await database.queue.write { db in
                try db.execute(sql: """
                    INSERT INTO accounts (id, email, provider, created_at)
                    VALUES ('a2', 'u@x.com', 'gmail', 1700000000)
                    """)
            }
            XCTFail("Expected UNIQUE constraint failure on email")
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_CONSTRAINT)
        }
    }
}
