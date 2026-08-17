import XCTest
import ZebraCore
@testable import FeatureHome

/// The ladder in front of the Favorites feed — `Favorites.screen.tsx:171-207`.
///
/// The **order** is the substance of these tests, not the individual answers: React's four early returns
/// overlap (a guest has no playlist and no favourites either), so which one wins is the whole decision.
final class FavoritesScreenStateTests: XCTestCase {

    private func snapshot(
        isGuest: Bool = false,
        hasPlaylist: Bool = true
    ) -> AuthSnapshot {
        AuthSnapshot(
            isAuthenticated: !isGuest,
            isGuest: isGuest,
            subscriptionActive: true,
            hasUsedFreeTrial: false,
            hasPlaylist: hasPlaylist,
            playlistExpired: false
        )
    }

    // MARK: - The ladder

    /// `:171` — the shimmer branch. Ours is the moment before the cache has been read, which is a frame
    /// rather than a round trip, but it is the same rung: nothing is known yet, so nothing is claimed.
    func testNoSessionYetIsLoading() {
        XCTAssertEqual(FavoritesScreenState.resolve(snapshot: nil, rowCount: 0), .loading)
        XCTAssertEqual(FavoritesScreenState.resolve(snapshot: nil, rowCount: 3), .loading)
    }

    /// `:179`, and it comes **before** the playlist gate at `:189`. A guest has no playlist either, so the
    /// reverse order would show every guest an *add a playlist* prompt instead of a sign-in one.
    func testGuestOutranksTheMissingPlaylist() {
        XCTAssertEqual(
            FavoritesScreenState.resolve(snapshot: snapshot(isGuest: true, hasPlaylist: false), rowCount: 0),
            .guest
        )
    }

    /// A guest with favourites still gets the guest screen — React returns before it ever looks at the
    /// list, and the query is `enabled: !isGuest` anyway (`:55`).
    func testGuestOutranksHavingRows() {
        XCTAssertEqual(
            FavoritesScreenState.resolve(snapshot: snapshot(isGuest: true), rowCount: 2),
            .guest
        )
    }

    /// `:189` — React's own comment: *"No active playlist — same gate as Lives (do not confuse with 'no
    /// favorites')"*. It is a different screen from `.empty`: this one offers a way out.
    func testNoPlaylistIsItsOwnState() {
        let state = FavoritesScreenState.resolve(snapshot: snapshot(hasPlaylist: false), rowCount: 0)

        XCTAssertEqual(state, .noPlaylist)
        XCTAssertEqual(state.message?.action, .managePlaylists)
    }

    /// `:199` — a set-up account that has simply saved nothing.
    func testEverythingInPlaceButNothingSavedIsEmpty() {
        XCTAssertEqual(FavoritesScreenState.resolve(snapshot: snapshot(), rowCount: 0), .empty)
    }

    func testRowsMeanContent() {
        XCTAssertEqual(FavoritesScreenState.resolve(snapshot: snapshot(), rowCount: 1), .content)
    }

    // MARK: - Copy

    /// React's strings, verbatim from the three call sites. The shipped tvOS screen's own three are
    /// different and are recorded on `FavoritesEmptyMessage` rather than shipped; if the owner prefers
    /// them, this test is the single place that changes.
    func testCopyIsReacts() {
        XCTAssertEqual(
            FavoritesScreenState.guest.message?.title,
            "Your Favorites Will Appear Here"
        )
        XCTAssertEqual(
            FavoritesScreenState.guest.message?.body,
            "Sign in to save movies, shows, and channels"
        )
        XCTAssertEqual(FavoritesScreenState.noPlaylist.message?.title, "No favorites yet")
        XCTAssertEqual(
            FavoritesScreenState.noPlaylist.message?.body,
            "Add a playlist to start saving favorites."
        )
        XCTAssertEqual(FavoritesScreenState.empty.message?.title, "No favorites yet")
        XCTAssertEqual(
            FavoritesScreenState.empty.message?.body,
            "Save movies, shows, and channels to find them here."
        )
    }

    /// `showManagePlaylists={false}` at `:204`. The empty library is the one state that deliberately
    /// offers nothing to press — which is exactly why `FavoritesPlaceholderView` still needs its
    /// invisible focus trap.
    func testTheEmptyLibraryOffersNoButton() {
        XCTAssertNil(FavoritesScreenState.empty.message?.action)
        XCTAssertEqual(FavoritesScreenState.guest.message?.action, .signIn)
    }

    func testTheTwoStatesWithAFeedSayNothing() {
        XCTAssertNil(FavoritesScreenState.loading.message)
        XCTAssertNil(FavoritesScreenState.content.message)
    }

    func testButtonTitlesAreReacts() {
        XCTAssertEqual(FavoritesEmptyAction.signIn.title, "Login")
        XCTAssertEqual(FavoritesEmptyAction.managePlaylists.title, "Manage Playlists")
    }
}
