import XCTest
@testable import ZebraCore

/// The pure auth-flow decision functions (T1.3 §6), ported test-for-test from the web client's
/// `auth-flow.test.ts` — all 38 cases — plus the gap cases §7.1 asks for on top.
///
/// Everything here is deterministic: `now` is a fixed instant and is injected into every function
/// that looks at time.
final class AuthFlowTests: XCTestCase {
    // MARK: - Fixtures (mirroring the React test helpers exactly)

    /// 2026-01-01T00:00:00Z. Fixed so `FUTURE` / `PAST` never drift.
    private static let now = Date(timeIntervalSince1970: 1_767_225_600)
    private static let future = LenientDate.isoString(from: now.addingTimeInterval(30 * 86_400))
    private static let past = LenientDate.isoString(from: now.addingTimeInterval(-30 * 86_400))

    private var now: Date { Self.now }
    private var future: String { Self.future }
    private var past: String { Self.past }

    private func makeSubscription(
        tier: String = "free",
        status: String = "free",
        provider: String = "none",
        plan: PaymentPlan? = nil,
        currentPeriodStart: String? = nil,
        currentPeriodEnd: String? = nil,
        cancelAtPeriodEnd: Bool = false,
        canceledAt: String? = nil,
        isOnFreeTrial: Bool = false,
        hasUsedFreeTrial: Bool = false,
        hasActiveSubscription: Bool = false
    ) -> SubscriptionData {
        SubscriptionData(
            tier: tier,
            status: status,
            provider: provider,
            plan: plan,
            currentPeriodStart: currentPeriodStart,
            currentPeriodEnd: currentPeriodEnd,
            cancelAtPeriodEnd: cancelAtPeriodEnd,
            canceledAt: canceledAt,
            isOnFreeTrial: isOnFreeTrial,
            hasUsedFreeTrial: hasUsedFreeTrial,
            hasActiveSubscription: hasActiveSubscription
        )
    }

    private func makePlaylist(
        id: String = "pl_1",
        providerUrl: String = "https://example.com",
        username: String = "user",
        expireAt: String? = nil
    ) -> UserSelectedPlaylist {
        UserSelectedPlaylist(
            id: id,
            userId: "u_1",
            providerUrl: providerUrl,
            title: "Playlist",
            isSelected: true,
            status: "success",
            expireAt: expireAt ?? future,
            vodCount: 1,
            seriesCount: 1,
            liveCount: 1,
            sameGroupId: "g_1",
            errorMessage: nil,
            lastSyncAt: past,
            createdAt: past,
            updatedAt: past,
            timezone: "UTC",
            exp_date: "",
            password: "p",
            username: username,
            created_at: past,
            active_cons: "0",
            max_connections: "1",
            allowed_output_formats: ["m3u8"]
        )
    }

    /// The React `snap()` helper: an authenticated, non-guest, no-access, no-playlist user.
    private func snap(
        isAuthenticated: Bool = true,
        isGuest: Bool = false,
        subscriptionActive: Bool = false,
        hasUsedFreeTrial: Bool = false,
        hasPlaylist: Bool = false,
        playlistExpired: Bool = false
    ) -> AuthSnapshot {
        AuthSnapshot(
            isAuthenticated: isAuthenticated,
            isGuest: isGuest,
            subscriptionActive: subscriptionActive,
            hasUsedFreeTrial: hasUsedFreeTrial,
            hasPlaylist: hasPlaylist,
            playlistExpired: playlistExpired
        )
    }

    private func buildSnapshot(
        token: String? = "tok_1",
        isGuest: Bool = false,
        subscription: SubscriptionData? = nil,
        selectedPlaylist: UserSelectedPlaylist? = nil,
        isOnFreeTrial: Bool = false
    ) -> AuthSnapshot {
        buildAuthSnapshot(
            token: token,
            isGuest: isGuest,
            subscription: subscription,
            selectedPlaylist: selectedPlaylist,
            isOnFreeTrial: isOnFreeTrial,
            now: now
        )
    }

    // MARK: - buildAuthSnapshot (10 cases)

    func testGuestTokenIsGuestAndNotAuthenticated() {
        let snapshot = buildSnapshot(token: SessionStore.guestToken, isGuest: true)

        XCTAssertTrue(snapshot.isGuest)
        XCTAssertFalse(snapshot.isAuthenticated)
    }

