import XCTest
@testable import ZebraCore

/// `PersistedSessionReader` is transition scaffolding (see its file header), but it decides what token
/// Home sends and which header card it shows, so its behavior is worth pinning — and pinning it is what
/// makes S11's deletion of the file verifiable rather than hopeful.
@MainActor
final class PersistedSessionReaderTests: XCTestCase {

    func testItReadsExactlyWhatSessionStoreWrote() async throws {
        let store = InMemorySecureStore()
        let session = SessionStore(secureStore: store)
        session.login(
            user: SessionUser(email: "a@b.com", firstName: "Ada"),
            token: "real-token",
            subscriptionPlan: .set(activeSubscription)
        )

        let reader = PersistedSessionReader(store: store)

        XCTAssertEqual(reader.snapshot()?.token, "real-token")
        XCTAssertEqual(reader.token(), "real-token")
        XCTAssertFalse(reader.inferredIsGuest)

        let snapshot = reader.authSnapshot()
        XCTAssertTrue(snapshot.isAuthenticated)
        XCTAssertFalse(snapshot.isGuest)
        XCTAssertTrue(snapshot.subscriptionActive)
    }

    /// No blob means a guest, inside the app — and a guest must still send `guest_token` or every feed
    /// request goes out unauthenticated.
    func testAnEmptyStoreReadsAsAGuestHoldingTheGuestToken() {
        let reader = PersistedSessionReader(store: InMemorySecureStore())

        XCTAssertNil(reader.snapshot())
        XCTAssertTrue(reader.inferredIsGuest)
        XCTAssertEqual(reader.token(), SessionStore.guestToken)

        let snapshot = reader.authSnapshot()
        XCTAssertTrue(snapshot.isGuest)
        XCTAssertFalse(snapshot.isAuthenticated, "a guest is not a real account")
        XCTAssertEqual(
            resolveHomeHeaderCard(snapshot),
            .getStarted,
            "the whole point of inferring the flag: without it this would answer .renewPlan"
        )
    }

    func testAnUnreadableBlobIsTreatedAsNoSession() {
        let store = InMemorySecureStore(storage: [SessionStore.storageKey: Data("not json".utf8)])
        let reader = PersistedSessionReader(store: store)

        XCTAssertNil(reader.snapshot())
        XCTAssertTrue(reader.inferredIsGuest)
    }

    func testAnExplicitGuestFlagOverridesTheInference() {
        let store = InMemorySecureStore()
        let reader = PersistedSessionReader(store: store)

        // What S11 will call once the real `SessionStore` reaches the environment.
        XCTAssertNil(reader.token(isGuest: false), "no session and not a guest → no token at all")
        XCTAssertEqual(reader.token(isGuest: true), SessionStore.guestToken)
    }

