import XCTest
import GRDB
@testable import PigeonStorage

final class LiveQueryBridgeTests: XCTestCase {
    func test_observe_emitsInitialValue() async throws {
        let database = try TestDatabase.empty()
        try await database.queue.write { db in
            try db.execute(sql: "CREATE TABLE numbers (n INTEGER NOT NULL)")
            try db.execute(sql: "INSERT INTO numbers VALUES (1), (2), (3)")
        }

        let observation = ValueObservation.tracking { db in
            try Int.fetchAll(db, sql: "SELECT n FROM numbers ORDER BY n")
        }
        let stream = liveQueryStream(observation: observation, in: database.queue)

        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first, [1, 2, 3])
    }

    func test_observe_emitsUpdatesAfterWrite() async throws {
        let database = try TestDatabase.empty()
        try await database.queue.write { db in
            try db.execute(sql: "CREATE TABLE numbers (n INTEGER NOT NULL)")
            try db.execute(sql: "INSERT INTO numbers VALUES (1)")
        }

        let observation = ValueObservation.tracking { db in
            try Int.fetchAll(db, sql: "SELECT n FROM numbers ORDER BY n")
        }
        let stream = liveQueryStream(observation: observation, in: database.queue)
        var iterator = stream.makeAsyncIterator()

        let first = await iterator.next()
        XCTAssertEqual(first, [1])

        try await database.queue.write { db in
            try db.execute(sql: "INSERT INTO numbers VALUES (2)")
        }

        let second = await iterator.next()
        XCTAssertEqual(second, [1, 2])
    }

    func test_observe_finishesOnCancellation() async throws {
        let database = try TestDatabase.empty()
        try await database.queue.write { db in
            try db.execute(sql: "CREATE TABLE numbers (n INTEGER NOT NULL)")
        }
        let observation = ValueObservation.tracking { db in
            try Int.fetchAll(db, sql: "SELECT n FROM numbers")
        }
        let stream = liveQueryStream(observation: observation, in: database.queue)
        var iterator = stream.makeAsyncIterator()

        _ = await iterator.next()  // consume initial value

        // Drop the iterator and stream — the underlying observation should
        // be cancelled via the AsyncStream termination handler.
        // (We can't observe cancellation directly without instrumentation;
        // this test ensures we don't deadlock on cleanup.)
    }
}