    func testRealTokenAndNonGuestIsAuthenticated() {
        let snapshot = buildSnapshot(token: "tok_1", isGuest: false)

        XCTAssertTrue(snapshot.isAuthenticated)
        XCTAssertFalse(snapshot.isGuest)
    }

    func testMissingTokenIsNotAuthenticated() {
        XCTAssertFalse(buildSnapshot(token: nil).isAuthenticated)
        // An empty token is as good as no token.
        XCTAssertFalse(buildSnapshot(token: "").isAuthenticated)
    }

    func testHasActiveSubscriptionMakesSubscriptionActive() {
        let snapshot = buildSnapshot(subscription: makeSubscription(hasActiveSubscription: true))

        XCTAssertTrue(snapshot.subscriptionActive)
    }

    func testFreeTrialSubscriptionMakesSubscriptionActive() {
        let snapshot = buildSnapshot(
            subscription: makeSubscription(status: "trialing", isOnFreeTrial: true)
        )

        XCTAssertTrue(snapshot.subscriptionActive)
    }

    func testIsOnFreeTrialOverrideMakesSubscriptionActive() {
        let snapshot = buildSnapshot(subscription: makeSubscription(), isOnFreeTrial: true)

        XCTAssertTrue(snapshot.subscriptionActive)
    }

    func testPlaceholderPlaylistIsNotAValidPlaylist() {
        let placeholder = makePlaylist(id: "", providerUrl: "", username: "")

        let snapshot = buildSnapshot(selectedPlaylist: placeholder)

        XCTAssertFalse(snapshot.hasPlaylist)
        XCTAssertFalse(snapshot.playlistExpired)
    }

    func testValidPlaylistWithFutureExpiryIsNotExpired() {
        let snapshot = buildSnapshot(selectedPlaylist: makePlaylist(expireAt: future))

        XCTAssertTrue(snapshot.hasPlaylist)
        XCTAssertFalse(snapshot.playlistExpired)
    }

    func testValidPlaylistWithPastExpiryIsExpired() {
        let snapshot = buildSnapshot(selectedPlaylist: makePlaylist(expireAt: past))

        XCTAssertTrue(snapshot.hasPlaylist)
        XCTAssertTrue(snapshot.playlistExpired)
    }

    func testSubscriptionHasUsedFreeTrialIsSurfaced() {
        let snapshot = buildSnapshot(subscription: makeSubscription(hasUsedFreeTrial: true))

        XCTAssertTrue(snapshot.hasUsedFreeTrial)
    }

    // MARK: - resolveAuthDestination (5 cases)

    func testUnauthenticatedGoesToLogin() {
        XCTAssertEqual(resolveAuthDestination(snap(isAuthenticated: false)), .login)
    }

    func testGuestGoesHomeEvenWhenNotAuthenticated() {
        // Order matters: the guest check runs before the !isAuthenticated check.
        XCTAssertEqual(resolveAuthDestination(snap(isAuthenticated: false, isGuest: true)), .home)
    }

    func testActiveSubscriptionGoesHome() {
        XCTAssertEqual(resolveAuthDestination(snap(subscriptionActive: true)), .home)
    }

    func testInactiveSubscriptionWithUnusedTrialGoesToChoosePlan() {
        XCTAssertEqual(
            resolveAuthDestination(snap(subscriptionActive: false, hasUsedFreeTrial: false)),
            .choosePlan
        )
    }

    func testInactiveSubscriptionWithUsedTrialGoesToChoosePlan() {
        XCTAssertEqual(
            resolveAuthDestination(snap(subscriptionActive: false, hasUsedFreeTrial: true)),
            .choosePlan
        )
    }

    // MARK: - resolveChoosePlanVariant (2 cases)

    func testUnusedTrialShowsFreeTrialVariant() {
        XCTAssertEqual(resolveChoosePlanVariant(snap(hasUsedFreeTrial: false)), .freeTrial)
    }

    func testUsedTrialShowsExpiredVariant() {
        XCTAssertEqual(resolveChoosePlanVariant(snap(hasUsedFreeTrial: true)), .expired)
    }

    // MARK: - isChoosePlanLocked (4 cases)

