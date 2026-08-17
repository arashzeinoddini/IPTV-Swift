import XCTest
@testable import FeatureHome
@testable import ZebraCore

/// **Where the feed graph reads the session from, and why the answer changes at boot.**
///
/// `FeedGraph` used to hold a `PersistedSessionReader` and answer every `authSnapshot()` from the Keychain
/// blob. That is correct in `init` — it runs before `boot()`, so the blob is the only truth there is, and
/// seeding the query cache's identity from it is the whole of KI-41. It is wrong afterwards, because
/// `SessionStore` deliberately holds state the blob never sees.
///
/// The state in question is `updateSelectedPlaylist`, which patches memory and does not persist. That is
/// faithful — React's `updateSelectedPlaylist` calls `set` with no save, unlike its `setSelectedPlaylist`
/// (`auth.store.ts:262-287`) — and it is the **only** writer of the hourly provider-expiry refresh
/// (`PlaylistExpiryService`). So a provider whose subscription had lapsed since the last playlist sync was
/// invisible to `resolveHomeHeaderCard`: the refresh landed in the store and Home read disk.
@MainActor
final class FeedGraphSessionSourceTests: XCTestCase {

    private func makeStore(secureStore: InMemorySecureStore) -> SessionStore {
        SessionStore(secureStore: secureStore)
    }

    private func playlist(expireAt: String, status: String) -> UserSelectedPlaylist {
        UserSelectedPlaylist(
            id: "pl_1",
            userId: "u_1",
            providerUrl: "https://provider.example.com",
            title: "Playlist",
            isSelected: true,
            status: status,
            expireAt: expireAt,
            password: "pw",
            username: "user"
        )
    }

    /// The regression this exists for: an in-memory expiry patch has to reach the header card.
    func testAdoptedSessionSeesAnExpiryPatchThatWasNeverPersisted() throws {
        let secureStore = InMemorySecureStore()
        let session = makeStore(secureStore: secureStore)
        session.login(
            user: SessionUser(email: "a@b.com", firstName: "Ada"),
            token: "tok",
            selectedPlaylist: playlist(expireAt: "2099-01-01T00:00:00Z", status: "success"),
            subscriptionPlan: .clear
        )

        let graph = FeedGraph(persister: InMemoryQueryPersister())
        graph.adopt(session: session)

        XCTAssertFalse(graph.authSnapshot().playlistExpired, "not expired yet")

        // What `PlaylistExpiryService` does when the provider says the account has lapsed. Memory only —
        // the persisted blob still carries 2099.
        session.updateSelectedPlaylist(expireAt: "2020-01-01T00:00:00Z", status: "expired")

        XCTAssertTrue(
            graph.authSnapshot().playlistExpired,
            "the hourly provider-expiry refresh only ever writes to memory; reading disk cannot see it"
        )
    }

    /// The other half: without a store, `init`-time behaviour is unchanged, because that is the moment the
    /// blob is right.
    func testWithoutAnAdoptedSessionItStillReadsThePersistedBlob() throws {
        let secureStore = InMemorySecureStore()
        let writer = makeStore(secureStore: secureStore)
        writer.login(
            user: SessionUser(email: "a@b.com", firstName: "Ada"),
            token: "tok_persisted",
            selectedPlaylist: playlist(expireAt: "2099-01-01T00:00:00Z", status: "success"),
            subscriptionPlan: .clear
        )

        let graph = FeedGraph(
            sessionReader: PersistedSessionReader(store: secureStore),
            persister: InMemoryQueryPersister()
        )

        XCTAssertFalse(graph.authSnapshot().playlistExpired)
        XCTAssertTrue(graph.authSnapshot().isAuthenticated, "the blob is a real session")
    }

    /// `adopt` refreshes the token as it lands, so a graph built before `loadSession()` is not left
    /// pointing at whatever the blob happened to hold.
    func testAdoptRefreshesTheTokenImmediately() throws {
        let session = makeStore(secureStore: InMemorySecureStore())
        session.login(user: SessionUser(email: "a@b.com", firstName: "Ada"), token: "tok_live")

        let graph = FeedGraph(persister: InMemoryQueryPersister())
        graph.adopt(session: session)

        XCTAssertEqual(graph.authSnapshot().isAuthenticated, true)
    }
}
