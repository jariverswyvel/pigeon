import XCTest
@testable import PigeonAuth

final class InMemoryTokenStoreTests: XCTestCase {
    func test_saveAndRead() async throws {
        let store = InMemoryTokenStore()
        try await store.saveRefreshToken("rt-1", forEmail: "user@example.com")
        let read = try await store.readRefreshToken(forEmail: "user@example.com")
        XCTAssertEqual(read, "rt-1")
    }

    func test_readMissingReturnsNil() async throws {
        let store = InMemoryTokenStore()
        let read = try await store.readRefreshToken(forEmail: "absent@example.com")
        XCTAssertNil(read)
    }

    func test_saveOverwrites() async throws {
        let store = InMemoryTokenStore()
        try await store.saveRefreshToken("rt-1", forEmail: "u@x.com")
        try await store.saveRefreshToken("rt-2", forEmail: "u@x.com")
        let read = try await store.readRefreshToken(forEmail: "u@x.com")
        XCTAssertEqual(read, "rt-2")
    }

    func test_deleteRemovesEntry() async throws {
        let store = InMemoryTokenStore()
        try await store.saveRefreshToken("rt", forEmail: "u@x.com")
        try await store.deleteRefreshToken(forEmail: "u@x.com")
        let read = try await store.readRefreshToken(forEmail: "u@x.com")
        XCTAssertNil(read)
    }
}