    func testChoosePlanIsLockedForInactiveSubscriberWithUnusedTrial() {
        XCTAssertTrue(isChoosePlanLocked(snap(subscriptionActive: false, hasUsedFreeTrial: false)))
    }

    func testChoosePlanIsUnlockedOnceTheTrialHasBeenUsed() {
        XCTAssertFalse(isChoosePlanLocked(snap(subscriptionActive: false, hasUsedFreeTrial: true)))
    }

    func testChoosePlanIsUnlockedForActiveSubscriber() {
        XCTAssertFalse(isChoosePlanLocked(snap(subscriptionActive: true)))
    }

    func testChoosePlanIsUnlockedForGuest() {
        XCTAssertFalse(isChoosePlanLocked(snap(isAuthenticated: false, isGuest: true)))
    }

    // MARK: - resolveHomeHeaderCard (5 cases)

    func testGuestSeesGetStartedCard() {
        XCTAssertEqual(resolveHomeHeaderCard(snap(isAuthenticated: false, isGuest: true)), .getStarted)
    }

    func testInactiveSubscriptionSeesRenewPlanCard() {
        XCTAssertEqual(resolveHomeHeaderCard(snap(subscriptionActive: false)), .renewPlan)
    }

    func testActiveSubscriberWithoutPlaylistSeesAddPlaylistCard() {
        XCTAssertEqual(
            resolveHomeHeaderCard(snap(subscriptionActive: true, hasPlaylist: false)),
            .addPlaylist
        )
    }

    func testActiveSubscriberWithExpiredPlaylistSeesManagePlaylistCard() {
        XCTAssertEqual(
            resolveHomeHeaderCard(
                snap(subscriptionActive: true, hasPlaylist: true, playlistExpired: true)
            ),
            .managePlaylist
        )
    }

    func testFullySetUpSubscriberSeesNoCard() {
        XCTAssertEqual(
            resolveHomeHeaderCard(
                snap(subscriptionActive: true, hasPlaylist: true, playlistExpired: false)
            ),
            HomeHeaderCard.none
        )
    }

    // MARK: - qualifiesForWelcomeBackToast (4 cases)

    func testWelcomeBackToastFiresForFullySetUpSubscriber() {
        XCTAssertTrue(
            qualifiesForWelcomeBackToast(
                snap(subscriptionActive: true, hasPlaylist: true, playlistExpired: false)
            )
        )
    }

    func testWelcomeBackToastIsSuppressedWithoutPlaylist() {
        XCTAssertFalse(qualifiesForWelcomeBackToast(snap(subscriptionActive: true, hasPlaylist: false)))
    }

    func testWelcomeBackToastIsSuppressedForExpiredPlaylist() {
        XCTAssertFalse(
            qualifiesForWelcomeBackToast(
                snap(subscriptionActive: true, hasPlaylist: true, playlistExpired: true)
            )
        )
    }

    func testWelcomeBackToastIsSuppressedForGuest() {
        XCTAssertFalse(
            qualifiesForWelcomeBackToast(
                snap(
                    isAuthenticated: false,
                    isGuest: true,
                    subscriptionActive: true,
                    hasPlaylist: true
                )
            )
        )
    }

    // MARK: - End-to-end (8 cases)

    func testEndToEndNewFirstLogin() {
        let snapshot = buildSnapshot(
            subscription: makeSubscription(hasUsedFreeTrial: false, hasActiveSubscription: false)
        )

        XCTAssertEqual(resolveAuthDestination(snapshot), .choosePlan)
        XCTAssertEqual(resolveChoosePlanVariant(snapshot), .freeTrial)
        XCTAssertTrue(isChoosePlanLocked(snapshot))
    }

    func testEndToEndExpiredSubscriber() {
        let snapshot = buildSnapshot(
            subscription: makeSubscription(hasUsedFreeTrial: true, hasActiveSubscription: false)
        )

        XCTAssertEqual(resolveAuthDestination(snapshot), .choosePlan)
        XCTAssertEqual(resolveChoosePlanVariant(snapshot), .expired)
        XCTAssertFalse(isChoosePlanLocked(snapshot))
        XCTAssertEqual(resolveHomeHeaderCard(snapshot), .renewPlan)
    }

