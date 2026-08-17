import XCTest
@testable import ZebraCore

/// Session / auth payload decoding (spec T1.2 §6, bullets 1, 2, 5, 6, 7, 8, 13).
final class AuthModelsTests: XCTestCase {
    // MARK: - 1. Full `/v1/me`

    func testMeFullDecodesUserPlaylistAndSubscription() throws {
        let response = try decodeMe("me_full")

        XCTAssertTrue(response.success)
        XCTAssertEqual(response.status, 200)

        let user = try XCTUnwrap(response.results?.data)
        XCTAssertEqual(user.email, "test@example.com")
        XCTAssertEqual(user.firstName, "Test")
        XCTAssertNil(user.lastName)
        XCTAssertEqual(user.createdAt, "2026-01-12T18:33:27.628Z")
        XCTAssertFalse(user.isFirstTimeLogin)
        XCTAssertFalse(user.isOnFreeTrial)
        XCTAssertTrue(user.hasUsedFreeTrial)

        let playlist = try XCTUnwrap(user.selectedPlaylist)
        XCTAssertEqual(playlist.id, "pl_1")
        XCTAssertEqual(playlist.status, "success")
        // T1.2b bullet 8: leniency must not swallow real values, so every remaining field of the
        // full payload is pinned here too.
        XCTAssertEqual(playlist.userId, "u_1")
        XCTAssertEqual(playlist.providerUrl, "http://provider.example.com:8080")
        XCTAssertEqual(playlist.title, "My Playlist")
        XCTAssertTrue(playlist.isSelected)
        XCTAssertEqual(playlist.expireAt, "2026-04-15T22:00:00.000Z")
        XCTAssertEqual(playlist.vodCount, 1200)
        XCTAssertEqual(playlist.seriesCount, 300)
        XCTAssertEqual(playlist.liveCount, 4500)
        XCTAssertEqual(playlist.sameGroupId, "grp_1")
        XCTAssertEqual(playlist.timezone, "Europe/Berlin")
        XCTAssertEqual(playlist.password, "pw")
        XCTAssertEqual(playlist.username, "user")
        XCTAssertEqual(playlist.max_connections, "1")
        XCTAssertEqual(playlist.active_cons, "0")
        XCTAssertEqual(playlist.rtmp_port, "")
        XCTAssertEqual(playlist.https_port, "")
        XCTAssertEqual(playlist.exp_date, "")
        XCTAssertEqual(playlist.timestamp_now, 1_768_320_714)
        XCTAssertEqual(playlist.allowed_output_formats, ["m3u8", "ts"])
        XCTAssertNil(playlist.errorMessage)

        let subscription = try XCTUnwrap(user.subscription)
        XCTAssertEqual(subscription.tier, "subscriber")
        XCTAssertEqual(subscription.status, "active")
        XCTAssertEqual(subscription.provider, "stripe")
        XCTAssertEqual(subscription.plan?.id, "plan_monthly")
        XCTAssertEqual(subscription.plan?.name, "Monthly")
        XCTAssertEqual(subscription.plan?.currency, "eur")
        XCTAssertEqual(subscription.plan?.provider, "stripe")
        XCTAssertEqual(subscription.plan?.providerProductId, "prod_123")
        XCTAssertEqual(subscription.plan?.amountCents, 999)
        XCTAssertNil(subscription.plan?.compareAtAmountCents)
        XCTAssertNil(subscription.plan?.revenuecatEntitlementId)
        XCTAssertNil(subscription.plan?.description)
        XCTAssertEqual(subscription.plan?.interval, "month")
        XCTAssertEqual(subscription.plan?.intervalCount, 1)
        XCTAssertTrue(subscription.hasActiveSubscription)
        XCTAssertFalse(subscription.cancelAtPeriodEnd)
        XCTAssertNil(subscription.canceledAt)
        XCTAssertEqual(subscription.currentPeriodStart, "2026-01-01T00:00:00.000Z")
        XCTAssertEqual(subscription.currentPeriodEnd, "2026-02-01T00:00:00.000Z")
    }

    // MARK: - 2. Minimal `/v1/me`

