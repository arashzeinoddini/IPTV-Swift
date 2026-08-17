import CryptoKit
import XCTest
@testable import ZebraCore

/// **KI-41** — how a persisted snapshot learns whose data it is.
///
/// The whole point of the type is that two different sessions never share an identity and that the
/// identity is safe to write to a plain, unencrypted file, so both properties are asserted directly.
final class SessionCacheIdentityTests: XCTestCase {

    private let tokenA = String(repeating: "a", count: 165)
    private let tokenB = String(repeating: "b", count: 165)

    // MARK: - Guest, account, none

    func testGuestAccountAndNoSessionAreThreeDistinctIdentities() {
        XCTAssertEqual(SessionCacheIdentity(token: SessionStore.guestToken), .guest)
        XCTAssertEqual(SessionCacheIdentity(token: nil), .noSession)
        XCTAssertEqual(SessionCacheIdentity(token: ""), .noSession, "an empty token is no session")

        let account = SessionCacheIdentity(token: tokenA)
        XCTAssertNotEqual(account, .guest)
        XCTAssertNotEqual(account, .noSession)
        XCTAssertNotEqual(SessionCacheIdentity.guest, .noSession)
    }

    func testTwoAccountsNeverShareAnIdentityAndOneAccountKeepsIts() {
        XCTAssertNotEqual(SessionCacheIdentity(token: tokenA), SessionCacheIdentity(token: tokenB))
        XCTAssertEqual(
            SessionCacheIdentity(token: tokenA),
            SessionCacheIdentity(token: tokenA),
            "the same token must produce the same identity on every launch, or a warm cache is useless"
        )
    }

    func testIdentityComesFromTheSessionBlobsToken() {
        let signedIn = SessionSnapshot(user: SessionUser(email: "a@b.co"), token: tokenA)
        XCTAssertEqual(SessionCacheIdentity(session: signedIn), SessionCacheIdentity(token: tokenA))

        // A guest is never persisted, so "no blob" and "a blob with no token" are both `.noSession`.
        XCTAssertEqual(SessionCacheIdentity(session: nil), .noSession)
        XCTAssertEqual(SessionCacheIdentity(session: SessionSnapshot(token: nil)), .noSession)
    }

    // MARK: - Safe to write to a plain file

    func testAnAccountIdentityLeaksNeitherTokenNorEmail() throws {
        let session = SessionSnapshot(user: SessionUser(email: "someone@example.com"), token: tokenA)
        let identity = SessionCacheIdentity(session: session)

        // What actually lands in the file: a bare string, so assert against the encoded bytes.
        let encoded = try XCTUnwrap(String(data: try JSONEncoder().encode(identity), encoding: .utf8))

        XCTAssertFalse(encoded.contains(tokenA), "the token must never reach an unencrypted file")
        XCTAssertFalse(encoded.contains("someone@example.com"), "…and neither may the email")
        XCTAssertEqual(identity.rawValue.count, 64, "SHA-256, hex")
        XCTAssertTrue(
            identity.rawValue.allSatisfy { $0.isHexDigit && !$0.isUppercase },
            "lower-case hex only — nothing recognisable from the session"
        )
        XCTAssertEqual(encoded, "\"\(identity.rawValue)\"", "encoded as a bare string, like `version`")
    }

    func testTheDigestIsDomainSeparatedFromAPlainTokenHash() {
        // If we hashed the token directly, our plain file would hold a value that matches
        // `sha256(token)` anywhere else it is used as a lookup key. It must not.
        let plain = SHA256.hash(data: Data(tokenA.utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertNotEqual(SessionCacheIdentity(token: tokenA).rawValue, plain)
    }

    func testIdentityRoundTripsThroughJSON() throws {
        for identity in [SessionCacheIdentity.noSession, .guest, SessionCacheIdentity(token: tokenA)] {
            let data = try JSONEncoder().encode(identity)
            XCTAssertEqual(try JSONDecoder().decode(SessionCacheIdentity.self, from: data), identity)
        }
    }
}
