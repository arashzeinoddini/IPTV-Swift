import XCTest
@testable import FeatureAuth
@testable import ZebraCore

/// Spec §7.1, end to end: the button the user actually presses (`Explore First` →
/// `GuestLogin.apply(to:)`) must leave both legacy `UserDefaults` keys absent while the Swift session
/// holds `guest_token`.
///
/// This goes through the
/// real call site, so the guarantee cannot be broken by changing what `GuestLogin` passes.
@MainActor
final class GuestLoginBridgeTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: SessionStore!

    override func setUp() {
        super.setUp()
        suiteName = "com.zebraiptv.tests.guestlogin.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = SessionStore(
            secureStore: InMemorySecureStore(),
            lastLoginEmail: LastLoginEmailStore(defaults: defaults)
        )
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        store = nil
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testGuestLoginDoesNotMirrorAnythingToKMP() {
        GuestLogin.apply(to: store)

        XCTAssertNil(defaults.string(forKey: "zebraiptv_auth_token"))
        XCTAssertNil(defaults.string(forKey: "zebraiptv_auth_email"))
        XCTAssertEqual(store.token, SessionStore.guestToken)
        XCTAssertEqual(store.user?.email, SessionStore.guestEmail)
        XCTAssertTrue(store.isGuest)
    }

    /// `SessionStore.isAuthenticated` is `true` for a guest; the gate the app reads is `false`. Both
    /// meanings have to survive — the 13 migrated call sites depend on the second one.
    func testGuestIsAuthenticatedInTheStoreButNotInTheGate() {
        GuestLogin.apply(to: store)

        XCTAssertTrue(store.isAuthenticated, "the store's flag means 'has a session'")
        XCTAssertFalse(store.authGate().isAuthenticated, "the gate means 'a real account'")
        XCTAssertTrue(store.authGate().isGuest)
        XCTAssertTrue(store.authGate().isGuestOrAnonymous)
    }

    /// Guest entry must not leave a session on disk: a relaunch returns to the login screen.
    func testGuestSessionIsNotPersisted() async {
        let secureStore = InMemorySecureStore()
        let store = SessionStore(
            secureStore: secureStore,
            lastLoginEmail: LastLoginEmailStore(defaults: defaults)
        )

        GuestLogin.apply(to: store)

        XCTAssertNil(try? secureStore.data(forKey: SessionStore.storageKey))
    }
}
