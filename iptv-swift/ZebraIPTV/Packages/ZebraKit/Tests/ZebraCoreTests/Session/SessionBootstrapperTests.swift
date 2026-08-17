import XCTest
@testable import ZebraCore

/// The behavioural heart of S1c (spec §7.3): for every way a cold launch can end, assert **both** the
/// resulting `AuthDestination` and whether the stored session survived.
///
/// The table is written out rather than looped over a fixture list so a failing row names itself.
///
/// ⚠️ Rows 500 / transport / `success: false` encode **tvOS semantics, not React's** — React's splash
/// logs the user out on all three. Keeping the session there is what stops a cold launch without a
/// network from signing the user out. If one of those rows ever "fails" because someone aligned the
/// code with React, the code is wrong, not the test.
@MainActor
final class SessionBootstrapperTests: XCTestCase {

    // MARK: - Fixtures

    private var secureStore: InMemorySecureStore!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: SessionStore!

    override func setUp() {
        super.setUp()
        secureStore = InMemorySecureStore()
        suiteName = "com.zebraiptv.tests.boot.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = SessionStore(
            secureStore: secureStore,
            lastLoginEmail: LastLoginEmailStore(defaults: defaults)
        )
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        store = nil
        defaults = nil
        suiteName = nil
        secureStore = nil
        super.tearDown()
    }

    // MARK: - Helpers

    /// Writes a real (non-guest) session to disk, the way a previous launch would have left it.
    private func persistRealSession(withPlaylist: Bool = false) throws {
        let snapshot = SessionSnapshot(
            user: SessionUser(email: "user@example.com", firstName: "Ada", lastName: "Lovelace"),
            token: "stored_token",
            selectedPlaylist: withPlaylist ? Self.playlist() : nil
        )
        try secureStore.set(try JSONEncoder().encode(snapshot), forKey: SessionStore.storageKey)
    }

    /// A guest blob, which only an older build could have written — `persist()` skips guests today.
    private func persistGuestSession() throws {
        let snapshot = SessionSnapshot(
            user: SessionUser(email: SessionStore.guestEmail),
            token: SessionStore.guestToken
        )
        try secureStore.set(try JSONEncoder().encode(snapshot), forKey: SessionStore.storageKey)
    }

    private static func playlist() -> UserSelectedPlaylist {
        UserSelectedPlaylist(
            id: "pl_1",
            userId: "u_1",
            providerUrl: "https://provider.example.com",
            title: "Playlist",
            isSelected: true,
            status: "success",
            expireAt: "2099-01-01T00:00:00Z",
            password: "pw",
            username: "user"
        )
    }

    /// `/v1/me` body. `subscription` and `selectedPlaylist` are the two switches the destination turns
    /// on.
    private static func meJSON(activeSubscription: Bool, withPlaylist: Bool) -> String {
        let subscription = activeSubscription
            ? """
              "subscription": {
                "tier": "premium",
                "status": "active",
                "provider": "stripe",
                "cancelAtPeriodEnd": false,
                "isOnFreeTrial": false,
                "hasUsedFreeTrial": true,
                "hasActiveSubscription": true
              },
              """
            : ""
        let playlist = withPlaylist
            ? """
              "selectedPlaylist": {
                "id": "pl_1",
                "userId": "u_1",
                "providerUrl": "https://provider.example.com",
                "title": "Playlist",
                "isSelected": true,
                "status": "success",
                "expireAt": "2099-01-01T00:00:00Z",
                "username": "user",
                "password": "pw"
              },
              """
            : ""

        return """
            {
              "email": "user@example.com",
              "firstName": "Ada",
              "lastName": "Lovelace",
              "createdAt": "2024-01-01T00:00:00Z",
              \(subscription)\(playlist)
              "isFirstTimeLogin": false,
              "isOnFreeTrial": false,
              "hasUsedFreeTrial": true
            }
            """
    }

    private static func currentUser(activeSubscription: Bool, withPlaylist: Bool) throws -> CurrentUserData {
        try JSONDecoder().decode(
            CurrentUserData.self,
            from: Data(meJSON(activeSubscription: activeSubscription, withPlaylist: withPlaylist).utf8)
        )
    }

    private static func currentUser(json: String) throws -> CurrentUserData {
        try JSONDecoder().decode(CurrentUserData.self, from: Data(json.utf8))
    }

    /// An active-subscription `/v1/me`, with the three playlist fields a test needs to vary supplied
    /// as **raw JSON** so a case can pass `null` as easily as a string. No duplicate keys: Foundation's
    /// behaviour on those is not something a test should lean on.
    private static func meJSON(
        title: String = #""Playlist""#,
        providerUrl: String = #""https://provider.example.com""#,
        username: String = #""user""#
    ) -> String {
        """
        {
          "email": "user@example.com",
          "firstName": "Ada",
          "lastName": "Lovelace",
          "createdAt": "2024-01-01T00:00:00Z",
          "subscription": {
            "tier": "premium", "status": "active", "provider": "stripe",
            "cancelAtPeriodEnd": false, "isOnFreeTrial": false,
            "hasUsedFreeTrial": true, "hasActiveSubscription": true
          },
          "selectedPlaylist": {
            "id": "pl_1",
            "userId": "u_1",
            "isSelected": true,
            "status": "success",
            "expireAt": "2099-01-01T00:00:00Z",
            "password": "pw",
            "title": \(title),
            "providerUrl": \(providerUrl),
            "username": \(username)
          },
          "isFirstTimeLogin": false,
          "isOnFreeTrial": false,
          "hasUsedFreeTrial": true
        }
        """
    }

    private func makeBootstrapper(
        _ result: StubAuthService.Result,
        onServerPlaylist: SessionBootstrapper.PlaylistSink? = nil
    ) -> SessionBootstrapper {
        SessionBootstrapper(
            sessionStore: store,
            authService: StubAuthService(result: result),
            onServerPlaylist: onServerPlaylist
        )
    }

    /// Every row runs the real launch sequence: restore, then validate.
    private func boot(_ result: StubAuthService.Result) async -> SessionBootstrapper.Outcome {
        await store.loadSession()
        return await makeBootstrapper(result).resolve()
    }

    // MARK: - The table

    func testNoTokenRoutesToLoginAndClearsNothing() async {
        let outcome = await boot(.reject(APIError(kind: .http, status: 401, message: "unauthorized")))

        XCTAssertEqual(outcome.destination, .login)
        XCTAssertFalse(outcome.didClearSession, "there was no session to clear")
        XCTAssertNil(store.token)
    }

    func test401ClearsTheSessionAndRoutesToLogin() async throws {
        try persistRealSession()

        let outcome = await boot(.reject(APIError(kind: .http, status: 401, message: "unauthorized")))

        XCTAssertEqual(outcome.destination, .login)
        XCTAssertTrue(outcome.didClearSession)
        XCTAssertNil(store.token, "401 is the one verdict that signs the user out")
        XCTAssertNil(try secureStore.data(forKey: SessionStore.storageKey))
    }

    func test403ClearsTheSessionAndRoutesToLogin() async throws {
        try persistRealSession()

        let outcome = await boot(.reject(APIError(kind: .http, status: 403, message: "forbidden")))

        XCTAssertEqual(outcome.destination, .login)
        XCTAssertTrue(outcome.didClearSession)
        XCTAssertNil(store.token)
    }

    /// tvOS semantics: a server error is not a verdict on the token.
    func test500KeepsTheSessionAndEntersTheApp() async throws {
        try persistRealSession()

        let outcome = await boot(.reject(APIError(kind: .http, status: 500, message: "server error")))

        XCTAssertEqual(outcome.destination, .home)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, "stored_token")
    }

    func test404KeepsTheSessionAndEntersTheApp() async throws {
        try persistRealSession()

        let outcome = await boot(.reject(APIError(kind: .http, status: 404, message: "not found")))

        XCTAssertEqual(outcome.destination, .home)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, "stored_token")
    }

    /// The offline-logout regression this slice exists to avoid.
    func testTransportErrorKeepsTheSessionAndEntersTheApp() async throws {
        try persistRealSession()

        let outcome = await boot(.reject(APIError(kind: .transport, message: "offline")))

        XCTAssertEqual(outcome.destination, .home)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, "stored_token", "a connectivity failure must never log anyone out")
    }

    /// HTTP 200 with `success: false`. React logs out here; tvOS does not (spec §7.4).
    func testUnsuccessfulEnvelopeKeepsTheSessionAndEntersTheApp() async throws {
        try persistRealSession()

        let outcome = await boot(.reject(AuthServiceError.unsuccessful(message: "nope")))

        XCTAssertEqual(outcome.destination, .home)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, "stored_token")
    }

    /// A body we cannot decode is in the same bucket (KI-23).
    func testDecodingErrorKeepsTheSessionAndEntersTheApp() async throws {
        try persistRealSession()

        let outcome = await boot(.reject(APIError(kind: .decoding, message: "garbage")))

        XCTAssertEqual(outcome.destination, .home)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, "stored_token")
    }

    func testSuccessWithActiveSubscriptionRoutesHome() async throws {
        try persistRealSession()
        let user = try Self.currentUser(activeSubscription: true, withPlaylist: true)

        let outcome = await boot(.succeed(user))

        XCTAssertEqual(outcome.destination, .home)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, "stored_token", "/v1/me returns no token; the stored one carries over")
        XCTAssertEqual(store.user?.firstName, "Ada", "the session is updated from the payload")
        XCTAssertEqual(store.selectedPlaylist?.id, "pl_1")
    }

    /// A real account with no access resolves `.choosePlan` — and **stays signed in**.
    ///
    /// ⚠️ What the host does with `.choosePlan` changed after this test was first written. S1c's spec
    /// §3.2 asked for it to show the login screen; that was wrong and was overruled (planner,
    /// 2026-08-05), because a signed-in account is still signed in and there is nowhere to send it
    /// until S9 builds the plan chooser — the shipping app has no such gate at all. `tvOSApp.apply(_:)`
    /// therefore maps **both** `.home` and `.choosePlan` to the main app.
    ///
    /// `resolveAuthDestination` is unchanged and still answers `.choosePlan`: it reports *what the
    /// session needs*, not what this build can show. The two assertions that matter here are that the
    /// answer is `.choosePlan` and that the session survived — a missing plan must never look like a
    /// missing session. The host's mapping is a three-case SwiftUI switch and is not host-testable.
    func testSuccessWithoutSubscriptionResolvesChoosePlanAndKeepsTheSession() async throws {
        try persistRealSession()
        let user = try Self.currentUser(activeSubscription: false, withPlaylist: false)

        let outcome = await boot(.succeed(user))

        XCTAssertEqual(outcome.destination, .choosePlan)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, "stored_token", "no plan is not the same as no session")
        XCTAssertTrue(
            store.authSnapshot().isAuthenticated,
            "the account is real and signed in — which is why the host enters the app"
        )
    }

    /// `loadSession()` drops a persisted guest, so the guest is back at the login screen — same as
    /// today, same as React.
    func testGuestBlobOnDiskRoutesToLoginAndIsDiscarded() async throws {
        try persistGuestSession()

        let outcome = await boot(.reject(APIError(kind: .http, status: 401, message: "unauthorized")))

        XCTAssertEqual(outcome.destination, .login)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertNil(store.token)
        XCTAssertFalse(store.isGuest)
        XCTAssertNil(try secureStore.data(forKey: SessionStore.storageKey))
    }

    /// A guest chosen *in this session* goes to Home without a `/v1/me` round trip — sending
    /// `Bearer guest_token` could only produce a 401 and undo the choice the user just made.
    func testLiveGuestSessionRoutesHomeWithoutValidating() async {
        await store.loadSession()
        store.login(
            user: SessionUser(email: SessionStore.guestEmail),
            token: SessionStore.guestToken,
            subscriptionPlan: .clear
        )
        let service = StubAuthService(result: .reject(APIError(kind: .http, status: 401, message: "unauthorized")))

        let outcome = await SessionBootstrapper(sessionStore: store, authService: service).resolve()

        XCTAssertEqual(outcome.destination, .home)
        XCTAssertFalse(outcome.didClearSession)
        XCTAssertEqual(store.token, SessionStore.guestToken)
        XCTAssertEqual(service.currentUserCallCount, 0, "a guest must not be validated")
    }

    // MARK: - The playlist hand-off

    /// The success path has to keep doing what the old parser did at `tvOSApp.swift:184-217`: hand the
    /// server's playlist to `PlaylistManager` and the KMP cache. `ZebraCore` cannot see either, so it
    /// reports the playlist and the host writes it.
    func testSuccessHandsTheServerPlaylistToTheHost() async throws {
        try persistRealSession()
        let user = try Self.currentUser(activeSubscription: true, withPlaylist: true)
        let received = Box<UserSelectedPlaylist?>(nil)

        await store.loadSession()
        _ = await makeBootstrapper(.succeed(user), onServerPlaylist: { received.value = $0 }).resolve()

        XCTAssertEqual(received.value?.id, "pl_1")
        XCTAssertEqual(received.value?.username, "user")
        XCTAssertEqual(received.value?.password, "pw")
    }

    func testSuccessWithoutAPlaylistDoesNotCallTheHost() async throws {
        try persistRealSession()
        let user = try Self.currentUser(activeSubscription: true, withPlaylist: false)
        let received = Box<UserSelectedPlaylist?>(nil)

        await store.loadSession()
        _ = await makeBootstrapper(.succeed(user), onServerPlaylist: { received.value = $0 }).resolve()

        XCTAssertNil(received.value)
    }

    // MARK: - The server's playlist goes through `hasValidSelectedPlaylist` first
    //
    // React does this on all three of its `/v1/me` sync paths — `Splash.screen.tsx:56-58`,
    // `useAuthRefresh.ts:51-53`, `sync-auth-from-current-user.ts:28-30`.

    /// The reported bug, end to end from the wire: staging sends `"title": null` on a working
    /// playlist, and Home must come up with no header card at all.
    func testAPlaylistWithANullTitleSurvivesAndClearsTheHeaderCard() async throws {
        try persistRealSession()
        let user = try Self.currentUser(json: Self.meJSON(title: "null"))
        let received = Box<UserSelectedPlaylist?>(nil)

        await store.loadSession()
        _ = await makeBootstrapper(.succeed(user), onServerPlaylist: { received.value = $0 }).resolve()

        XCTAssertEqual(store.selectedPlaylist?.id, "pl_1")
        XCTAssertEqual(received.value?.id, "pl_1")
        XCTAssertEqual(resolveHomeHeaderCard(store.authSnapshot()), HomeHeaderCard.none)
    }

    /// A placeholder record must **clear** the stored playlist rather than become it.
    func testAPlaceholderPlaylistIsNotStoredAndIsNotHandedToTheHost() async throws {
        try persistRealSession()
        let user = try Self.currentUser(json: Self.meJSON(providerUrl: #""""#, username: #""""#))
        let received = Box<UserSelectedPlaylist?>(nil)

        await store.loadSession()
        _ = await makeBootstrapper(.succeed(user), onServerPlaylist: { received.value = $0 }).resolve()

        XCTAssertNil(store.selectedPlaylist, "React stores null for a playlist that fails validation")
        XCTAssertNil(received.value, "and never hands one to PlaylistManager")
        XCTAssertEqual(resolveHomeHeaderCard(store.authSnapshot()), .addPlaylist)
    }
    // MARK: - Mid-session refresh (the playlist switch)

    /// The point of `refreshSession`: the *new* selected playlist reaches the credentials sink.
    func testRefreshAfterPlaylistSwitchFeedsTheNewPlaylistToTheSink() async throws {
        try persistRealSession()
        await store.loadSession()

        var sunk: [UserSelectedPlaylist] = []
        let bootstrapper = makeBootstrapper(
            .succeed(try Self.currentUser(activeSubscription: true, withPlaylist: true)),
            onServerPlaylist: { sunk.append($0) }
        )

        let didRefresh = await bootstrapper.refreshSession()

        XCTAssertTrue(didRefresh)
        XCTAssertEqual(sunk.count, 1, "the EPG credentials come from this sink and nowhere else")
        XCTAssertEqual(sunk.first?.username, "user")
        XCTAssertEqual(store.selectedPlaylist?.id, "pl_1")
    }

    /// ⚠️ **A 401 here does not sign the user out**, unlike `resolve`. Dropping someone to the login
    /// screen because a refresh failed right after they tapped a playlist is a worse answer than a stale
    /// header, and React's handler is a `console.error` and nothing else (`Playlist.screen.tsx:105-107`).
    func testRefreshSwallowsA401AndKeepsTheSession() async throws {
        try persistRealSession()
        await store.loadSession()

        let bootstrapper = makeBootstrapper(.reject(APIError(kind: .http, status: 401, message: "nope")))
        let didRefresh = await bootstrapper.refreshSession()

        XCTAssertFalse(didRefresh)
        XCTAssertEqual(store.token, "stored_token", "the refresh path is not a verdict on the token")
    }

    /// A guest has no server-side session, so there is nothing to re-read — and `/v1/me` with
    /// `Bearer guest_token` would only 401. Same reasoning as `resolve`'s guest row.
    func testRefreshSkipsGuestsWithoutCallingTheServer() async throws {
        try persistGuestSession()
        await store.loadSession()

        let stub = StubAuthService(result: .succeed(try Self.currentUser(activeSubscription: true, withPlaylist: true)))
        let bootstrapper = SessionBootstrapper(sessionStore: store, authService: stub)

        let didRefresh = await bootstrapper.refreshSession()

        XCTAssertFalse(didRefresh)
        XCTAssertEqual(stub.currentUserCallCount, 0)
    }
}

private final class StubAuthService: AuthServiceProtocol, @unchecked Sendable {
    enum Result {
        case succeed(CurrentUserData)
        case reject(any Error)
    }

    private let result: Result
    private let lock = NSLock()
    private var calls = 0

    init(result: Result) {
        self.result = result
    }

    var currentUserCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    /// Synchronous on purpose: `NSLock` is unavailable from an `async` context.
    private func recordCall() {
        lock.lock()
        calls += 1
        lock.unlock()
    }

    func currentUser() async throws -> CurrentUserData {
        recordCall()

        switch result {
        case .succeed(let user): return user
        case .reject(let error): throw error
        }
    }

    func loginOrRegister(email: String) async throws -> LoginOrRegisterResults {
        throw AuthServiceError.unsuccessful(message: "not used")
    }

    func deleteAccount() async throws {
        throw AuthServiceError.unsuccessful(message: "not used")
    }
}

/// Lets a `@MainActor` closure record into a local without capturing `inout` state.
@MainActor
private final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}