    func testMeMinimalDecodesWithoutPlaylistOrSubscription() throws {
        let user = try XCTUnwrap(try decodeMe("me_minimal").results?.data)

        XCTAssertEqual(user.email, "guest@example.com")
        XCTAssertEqual(user.firstName, "Guest")
        XCTAssertNil(user.lastName)
        XCTAssertNil(user.selectedPlaylist)
        XCTAssertNil(user.subscription)
        XCTAssertTrue(user.isFirstTimeLogin)
        XCTAssertFalse(user.isOnFreeTrial)
        XCTAssertFalse(user.hasUsedFreeTrial)
    }

    // MARK: - T1.2b/1. Partial `/v1/me` decodes instead of throwing (KI-23)

    func testMePartialDecodesWithUserDefaults() throws {
        let user = try XCTUnwrap(try decodeMe("me_partial").results?.data)

        XCTAssertEqual(user.email, "partial@example.com")
        XCTAssertEqual(user.firstName, "")
        XCTAssertNil(user.lastName)
        XCTAssertEqual(user.createdAt, "")
        XCTAssertFalse(user.isFirstTimeLogin)
        XCTAssertFalse(user.isOnFreeTrial)
        XCTAssertFalse(user.hasUsedFreeTrial)
    }

    // MARK: - T1.2b/2. Missing playlist fields fall back to their type's empty value

    func testPartialPlaylistUsesDefaultsForMissingFields() throws {
        let playlist = try XCTUnwrap(try decodeMe("me_partial").results?.data?.selectedPlaylist)

        XCTAssertEqual(playlist.id, "pl_2")
        XCTAssertEqual(playlist.timezone, "")
        XCTAssertEqual(playlist.exp_date, "")
        XCTAssertEqual(playlist.timestamp_now, 0)
        XCTAssertEqual(playlist.vodCount, 0)
        XCTAssertEqual(playlist.allowed_output_formats, [])
        XCTAssertNil(playlist.errorMessage)
    }

    // MARK: - T1.2b/3. Provider type disagreements are tolerated (KI-20)

    func testPartialPlaylistToleratesWrongJSONTypes() throws {
        let playlist = try XCTUnwrap(try decodeMe("me_partial").results?.data?.selectedPlaylist)

        // Declared `String` here, sent as numbers by the provider.
        XCTAssertEqual(playlist.active_cons, "0")
        XCTAssertEqual(playlist.max_connections, "1")
        // Declared `Bool` here, sent as the string "true".
        XCTAssertTrue(playlist.is_trial)
    }

    // MARK: - T1.2b/4. A malformed nested object degrades to nil, it does not throw

    func testMalformedPlanDegradesToNilWithoutFailingSubscription() throws {
        let subscription = try XCTUnwrap(try decodeMe("me_partial").results?.data?.subscription)

        XCTAssertNil(subscription.plan)
        XCTAssertEqual(subscription.tier, "subscriber")
        // Absent `status` / `provider` default to "free" / "none", not "" — T1.3 spec §3.4 corrects
        // the T1.2b defaults to match the web client's `normalizeSubscriptionData`.
        XCTAssertEqual(subscription.status, "free")
        XCTAssertEqual(subscription.provider, "none")
    }

    // MARK: - T1.2b/5. A playlist missing a required field nils out, the user still decodes

