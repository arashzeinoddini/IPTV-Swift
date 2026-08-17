import Security
import XCTest
@testable import ZebraCore

/// `SessionStore` behavior (T1.3 §7.2): initial state, persist/skip rules, the load-time race guard,
/// and the two deliberate quirks (`updateSelectedPlaylist` never persists; `mergeSubscription`
/// nil-coalesces four fields).
@MainActor
final class SessionStoreTests: XCTestCase {
    private var secureStore: InMemorySecureStore!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: SessionStore!

    override func setUp() {
        super.setUp()
        secureStore = InMemorySecureStore()
        suiteName = "com.zebraiptv.tests.session.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = SessionStore(secureStore: secureStore)
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        defaults = nil
        store = nil
        secureStore = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeUser(email: String = "user@example.com") -> SessionUser {
        SessionUser(email: email, firstName: "Ada", lastName: "Lovelace")
    }

    private func makePlaylist(
        id: String = "pl_1",
        expireAt: String = "2030-01-01T00:00:00Z",
        status: String = "success"
    ) -> UserSelectedPlaylist {
        UserSelectedPlaylist(
            id: id,
            userId: "u_1",
            providerUrl: "https://example.com",
            title: "Playlist",
            isSelected: true,
            status: status,
            expireAt: expireAt,
            password: "p",
            username: "user"
        )
    }

    private func makePlan() throws -> PaymentPlan {
        try JSONDecoder().decode(
            PaymentPlan.self,
            from: Data(#"{"id":"plan_monthly","name":"Monthly","amountCents":999}"#.utf8)
        )
    }

    private func persistedSnapshot() throws -> SessionSnapshot? {
        guard let data = try secureStore.data(forKey: SessionStore.storageKey) else { return nil }
        return try JSONDecoder().decode(SessionSnapshot.self, from: data)
    }

    private func write(_ snapshot: SessionSnapshot) throws {
        try secureStore.set(try JSONEncoder().encode(snapshot), forKey: SessionStore.storageKey)
    }


    // MARK: - 1. Initial state

    func testInitialStateMatchesSpec() {
        XCTAssertNil(store.user)
        XCTAssertNil(store.token)
        XCTAssertNil(store.selectedPlaylist)
        XCTAssertFalse(store.isAuthenticated)
        XCTAssertFalse(store.isGuest)
        // Load-bearing: the UI shows a splash until `loadSession()` finishes.
        XCTAssertTrue(store.isLoading)
        XCTAssertFalse(store.isFirstTimeLogin)
        XCTAssertNil(store.subscriptionPlan)
        XCTAssertFalse(store.isOnFreeTrial)
        XCTAssertFalse(store.hasUsedFreeTrial)
    }


    func testLoginPersistsSnapshot() throws {
        let user = makeUser()
        let playlist = makePlaylist()
        let subscription = SubscriptionData(tier: "subscriber", status: "active", provider: "stripe")

        store.login(
            user: user,
            token: "tok_1",
            isFirstTimeLogin: true,
            selectedPlaylist: playlist,
            subscriptionPlan: .set(subscription),
            isOnFreeTrial: true,
            hasUsedFreeTrial: true
        )

        XCTAssertTrue(store.isAuthenticated)
        XCTAssertFalse(store.isGuest)
        XCTAssertFalse(store.isLoading)

        let snapshot = try XCTUnwrap(try persistedSnapshot())
        XCTAssertEqual(snapshot.user, user)
        XCTAssertEqual(snapshot.token, "tok_1")
        XCTAssertEqual(snapshot.selectedPlaylist, playlist)
        XCTAssertTrue(snapshot.isFirstTimeLogin)
        XCTAssertEqual(snapshot.subscriptionPlan, subscription)
        XCTAssertTrue(snapshot.isOnFreeTrial)
        XCTAssertTrue(snapshot.hasUsedFreeTrial)

    }


    /// ⚠️ **Amended twice.** It first asserted that a guest session *was* persisted and mirrored, on the
    /// reasoning that `guest_token` is a real bearer token. S1c reversed that (KI-24, owner ruling
    /// 2026-08-05) because the Kotlin side read the mirror keys directly and could not see `isGuest`, so
    /// mirroring made the Account screen offer `guest@example.com` a Logout button. Kotlin is gone and the
    /// mirror with it; what remains is the rule that matters on its own terms — **a guest never reaches
    /// the SecureStore**, so a guest cannot be restored on the next launch.
    func testGuestLoginPersistsNothing() throws {
        store.login(user: makeUser(email: SessionStore.guestEmail), token: SessionStore.guestToken)

        XCTAssertTrue(store.isGuest)
        XCTAssertTrue(store.isAuthenticated)
        XCTAssertNil(try persistedSnapshot(), "a guest session must never reach the SecureStore")

    }

    /// early-returns on `state.isGuest`. So **no** action can write a guest blob — not just `login`.
    func testNoActionPersistsWhileTheSessionIsAGuest() throws {
        store.login(user: makeUser(email: SessionStore.guestEmail), token: SessionStore.guestToken)

        store.setSelectedPlaylist(makePlaylist())
        store.setIsFirstTimeLogin(true)
        store.updateSubscriptionPlan(
            SubscriptionData(tier: "subscriber", status: "trialing", provider: "revenuecat")
        )

        // Every one of those state changes took effect in memory...
        XCTAssertNotNil(store.selectedPlaylist)
        XCTAssertTrue(store.isFirstTimeLogin)
        XCTAssertNotNil(store.subscriptionPlan)
        // ...and none of them reached the SecureStore.
        XCTAssertNil(try persistedSnapshot(), "no action may persist a guest session")

    }

    func testGuestIsDerivedFromEitherTokenOrEmail() {
        store.login(user: makeUser(email: SessionStore.guestEmail), token: "tok_1")
        XCTAssertTrue(store.isGuest, "the guest e-mail alone is enough")

        store.login(user: makeUser(), token: SessionStore.guestToken)
        XCTAssertTrue(store.isGuest, "the guest token alone is enough")
    }

    // MARK: - 4. login replaces the playlist, including with nil

    func testLoginWithoutPlaylistWipesTheExistingOne() {
        store.login(user: makeUser(), token: "tok_1", selectedPlaylist: makePlaylist())
        XCTAssertNotNil(store.selectedPlaylist)

        store.login(user: makeUser(), token: "tok_2")

        XCTAssertNil(store.selectedPlaylist, "the playlist is replaced, not merged")
    }

    // MARK: - 5. SubscriptionUpdate tri-state and the nil-keeps-current trial flags

    func testSubscriptionUpdateKeepClearAndSet() throws {
        let first = SubscriptionData(tier: "subscriber", status: "active", provider: "stripe")
        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .set(first))
        XCTAssertEqual(store.subscriptionPlan, first)

        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .keep)
        XCTAssertEqual(store.subscriptionPlan, first, ".keep must leave the subscription alone")

        let second = SubscriptionData(tier: "free", status: "canceled", provider: "stripe")
        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .set(second))
        XCTAssertEqual(store.subscriptionPlan, second)

        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .clear)
        XCTAssertNil(store.subscriptionPlan)

        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .set(first))
        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .set(nil))
        XCTAssertNil(store.subscriptionPlan, ".set(nil) behaves as .clear")
    }

    func testNilTrialFlagsKeepTheCurrentValues() {
        store.login(user: makeUser(), token: "tok_1", isOnFreeTrial: true, hasUsedFreeTrial: true)
        XCTAssertTrue(store.isOnFreeTrial)
        XCTAssertTrue(store.hasUsedFreeTrial)

        store.login(user: makeUser(), token: "tok_1")

        XCTAssertTrue(store.isOnFreeTrial, "nil keeps the current value")
        XCTAssertTrue(store.hasUsedFreeTrial, "nil keeps the current value")

        store.login(user: makeUser(), token: "tok_1", isOnFreeTrial: false, hasUsedFreeTrial: false)
        XCTAssertFalse(store.isOnFreeTrial)
        XCTAssertFalse(store.hasUsedFreeTrial)
    }

    // MARK: - 6. logout

    func testLogoutResetsEverythingAndDeletesTheBlob() throws {
        store.login(
            user: makeUser(),
            token: "tok_1",
            isFirstTimeLogin: true,
            selectedPlaylist: makePlaylist(),
            subscriptionPlan: .set(SubscriptionData(tier: "subscriber", status: "active", provider: "stripe")),
            isOnFreeTrial: true,
            hasUsedFreeTrial: true
        )

        store.logout()

        XCTAssertNil(store.user)
        XCTAssertNil(store.token)
        XCTAssertNil(store.selectedPlaylist)
        XCTAssertFalse(store.isAuthenticated)
        XCTAssertFalse(store.isGuest)
        // The one field that does *not* return to its initial value.
        XCTAssertFalse(store.isLoading)
        XCTAssertFalse(store.isFirstTimeLogin)
        XCTAssertNil(store.subscriptionPlan)
        XCTAssertFalse(store.isOnFreeTrial)
        XCTAssertFalse(store.hasUsedFreeTrial)

        XCTAssertNil(try persistedSnapshot())
    }

    // MARK: - 7. loadSession restores

    func testLoadSessionRestoresPersistedSession() async throws {
        let user = makeUser()
        let playlist = makePlaylist()
        let subscription = SubscriptionData(
            tier: "subscriber",
            status: "active",
            provider: "stripe",
            plan: try makePlan()
        )
        try write(
            SessionSnapshot(
                user: user,
                token: "tok_restored",
                selectedPlaylist: playlist,
                isFirstTimeLogin: true,
                subscriptionPlan: subscription,
                isOnFreeTrial: true,
                hasUsedFreeTrial: true
            )
        )

        await store.loadSession()

        XCTAssertEqual(store.user, user)
        XCTAssertEqual(store.token, "tok_restored")
        XCTAssertEqual(store.selectedPlaylist, playlist)
        XCTAssertTrue(store.isFirstTimeLogin)
        XCTAssertEqual(store.subscriptionPlan, subscription)
        XCTAssertTrue(store.isOnFreeTrial)
        XCTAssertTrue(store.hasUsedFreeTrial)
        XCTAssertTrue(store.isAuthenticated, "derived from user != nil && token != nil")
        XCTAssertFalse(store.isGuest)
        XCTAssertFalse(store.isLoading)

        // A restored session is a session KMP must be able to use.
    }

    func testLoadSessionWithATokenButNoUserIsNotAuthenticated() async throws {
        try write(SessionSnapshot(user: nil, token: "tok_orphan"))

        await store.loadSession()

        XCTAssertEqual(store.token, "tok_orphan")
        XCTAssertFalse(store.isAuthenticated)
        XCTAssertFalse(store.isLoading)
    }

    // MARK: - 8. loadSession with nothing stored

    func testLoadSessionWithoutStoredBlobLeavesAnUnauthenticatedState() async {
        await store.loadSession()

        XCTAssertNil(store.user)
        XCTAssertNil(store.token)
        XCTAssertFalse(store.isAuthenticated)
        XCTAssertFalse(store.isGuest)
        XCTAssertFalse(store.isLoading)
    }

    func testLoadSessionWithCorruptBlobLeavesAnUnauthenticatedState() async throws {
        try secureStore.set(Data("not json".utf8), forKey: SessionStore.storageKey)

        await store.loadSession()

        XCTAssertFalse(store.isAuthenticated)
        XCTAssertFalse(store.isLoading)
    }

    // MARK: - 9. Race guard

    func testLoadSessionDoesNotOverwriteASessionThatLoggedInFirst() async throws {
        store.login(user: makeUser(email: "live@example.com"), token: "tok_live")
        // A *different* session on disk, as if the read had been in flight during the login.
        try write(SessionSnapshot(user: makeUser(email: "stale@example.com"), token: "tok_stale"))

        await store.loadSession()

        XCTAssertEqual(store.token, "tok_live")
        XCTAssertEqual(store.user?.email, "live@example.com")
        XCTAssertTrue(store.isAuthenticated)
        XCTAssertFalse(store.isLoading)
    }

    func testLoadSessionDoesNotClearASessionThatLoggedInFirstWhenNothingIsStored() async {
        store.login(user: makeUser(email: "live@example.com"), token: "tok_live")

        await store.loadSession()

        XCTAssertEqual(store.token, "tok_live")
        XCTAssertTrue(store.isAuthenticated)
        XCTAssertFalse(store.isLoading)
    }

    // MARK: - 10. A guest blob on disk is discarded

    func testLoadSessionDeletesAGuestBlobAndEndsUnauthenticated() async throws {
        try write(
            SessionSnapshot(
                user: makeUser(email: SessionStore.guestEmail),
                token: SessionStore.guestToken
            )
        )

        await store.loadSession()

        XCTAssertNil(try persistedSnapshot(), "the guest blob must be deleted")
        XCTAssertNil(store.user)
        XCTAssertNil(store.token)
        XCTAssertFalse(store.isAuthenticated)
        XCTAssertFalse(store.isGuest, "a discarded guest blob must not leave isGuest set")
        XCTAssertFalse(store.isLoading)
    }

    // MARK: - 11. updateSelectedPlaylist patches memory only (faithful quirk)

    func testUpdateSelectedPlaylistPatchesMemoryWithoutPersisting() throws {
        store.login(
            user: makeUser(),
            token: "tok_1",
            selectedPlaylist: makePlaylist(expireAt: "2030-01-01T00:00:00Z", status: "success")
        )

        store.updateSelectedPlaylist(expireAt: "2020-01-01T00:00:00Z", status: "expired")

        XCTAssertEqual(store.selectedPlaylist?.expireAt, "2020-01-01T00:00:00Z")
        XCTAssertEqual(store.selectedPlaylist?.status, "expired")
        // Untouched fields survive the patch.
        XCTAssertEqual(store.selectedPlaylist?.id, "pl_1")
        XCTAssertEqual(store.selectedPlaylist?.username, "user")

        // The persisted blob still holds the *old* values: the web client does not write this patch
        // through either, so it is lost on restart (T1.3 §3.3 — faithful, not an oversight).
        let snapshot = try XCTUnwrap(try persistedSnapshot())
        XCTAssertEqual(snapshot.selectedPlaylist?.expireAt, "2030-01-01T00:00:00Z")
        XCTAssertEqual(snapshot.selectedPlaylist?.status, "success")
    }

    func testUpdateSelectedPlaylistIsANoOpWithoutAPlaylist() {
        store.login(user: makeUser(), token: "tok_1")

        store.updateSelectedPlaylist(expireAt: "2020-01-01T00:00:00Z", status: "expired")

        XCTAssertNil(store.selectedPlaylist)
    }

    func testUpdateSelectedPlaylistPatchesOnlyTheGivenField() {
        store.login(
            user: makeUser(),
            token: "tok_1",
            selectedPlaylist: makePlaylist(expireAt: "2030-01-01T00:00:00Z", status: "success")
        )

        store.updateSelectedPlaylist(status: "error")

        XCTAssertEqual(store.selectedPlaylist?.expireAt, "2030-01-01T00:00:00Z")
        XCTAssertEqual(store.selectedPlaylist?.status, "error")
    }

    // MARK: - 12. updateSubscriptionPlan merge semantics (faithful quirks)

    func testUpdateSubscriptionPlanMergeKeepsStaleCanceledAtAndPlan() throws {
        let plan = try makePlan()
        let existing = SubscriptionData(
            tier: "subscriber",
            status: "canceled",
            provider: "stripe",
            plan: plan,
            currentPeriodStart: "2026-01-01T00:00:00Z",
            currentPeriodEnd: "2026-02-01T00:00:00Z",
            cancelAtPeriodEnd: true,
            canceledAt: "2026-01-15T00:00:00Z",
            isOnFreeTrial: false,
            hasUsedFreeTrial: true,
            hasActiveSubscription: false
        )
        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .set(existing))

        // An un-cancelled, plan-cleared, no-period incoming payload.
        let incoming = SubscriptionData(
            tier: "subscriber",
            status: "active",
            provider: "stripe",
            plan: nil,
            currentPeriodStart: nil,
            currentPeriodEnd: nil,
            cancelAtPeriodEnd: false,
            canceledAt: nil,
            isOnFreeTrial: true,
            hasUsedFreeTrial: true,
            hasActiveSubscription: true
        )
        store.updateSubscriptionPlan(incoming)

        let merged = try XCTUnwrap(store.subscriptionPlan)
        XCTAssertEqual(merged.status, "active", "primary wins for non-coalesced fields")
        XCTAssertTrue(merged.hasActiveSubscription)
        // The four nil-coalesced fields fall back...
        XCTAssertEqual(merged.canceledAt, "2026-01-15T00:00:00Z", "stale canceledAt survives — faithful quirk")
        XCTAssertEqual(merged.plan, plan, "an intentional plan clear is ignored — faithful quirk")
        XCTAssertEqual(merged.currentPeriodStart, "2026-01-01T00:00:00Z")
        XCTAssertEqual(merged.currentPeriodEnd, "2026-02-01T00:00:00Z")
        // ...but `cancelAtPeriodEnd` is not one of them, so `false` *does* overwrite `true`.
        XCTAssertFalse(merged.cancelAtPeriodEnd)

        // Trial flags follow the merged value, and the merge is persisted.
        XCTAssertTrue(store.isOnFreeTrial)
        XCTAssertTrue(store.hasUsedFreeTrial)
        XCTAssertEqual(try persistedSnapshot()?.subscriptionPlan, merged)
    }

    func testUpdateSubscriptionPlanWithNilKeepsTheExistingSubscriptionAndFlags() {
        let existing = SubscriptionData(
            tier: "subscriber",
            status: "active",
            provider: "stripe",
            isOnFreeTrial: true,
            hasUsedFreeTrial: true,
            hasActiveSubscription: true
        )
        store.login(user: makeUser(), token: "tok_1", subscriptionPlan: .set(existing))

        store.updateSubscriptionPlan(nil)

        // `primary == nil` → the fallback is the merge result, so nothing changes.
        XCTAssertEqual(store.subscriptionPlan, existing)
        XCTAssertTrue(store.isOnFreeTrial)
        XCTAssertTrue(store.hasUsedFreeTrial)
    }

    func testUpdateSubscriptionPlanFromNothingAdoptsTheIncomingSubscription() {
        let incoming = SubscriptionData(
            tier: "subscriber",
            status: "trialing",
            provider: "revenuecat",
            isOnFreeTrial: true,
            hasUsedFreeTrial: true
        )

        store.updateSubscriptionPlan(incoming)

        XCTAssertEqual(store.subscriptionPlan, incoming)
        XCTAssertTrue(store.isOnFreeTrial)
        XCTAssertTrue(store.hasUsedFreeTrial)
    }

    // MARK: - 13. Persistence failures are swallowed

    func testAFailingSecureStoreDoesNotBreakLogin() {
        let failing = FailingSecureStore()
        let resilient = SessionStore(secureStore: failing)

        resilient.login(user: makeUser(), token: "tok_1", selectedPlaylist: makePlaylist())

        // Fire-and-forget parity: the write failed, the state change stands.
        XCTAssertTrue(resilient.isAuthenticated)
        XCTAssertEqual(resilient.token, "tok_1")
        XCTAssertNotNil(resilient.selectedPlaylist)
        XCTAssertFalse(resilient.isLoading)
        XCTAssertTrue(failing.didAttemptWrite)

        // And neither does logout, whose delete throws too.
        resilient.logout()
        XCTAssertFalse(resilient.isAuthenticated)
        XCTAssertTrue(failing.didAttemptDelete)
    }

    // MARK: - Other actions

    func testSetSelectedPlaylistPersists() throws {
        store.login(user: makeUser(), token: "tok_1")

        store.setSelectedPlaylist(makePlaylist(id: "pl_9"))

        XCTAssertEqual(store.selectedPlaylist?.id, "pl_9")
        XCTAssertEqual(try persistedSnapshot()?.selectedPlaylist?.id, "pl_9")

        store.setSelectedPlaylist(nil)
        XCTAssertNil(store.selectedPlaylist)
        XCTAssertNil(try persistedSnapshot()?.selectedPlaylist)
    }

    func testSetIsFirstTimeLoginPersists() throws {
        store.login(user: makeUser(), token: "tok_1", isFirstTimeLogin: true)

        store.setIsFirstTimeLogin(false)

        XCTAssertFalse(store.isFirstTimeLogin)
        XCTAssertEqual(try persistedSnapshot()?.isFirstTimeLogin, false)
    }
}

/// A `SecureStore` whose every mutating operation fails, for the fire-and-forget assertions.
private final class FailingSecureStore: SecureStore, @unchecked Sendable {
    private let lock = NSLock()
    private var attemptedWrite = false
    private var attemptedDelete = false

    var didAttemptWrite: Bool {
        lock.lock(); defer { lock.unlock() }
        return attemptedWrite
    }

    var didAttemptDelete: Bool {
        lock.lock(); defer { lock.unlock() }
        return attemptedDelete
    }

    func data(forKey key: String) throws -> Data? {
        throw KeychainError(operation: "read", status: errSecInternalError)
    }

    func set(_ data: Data, forKey key: String) throws {
        lock.lock(); attemptedWrite = true; lock.unlock()
        throw KeychainError(operation: "write", status: errSecInternalError)
    }

    func removeValue(forKey key: String) throws {
        lock.lock(); attemptedDelete = true; lock.unlock()
        throw KeychainError(operation: "delete", status: errSecInternalError)
    }
}