    func testEndToEndActiveSubscriberWithoutPlaylist() {
        let snapshot = buildSnapshot(subscription: makeSubscription(hasActiveSubscription: true))

        XCTAssertEqual(resolveAuthDestination(snapshot), .home)
        XCTAssertEqual(resolveHomeHeaderCard(snapshot), .addPlaylist)
        XCTAssertFalse(qualifiesForWelcomeBackToast(snapshot))
    }

    func testEndToEndActiveSubscriberWithExpiredPlaylist() {
        let snapshot = buildSnapshot(
            subscription: makeSubscription(hasActiveSubscription: true),
            selectedPlaylist: makePlaylist(expireAt: past)
        )

        XCTAssertEqual(resolveAuthDestination(snapshot), .home)
        XCTAssertEqual(resolveHomeHeaderCard(snapshot), .managePlaylist)
        XCTAssertFalse(qualifiesForWelcomeBackToast(snapshot))
    }

    func testEndToEndActiveSubscriberWithValidPlaylist() {
        let snapshot = buildSnapshot(
            subscription: makeSubscription(hasActiveSubscription: true),
            selectedPlaylist: makePlaylist(expireAt: future)
        )

        XCTAssertEqual(resolveAuthDestination(snapshot), .home)
        XCTAssertEqual(resolveHomeHeaderCard(snapshot), HomeHeaderCard.none)
        XCTAssertTrue(qualifiesForWelcomeBackToast(snapshot))
    }

    func testEndToEndTrialUserWithValidPlaylist() {
        let snapshot = buildSnapshot(
            subscription: makeSubscription(
                status: "trialing",
                isOnFreeTrial: true,
                hasUsedFreeTrial: true
            ),
            selectedPlaylist: makePlaylist(expireAt: future)
        )

        XCTAssertEqual(resolveAuthDestination(snapshot), .home)
        XCTAssertEqual(resolveHomeHeaderCard(snapshot), HomeHeaderCard.none)
    }

    func testEndToEndGuest() {
        let snapshot = buildSnapshot(
            token: SessionStore.guestToken,
            isGuest: true,
            subscription: nil,
            selectedPlaylist: nil
        )

        XCTAssertEqual(resolveAuthDestination(snapshot), .home)
        XCTAssertEqual(resolveHomeHeaderCard(snapshot), .getStarted)
    }

    func testEndToEndNotLoggedIn() {
        let snapshot = buildSnapshot(token: nil)

        XCTAssertEqual(resolveAuthDestination(snapshot), .login)
    }

    // MARK: - §7.1 gap cases React never covered

    func testPlaylistWithoutExpireAtStaysValidAndUnexpired() {
        let playlist = makePlaylist(expireAt: "")

        let snapshot = buildSnapshot(selectedPlaylist: playlist)

        XCTAssertTrue(snapshot.hasPlaylist)
        XCTAssertFalse(snapshot.playlistExpired)

        let expiration = formatExpiration(playlist.expireAt, now: now)
        XCTAssertEqual(expiration.text, "No expiration date")
        XCTAssertEqual(expiration.days, 0)
        XCTAssertFalse(expiration.isExpired)
    }

    func testWhitespaceOnlyPlaylistFieldsAreNotAValidPlaylist() {
        let snapshot = buildSnapshot(
            selectedPlaylist: makePlaylist(id: "  ", providerUrl: "\t", username: "\n")
        )

        XCTAssertFalse(snapshot.hasPlaylist)
    }

    func testNilSubscriptionWithFreeTrialOverrideIsActive() {
        let snapshot = buildSnapshot(subscription: nil, isOnFreeTrial: true)

        XCTAssertTrue(snapshot.subscriptionActive)
        // And without the override, a nil subscription grants nothing.
        XCTAssertFalse(buildSnapshot(subscription: nil).subscriptionActive)
    }

    func testFormatExpirationExpiredYesterday() {
        let info = formatExpiration(
            LenientDate.isoString(from: now.addingTimeInterval(-86_400)),
            now: now
        )

        XCTAssertEqual(info.days, -1)
        XCTAssertEqual(info.text, "Expired 1 day ago")
        XCTAssertTrue(info.isExpired)
    }