    func testPlaylistMissingRequiredIdYieldsNilPlaylist() throws {
        let body = Data(
            #"""
            {
              "status": 200,
              "success": true,
              "results": {
                "data": {
                  "email": "noid@example.com",
                  "selectedPlaylist": {
                    "userId": "u_3",
                    "providerUrl": "http://provider.example.com:8080",
                    "title": "Missing id",
                    "isSelected": true,
                    "status": "success"
                  }
                }
              }
            }
            """#.utf8
        )

        let response = try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: body)

        XCTAssertEqual(response.results?.data?.email, "noid@example.com")
        XCTAssertNil(response.results?.data?.selectedPlaylist)
    }

    // MARK: - Only the fields React validates may veto a playlist
    //
    // The "I have a playlist and Home shows me Add Playlist" bug. Staging's `/v1/me` returns
    // `"title": null` on real, working playlists (captured from the device, 2026-08-06). `title` was
    // decoded with `try container.decode(String.self,…)`, which threw; `CurrentUserData`'s
    // `decodeLenientNested` swallowed the throw; the playlist became `nil`; `hasPlaylist` went
    // `false`; `resolveHomeHeaderCard` answered `.addPlaylist`.
    //
    // React cannot reproduce that: the object is untyped JSON and `hasValidSelectedPlaylist`
    // (`selected-playlist.ts:7-16`) is the only validity gate — `id`, `providerUrl`, `username`.

    /// The exact shape staging sends, reduced to the keys that matter.
    func testPlaylistWithNullTitleStillDecodesAndCountsAsAPlaylist() throws {
        let body = Data(
            #"""
            {
              "status": 200,
              "success": true,
              "results": {
                "data": {
                  "email": "owner@example.com",
                  "selectedPlaylist": {
                    "id": "pl_null_title",
                    "userId": "u_9",
                    "providerUrl": "http://provider.example.com:8080",
                    "title": null,
                    "isSelected": true,
                    "status": "success",
                    "username": "owner",
                    "expireAt": "2099-01-01T00:00:00.000Z"
                  }
                }
              }
            }
            """#.utf8
        )

        let playlist = try XCTUnwrap(
            try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: body).results?.data?.selectedPlaylist,
            "a null title must not cost the user their playlist"
        )

        XCTAssertEqual(playlist.id, "pl_null_title")
        XCTAssertEqual(playlist.title, "", "null degrades to the empty string, as every lenient field does")
        XCTAssertTrue(hasValidSelectedPlaylist(playlist))
    }

    /// `userId`, `isSelected` and `status` are lenient for the same reason `title` is.
    func testPlaylistWithNullNonIdentifyingFieldsStillDecodes() throws {
        let body = Data(
            #"""
            {
              "status": 200,
              "success": true,
              "results": {
                "data": {
                  "email": "owner@example.com",
                  "selectedPlaylist": {
                    "id": "pl_sparse",
                    "userId": null,
                    "providerUrl": "http://provider.example.com:8080",
                    "isSelected": null,
                    "status": null,
                    "username": "owner"
                  }
                }
              }
            }
            """#.utf8
        )

        let playlist = try XCTUnwrap(
            try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: body).results?.data?.selectedPlaylist
        )

        XCTAssertEqual(playlist.userId, "")
        XCTAssertFalse(playlist.isSelected)
        XCTAssertEqual(playlist.status, "")
        XCTAssertTrue(hasValidSelectedPlaylist(playlist), "React validates id/providerUrl/username only")
    }

    /// `providerUrl` keeps its strictness: React's own validity check rejects a playlist without one,
    /// so nil-ing the record here is outcome-identical and preserves KI-23's "the user still decodes".
    func testPlaylistMissingProviderUrlYieldsNilPlaylist() throws {
        let body = Data(
            #"""
            {
              "status": 200,
              "success": true,
              "results": {
                "data": {
                  "email": "nourl@example.com",
                  "selectedPlaylist": { "id": "pl_4", "username": "someone" }
                }
              }
            }
            """#.utf8
        )

        let response = try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: body)

        XCTAssertEqual(response.results?.data?.email, "nourl@example.com")
        XCTAssertNil(response.results?.data?.selectedPlaylist)
    }

    // MARK: - T1.2b/6. `email` stays the one real requirement

    func testMissingEmailStillThrows() {
        let body = Data(
            #"{"status":200,"success":true,"results":{"data":{"firstName":"NoEmail"}}}"#.utf8
        )

        XCTAssertThrowsError(try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: body)) { error in
            guard let decodingError = error as? DecodingError,
                  case .keyNotFound(let key, _) = decodingError else {
                return XCTFail("expected DecodingError.keyNotFound, got \(error)")
            }
            XCTAssertEqual(key.stringValue, "email")
        }
    }

    // MARK: - 13. No snake_case key strategy leakage

    func testPlaylistKeepsBothCreatedAtSpellings() throws {
        let playlist = try XCTUnwrap(try decodeMe("me_full").results?.data?.selectedPlaylist)

        XCTAssertEqual(playlist.createdAt, "2026-01-01T00:00:00.000Z")
        XCTAssertEqual(playlist.created_at, "2026-01-01T00:00:00.000Z")
        XCTAssertEqual(playlist.updatedAt, "2026-01-12T18:00:00.000Z")
        XCTAssertEqual(playlist.lastSyncAt, "2026-01-12T18:00:00.000Z")
        XCTAssertEqual(playlist.server_protocol, "http")
        XCTAssertFalse(playlist.is_trial)
    }

    // MARK: - 5. login-or-register (payload directly in `results`)

    func testLoginOrRegisterDecodesRawResults() throws {
        let data = try ModelFixture.data("login_or_register", area: "Auth")

        let response = try JSONDecoder().decode(APIRawResultsResponse<LoginOrRegisterResults>.self, from: data)

        XCTAssertTrue(response.success)
        XCTAssertEqual(response.message, "Login link sent")
        XCTAssertEqual(response.results?.loginRequestId, "lr_abc123")
        XCTAssertEqual(response.results?.centrifugoToken, "cent_tok")
        XCTAssertEqual(response.results?.centrifugoChannel, "login:lr_abc123")
        XCTAssertEqual(
            response.results?.centrifugoWsUrl,
            "wss://centrifugo.example.com/connection/websocket"
        )
    }

    // MARK: - 6. poll-login-status

    func testPollLoginStatusDecodesTokenAndUser() throws {
        let data = try ModelFixture.data("poll_login_status", area: "Auth")

        let response = try JSONDecoder().decode(APIResponse<PollLoginStatusData>.self, from: data)

        XCTAssertTrue(response.success)
        XCTAssertEqual(response.results?.data?.token, "jwt_token")
        XCTAssertEqual(response.results?.data?.user?.id, "u_1")
        XCTAssertEqual(response.results?.data?.user?.email, "test@example.com")
        XCTAssertEqual(response.results?.data?.user?.role, "user")
    }

    func testPollLoginStatusWithEmptyResultsYieldsNilData() throws {
        let body = Data(#"{"status":200,"success":true,"message":"pending","results":{}}"#.utf8)

        let response = try JSONDecoder().decode(APIResponse<PollLoginStatusData>.self, from: body)

        XCTAssertNotNil(response.results)
        XCTAssertNil(response.results?.data)
        XCTAssertNil(response.results?.pagination)
    }

    // MARK: - 7. DELETE /v1/user

    func testDeleteUserDecodesAsStatusEnvelope() throws {
        let data = try ModelFixture.data("delete_user", area: "Auth")

        let response = try JSONDecoder().decode(APIStatusResponse.self, from: data)

        XCTAssertTrue(response.success)
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.message, "Account deleted")
    }

    // MARK: - 8. Centrifugo login push (partial payload)

    func testLoginPushDecodesWithoutSubscriptionOrPlaylist() throws {
        let data = try ModelFixture.data("login_push", area: "Auth")

        let envelope = try JSONDecoder().decode(CentrifugoLoginPush.self, from: data)
        let push = envelope.push.pub.data

        XCTAssertEqual(envelope.push.channel, "login:lr_abc123")
        XCTAssertEqual(push.type, "login")
        XCTAssertEqual(push.token, "jwt_token")
        XCTAssertEqual(push.user.id, "u_1")
        XCTAssertEqual(push.user.email, "test@example.com")
        XCTAssertEqual(push.user.firstName, "Test")
        XCTAssertEqual(push.user.lastName, "User")
        XCTAssertEqual(push.user.role, "user")
        XCTAssertTrue(push.user.isFirstTimeLogin)
        XCTAssertFalse(push.user.hasPlaylist)
        XCTAssertNil(push.subscription)
        XCTAssertNil(push.selectedPlaylist)
    }

    // MARK: - 8b. The login push is lenient — `token` is the only required key

    /// Device regression, 2026-08-05: the owner clicked the magic link and nothing happened. A push
    /// missing any one of `user.id` / `firstName` / `lastName` / `role` / `isFirstTimeLogin` /
    /// `hasPlaylist` threw, and the client dropped the only message that logs a user in.
    ///
    /// The tolerance matches the shipped tvOS client's `LoginSuccessPayload`, where every field but
    /// `token` was `Optional`.
    func testLoginPushWithOnlyATokenDecodes() throws {
        let push = try decodeLoginPush(#"{"push":{"pub":{"data":{"token":"jwt"}}}}"#)

        XCTAssertEqual(push.token, "jwt")
        XCTAssertEqual(push.type, "")
        XCTAssertEqual(push.user.id, "")
        XCTAssertEqual(push.user.email, "")
        XCTAssertEqual(push.user.firstName, "")
        XCTAssertEqual(push.user.lastName, "")
        XCTAssertEqual(push.user.role, "")
        XCTAssertFalse(push.user.isFirstTimeLogin)
        XCTAssertFalse(push.user.hasPlaylist)
        XCTAssertNil(push.subscription)
        XCTAssertNil(push.selectedPlaylist)
    }

    func testLoginPushToleratesMissingLastNameRoleAndFlags() throws {
        let push = try decodeLoginPush(
            """
            {"push":{"pub":{"data":{"type":"login_success","token":"jwt",
            "user":{"email":"a@b.co","firstName":"Ada"}}}}}
            """
        )

        XCTAssertEqual(push.type, "login_success")
        XCTAssertEqual(push.user.email, "a@b.co")
        XCTAssertEqual(push.user.firstName, "Ada")
        XCTAssertEqual(push.user.lastName, "")
        XCTAssertEqual(push.user.role, "")
        XCTAssertFalse(push.user.isFirstTimeLogin)
    }

    /// Explicit `null`s, which is what an API that "returns the field" but has no value sends.
    func testLoginPushToleratesNullsThroughout() throws {
        let push = try decodeLoginPush(
            """
            {"push":{"channel":null,"pub":{"data":{"type":null,"token":"jwt","subscription":null,
            "selectedPlaylist":null,
            "user":{"id":null,"email":null,"firstName":null,"lastName":null,"role":null,
            "isFirstTimeLogin":null,"hasPlaylist":null}}}}}
            """
        )

        XCTAssertEqual(push.token, "jwt")
        XCTAssertEqual(push.user.lastName, "")
        XCTAssertFalse(push.user.hasPlaylist)
    }

    /// The shipped tvOS client read the identity fields from **either** `user` **or** the payload
    /// root, in **either** camelCase or snake_case (`LoginSuccessPayload.CodingKeys` mapped
    /// `firstName` to `"first_name"`, and `parseLoginSuccessPayload` tried both).
    func testLoginPushReadsIdentityFromTheRootAndFromSnakeCase() throws {
        let push = try decodeLoginPush(
            """
            {"push":{"pub":{"data":{"type":"login","token":"jwt","id":"u_root","role":"admin",
            "first_name":"Root","last_name":"Level","isFirstTimeLogin":true}}}}
            """
        )

        XCTAssertEqual(push.user.id, "u_root")
        XCTAssertEqual(push.user.role, "admin")
        XCTAssertEqual(push.user.firstName, "Root")
        XCTAssertEqual(push.user.lastName, "Level")
        XCTAssertTrue(push.user.isFirstTimeLogin, "the flag may sit at the payload root")
    }

    func testLoginPushPrefersTheNestedUserOverTheRoot() throws {
        let push = try decodeLoginPush(
            """
            {"push":{"pub":{"data":{"token":"jwt","first_name":"Root",
            "user":{"firstName":"Nested","lastName":"User"}}}}}
            """
        )

        XCTAssertEqual(push.user.firstName, "Nested")
        XCTAssertEqual(push.user.lastName, "User")
    }

    /// A `subscription` that is present but undecodable degrades to `nil` (KI-23) instead of costing
    /// the user their login.
    func testLoginPushSurvivesAnUndecodableSubscription() throws {
        let push = try decodeLoginPush(
            #"{"push":{"pub":{"data":{"token":"jwt","subscription":"not-an-object"}}}}"#
        )

        XCTAssertEqual(push.token, "jwt")
        XCTAssertNil(push.subscription)
    }

    /// The single failure mode that survives: no token means no session, so the push is rejected and
    /// `CentrifugoClient` drops it (and logs the raw frame).
    func testLoginPushWithoutATokenThrows() {
        for body in [
            #"{"push":{"pub":{"data":{"type":"login","user":{"email":"a@b.co"}}}}}"#,
            #"{"push":{"pub":{"data":{"type":"login","token":null}}}}"#,
            #"{"push":{"pub":{"data":{"type":"login","token":""}}}}"#
        ] {
            XCTAssertThrowsError(try decodeLoginPush(body), body) { error in
                XCTAssertTrue(error is LoginPushData.MissingToken, "\(body) → \(error)")
            }
        }
    }

    // MARK: - Helpers

    private func decodeLoginPush(_ json: String) throws -> LoginPushData {
        try JSONDecoder().decode(CentrifugoLoginPush.self, from: Data(json.utf8)).push.pub.data
    }

    private func decodeMe(_ fixture: String) throws -> APIResponse<CurrentUserData> {
        let data = try ModelFixture.data(fixture, area: "Auth")
        return try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: data)
    }
}
