import Security
import XCTest
@testable import ZebraCore

/// `KeychainStore` round-trip behavior (T1.3 §7.3).
///
/// The Keychain is a host facility, not a mock: a CI box or a sandboxed runner may refuse
/// generic-password writes entirely. When the probe in `setUpWithError` fails, every case is skipped
/// with `XCTSkip` rather than failing the gate — the test still exists and still runs wherever the
/// Keychain does work.
final class KeychainStoreTests: XCTestCase {
    /// A throwaway service per run, so a test never touches the app's real session item.
    private var service: String!
    private var store: KeychainStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        service = "com.zebraiptv.tests.keychain.\(UUID().uuidString)"
        store = KeychainStore(service: service)

        do {
            try store.set(Data("probe".utf8), forKey: "probe")
            try store.removeValue(forKey: "probe")
        } catch {
            throw XCTSkip("Keychain unavailable in this test environment: \(error)")
        }
    }

    override func tearDownWithError() throws {
        try? store?.removeValue(forKey: "session")
        try? store?.removeValue(forKey: "other")
        store = nil
        service = nil
        try super.tearDownWithError()
    }

    func testSetReadOverwriteRemove() throws {
        try store.set(Data("first".utf8), forKey: "session")
        XCTAssertEqual(try store.data(forKey: "session"), Data("first".utf8))

        // `set` upserts — the second write must replace, not duplicate.
        try store.set(Data("second".utf8), forKey: "session")
        XCTAssertEqual(try store.data(forKey: "session"), Data("second".utf8))

        try store.removeValue(forKey: "session")
        XCTAssertNil(try store.data(forKey: "session"))
    }

    func testAbsentKeyReadsAsNilRatherThanThrowing() throws {
        XCTAssertNil(try store.data(forKey: "session"))
    }

    func testRemovingAnAbsentKeyIsNotAnError() throws {
        XCTAssertNoThrow(try store.removeValue(forKey: "session"))
    }

    func testKeysWithinAServiceAreIndependent() throws {
        try store.set(Data("a".utf8), forKey: "session")
        try store.set(Data("b".utf8), forKey: "other")

        try store.removeValue(forKey: "other")

        XCTAssertEqual(try store.data(forKey: "session"), Data("a".utf8))
        XCTAssertNil(try store.data(forKey: "other"))
    }

    /// KI-24: every query is scoped by `kSecAttrService`, so one store can never see — let alone
    /// delete — another's items. This is the assertion that would fail if anyone reintroduced a
    /// `kSecClass`-only query.
    func testStoresWithDifferentServicesAreIsolated() throws {
        let otherService = "com.zebraiptv.tests.keychain.\(UUID().uuidString)"
        let other = KeychainStore(service: otherService)
        addTeardownBlock { try? other.removeValue(forKey: "session") }

        try store.set(Data("mine".utf8), forKey: "session")
        XCTAssertNil(try other.data(forKey: "session"))

        try other.set(Data("theirs".utf8), forKey: "session")
        try other.removeValue(forKey: "session")

        XCTAssertEqual(
            try store.data(forKey: "session"),
            Data("mine".utf8),
            "a delete in another service must not touch ours"
        )
    }
}