    func testFormatExpirationExpiredSeveralDaysAgo() {
        let info = formatExpiration(
            LenientDate.isoString(from: now.addingTimeInterval(-3 * 86_400)),
            now: now
        )

        XCTAssertEqual(info.days, -3)
        XCTAssertEqual(info.text, "Expired 3 days ago")
        XCTAssertTrue(info.isExpired)
    }

    func testFormatExpirationExpiresToday() {
        // Anything under 24 h in the future floors to zero.
        let info = formatExpiration(
            LenientDate.isoString(from: now.addingTimeInterval(23 * 3_600)),
            now: now
        )

        XCTAssertEqual(info.days, 0)
        XCTAssertEqual(info.text, "Expires today")
        XCTAssertFalse(info.isExpired)
    }

    func testFormatExpirationExpiresInOneDay() {
        let info = formatExpiration(
            LenientDate.isoString(from: now.addingTimeInterval(86_400)),
            now: now
        )

        XCTAssertEqual(info.days, 1)
        XCTAssertEqual(info.text, "Expires in 1 day")
        XCTAssertFalse(info.isExpired)
    }

    func testFormatExpirationExpiresInSeveralDays() {
        let info = formatExpiration(future, now: now)

        XCTAssertEqual(info.days, 30)
        XCTAssertEqual(info.text, "Expires in 30 days")
        XCTAssertFalse(info.isExpired)
    }

    func testFormatExpirationOfUnparseableDateIsNaNParity() {
        let info = formatExpiration("garbage", now: now)

        XCTAssertNil(info.days)
        XCTAssertEqual(info.text, "Expires in NaN days")
        XCTAssertFalse(info.isExpired)
    }

    func testFormatExpirationOfNilIsNoExpirationDate() {
        let info = formatExpiration(nil, now: now)

        XCTAssertEqual(info.days, 0)
        XCTAssertEqual(info.text, "No expiration date")
        XCTAssertFalse(info.isExpired)
    }

    func testFormatExpirationAcceptsUnixSecondsString() {
        // KI-20: `expireAt` is sometimes populated from the provider's `exp_date`, which is unix
        // seconds as a string.
        let info = formatExpiration("\(Int(now.timeIntervalSince1970) + 5 * 86_400)", now: now)

        XCTAssertEqual(info.days, 5)
        XCTAssertEqual(info.text, "Expires in 5 days")
    }

    // MARK: - hasPlaylistChanged (drift detection, §6.3)

    func testNoCachedPlaylistMeansNoDrift() {
        XCTAssertFalse(hasPlaylistChanged(cached: nil, server: makePlaylist()))
        XCTAssertFalse(hasPlaylistChanged(cached: nil, server: nil))
    }

    func testServerDroppingThePlaylistIsDrift() {
        XCTAssertTrue(hasPlaylistChanged(cached: makePlaylist(), server: nil))
    }

    func testDifferentProviderOrUsernameIsDrift() {
        let cached = makePlaylist()

        XCTAssertTrue(
            hasPlaylistChanged(cached: cached, server: makePlaylist(providerUrl: "https://other.example"))
        )
        XCTAssertTrue(hasPlaylistChanged(cached: cached, server: makePlaylist(username: "someone-else")))
    }

    func testDifferentIdAloneIsNotDrift() {
        // `id` is re-minted server-side on every re-sync, so it is deliberately not compared.
        let cached = makePlaylist(id: "pl_1")

        XCTAssertFalse(hasPlaylistChanged(cached: cached, server: makePlaylist(id: "pl_2")))
    }

    // MARK: - Route names

    func testChoosePlanRoutesToTheLoginWizard() {
        XCTAssertEqual(AuthDestination.routeName[.login], "login")
        XCTAssertEqual(AuthDestination.routeName[.choosePlan], "wizard-login")
        XCTAssertEqual(AuthDestination.routeName[.home], "home")
    }

    // MARK: - hasActiveSubscriptionAccess status strings

    func testStatusActiveOrTrialingGrantsAccessOnItsOwn() {
        XCTAssertTrue(hasActiveSubscriptionAccess(makeSubscription(status: "active")))
        XCTAssertTrue(hasActiveSubscriptionAccess(makeSubscription(status: "trialing")))
        XCTAssertFalse(hasActiveSubscriptionAccess(makeSubscription(status: "past_due")))
        XCTAssertFalse(hasActiveSubscriptionAccess(makeSubscription(status: "canceled")))
    }
}