    func testTheHeaderCardFollowsThePersistedSubscriptionAndPlaylist() async throws {
        let store = InMemorySecureStore()
        let session = SessionStore(secureStore: store)
        session.login(
            user: SessionUser(email: "a@b.com"),
            token: "real-token",
            subscriptionPlan: .set(activeSubscription)
        )

        // Active plan, no playlist → the add-playlist prompt.
        let reader = PersistedSessionReader(store: store)
        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), .addPlaylist)
    }

    // MARK: - React's header-card table, over the path Home actually uses
    //
    // `AuthFlowTests` pins `resolveHomeHeaderCard` against hand-built snapshots. These pin the same
    // five branches against the *inputs* — a real `SessionStore.login`, a real Keychain blob, and the
    // reader Home builds its snapshot from — because the reported bug was in the inputs, not the rule.
    //
    // React: `auth-flow.ts:147-153`.

    /// Guest — `auth-flow.ts:148`. No blob at all, which is what a guest login leaves behind.
    func testTableGuestSeesGetStarted() {
        let reader = PersistedSessionReader(store: InMemorySecureStore())

        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), .getStarted)
    }

    /// No active subscription — `auth-flow.ts:149`. Outranks the missing playlist below it.
    func testTableLapsedSubscriberSeesRenewPlanEvenWithAPlaylist() throws {
        let reader = try readerAfterLogin(
            subscription: .set(inactiveSubscription),
            playlist: validPlaylist()
        )

        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), .renewPlan)
    }

    /// Active subscription, no playlist — `auth-flow.ts:150`.
    func testTableActiveSubscriberWithoutAPlaylistSeesAddPlaylist() throws {
        let reader = try readerAfterLogin(subscription: .set(activeSubscription), playlist: nil)

        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), .addPlaylist)
    }

    /// A placeholder playlist is not a playlist — `selected-playlist.ts:7-16`.
    func testTablePlaceholderPlaylistStillSeesAddPlaylist() throws {
        let reader = try readerAfterLogin(
            subscription: .set(activeSubscription),
            playlist: UserSelectedPlaylist(id: "pl_placeholder", providerUrl: "", username: "")
        )

        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), .addPlaylist)
    }

    /// Active subscription, expired playlist — `auth-flow.ts:151`.
    func testTableExpiredPlaylistSeesManagePlaylist() throws {
        let reader = try readerAfterLogin(
            subscription: .set(activeSubscription),
            playlist: validPlaylist(expireAt: "2000-01-01T00:00:00.000Z")
        )

        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), .managePlaylist)
    }

    /// Everything in place — `auth-flow.ts:152`. **This is the reported bug.**
    func testTableFullySetUpSubscriberSeesNoCard() throws {
        let reader = try readerAfterLogin(
            subscription: .set(activeSubscription),
            playlist: validPlaylist()
        )

        let snapshot = reader.authSnapshot()
        XCTAssertTrue(snapshot.hasPlaylist, "the playlist has to survive the Keychain round trip")
        XCTAssertEqual(resolveHomeHeaderCard(snapshot), HomeHeaderCard.none)
        XCTAssertTrue(qualifiesForWelcomeBackToast(snapshot))
    }

    /// A playlist with no `expireAt` is not expired — `format-expiration.ts:15-17`.
    func testTablePlaylistWithoutAnExpirySeesNoCard() throws {
        let reader = try readerAfterLogin(
            subscription: .set(activeSubscription),
            playlist: validPlaylist(expireAt: "")
        )

        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), HomeHeaderCard.none)
    }

    /// The regression, decoded from the wire rather than hand-built: staging's `"title": null`
    /// playlist has to reach the blob and answer `.none`.
    func testTablePlaylistDecodedFromAMePayloadWithNullTitleSeesNoCard() throws {
        let body = Data(
            #"""
            {
              "status": 200, "success": true,
              "results": { "data": {
                "email": "owner@example.com",
                "selectedPlaylist": {
                  "id": "pl_null_title", "userId": "u_9",
                  "providerUrl": "http://provider.example.com:8080",
                  "title": null, "isSelected": true, "status": "success",
                  "username": "owner", "expireAt": "2099-01-01T00:00:00.000Z"
                }
              } }
            }
            """#.utf8
        )
        let wirePlaylist = try XCTUnwrap(
            try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: body).results?.data?.selectedPlaylist
        )

        let reader = try readerAfterLogin(subscription: .set(activeSubscription), playlist: wirePlaylist)

        XCTAssertEqual(resolveHomeHeaderCard(reader.authSnapshot()), HomeHeaderCard.none)
    }

    // MARK: - Helpers

    /// Persists a session through the real `SessionStore` and hands back a reader over the same blob —
    /// the exact path `HomeEnvironment.authSnapshot()` takes.
    private func readerAfterLogin(
        subscription: SubscriptionUpdate,
        playlist: UserSelectedPlaylist?
    ) throws -> PersistedSessionReader {
        let store = InMemorySecureStore()
        let session = SessionStore(secureStore: store)
        session.login(
            user: SessionUser(email: "owner@example.com", firstName: "Ada"),
            token: "real-token",
            selectedPlaylist: playlist,
            subscriptionPlan: subscription
        )
        return PersistedSessionReader(store: store)
    }

    private func validPlaylist(expireAt: String = "2099-01-01T00:00:00.000Z") -> UserSelectedPlaylist {
        UserSelectedPlaylist(
            id: "pl_1",
            providerUrl: "http://provider.example.com:8080",
            expireAt: expireAt,
            username: "owner"
        )
    }

    private var inactiveSubscription: SubscriptionData {
        let json = #"{"hasActiveSubscription":false,"status":"canceled","hasUsedFreeTrial":true}"#
        // swiftlint:disable:next force_try — a literal fixture in a test.
        return try! JSONDecoder().decode(SubscriptionData.self, from: Data(json.utf8))
    }

    private var activeSubscription: SubscriptionData {
        // `hasActiveSubscription` is the field `hasActiveSubscriptionAccess` checks first.
        let json = #"{"hasActiveSubscription":true,"status":"active"}"#
        // swiftlint:disable:next force_try — a literal fixture in a test.
        return try! JSONDecoder().decode(SubscriptionData.self, from: Data(json.utf8))
    }

    /// A throwaway `UserDefaults` so the legacy KMP mirror never touches the host's real domain.
    private func throwawayDefaults() -> UserDefaults {
        UserDefaults(suiteName: "PersistedSessionReaderTests-\(UUID().uuidString)") ?? .standard
    }
}
