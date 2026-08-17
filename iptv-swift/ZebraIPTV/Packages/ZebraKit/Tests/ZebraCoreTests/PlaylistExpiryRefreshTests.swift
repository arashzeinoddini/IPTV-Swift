import XCTest
@testable import ZebraCore

/// When to ask the provider whether the playlist has expired.
///
/// This exists because `ProviderAccountStatus.expDate` was ported and read by nothing — the same signal
/// that `searchId` gave. A field with no consumer is a behaviour that was missed.
final class PlaylistExpiryRefreshTests: XCTestCase {

    private let account = XtreamAccount(providerUrl: "http://p", username: "u", password: "p")
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testTheFirstEverCheckHappens() {
        XCTAssertTrue(PlaylistExpiryRefresh.shouldCheck(credentials: account, last: nil, now: now))
    }

    func testAsksAgainAfterAnHour() {
        let justOver = PlaylistExpiryRefresh.LastCheck(
            playlistHash: PlaylistExpiryRefresh.hash(account),
            checkedAt: now.addingTimeInterval(-3601)
        )
        XCTAssertTrue(PlaylistExpiryRefresh.shouldCheck(credentials: account, last: justOver, now: now))
    }

    func testDoesNotAskInsideTheHour() {
        let recent = PlaylistExpiryRefresh.LastCheck(
            playlistHash: PlaylistExpiryRefresh.hash(account),
            checkedAt: now.addingTimeInterval(-3599)
        )
        XCTAssertFalse(PlaylistExpiryRefresh.shouldCheck(credentials: account, last: recent, now: now))
    }

    /// The important one: a different provider account's expiry has nothing to do with the last one's,
    /// so switching playlists asks at once rather than waiting out the hour.
    func testADifferentPlaylistIsCheckedImmediately() {
        let recent = PlaylistExpiryRefresh.LastCheck(
            playlistHash: PlaylistExpiryRefresh.hash(account),
            checkedAt: now.addingTimeInterval(-60)
        )
        let other = XtreamAccount(providerUrl: "http://p", username: "someone-else", password: "p")
        XCTAssertTrue(PlaylistExpiryRefresh.shouldCheck(credentials: other, last: recent, now: now))
    }

    /// The identity is the credentials, not the playlist row — the same provider re-added under a new id
    /// is the same account, and the same password changed is not.
    func testTheIdentityIsTheCredentials() {
        XCTAssertEqual(PlaylistExpiryRefresh.hash(account), PlaylistExpiryRefresh.hash(account))
        XCTAssertNotEqual(
            PlaylistExpiryRefresh.hash(account),
            PlaylistExpiryRefresh.hash(
                XtreamAccount(providerUrl: "http://p", username: "u", password: "changed")
            )
        )
    }
}
