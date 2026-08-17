# Spec: S1a — `ZebraCore/Auth` service + `ZebraCore/Realtime` Centrifugo client

> The non-UI half of slice S1. Translated from `src/lib/hooks/useCentrifugoLogin.ts`,
> `src/lib/services/auth/**`, and `src/lib/validations/ValidationsSchemas.ts`.
> The implementer must NOT open `apps/zebra_webos` — every value is inline here.
> The screens (splash, login, wizard steps) are **S1b**, specced separately.

## 1. Scope

Three things, all pure logic, all host-testable:

1. **`AuthService`** — the three auth endpoints, over the T1.1 `APIClient` and T1.2 models.
2. **`CentrifugoClient`** — a minimal hand-rolled Centrifugo JSON-protocol client over a WebSocket,
   reproducing exactly what React does (which is *not* the official SDK).
3. **`EmailValidator`** — the two validation messages the wizard shows.

**Out of scope:** every screen and view (S1b), navigation, the session store (T1.3 — this slice calls
it, does not change it), caching, design system, `appleApp/`, `project.pbxproj`, the Player.

## 2. Files

**Create** (inside `ZebraIPTV/Packages/ZebraKit/Sources/ZebraCore/`):

| Path | Purpose |
|------|---------|
| `Auth/AuthService.swift` | `AuthServiceProtocol` + implementation (§3) |
| `Auth/EmailValidator.swift` | §5 |
| `Realtime/WebSocketTransport.swift` | transport protocol + `URLSessionWebSocketTransport` (§4.1) |
| `Realtime/CentrifugoClient.swift` | the protocol client (§4) |
| `Realtime/CentrifugoEvent.swift` | the event enum + close-code mapping (§4.4) |

**Create tests:** `Tests/ZebraCoreTests/Auth/AuthServiceTests.swift`,
`Tests/ZebraCoreTests/Realtime/CentrifugoClientTests.swift`,
`Tests/ZebraCoreTests/Realtime/MockWebSocketTransport.swift`,
`Tests/ZebraCoreTests/Auth/EmailValidatorTests.swift`.

**Modify:** only `refactor-flow/specs/S1a-auth-service-and-centrifugo.md` §7.
Do **not** touch `Package.swift`, `Sources/ZebraDesignSystem/**` (another agent is working there),
tokens, or anything under `appleApp/`.

**Files you may read:** the whole `ZebraIPTV/Packages/ZebraKit/` tree, `refactor-flow/skills/*.md`,
`refactor-flow/SWIFT_ARCHITECTURE.md`, `refactor-flow/KNOWN_ISSUES.md`.

## 3. `AuthService`

```swift
public protocol AuthServiceProtocol: Sendable {
    func loginOrRegister(email: String) async throws -> LoginOrRegisterResults
    func currentUser() async throws -> CurrentUserData
    func deleteAccount() async throws
}
```

| Method | Request | Response handling |
|---|---|---|
| `loginOrRegister` | `POST /v1/auth/login-or-register`, JSON body `{"email":"<email>"}` | decodes `APIRawResultsResponse<LoginOrRegisterResults>` — the payload sits **directly in `results`**, no `data` wrapper. Throw `APIError(kind: .http, status: nil, message: …)`-style failure if `success == false` or `results == nil`. |
| `currentUser` | `GET /v1/me` | decodes `APIResponse<CurrentUserData>`; throw if `success == false` or `results?.data == nil`. React checks exactly `response.success && response.results` before using it. |
| `deleteAccount` | `DELETE /v1/user` | decodes `APIStatusResponse`. React **does not check `success`** here — a non-throwing call is treated as success (**KI-22**). Reproduce that: only transport/HTTP failures throw. |

All three take the shared `APIClientProtocol` by init injection. No caching, no retry beyond what
`APIClient` already does, no session mutation — callers own the session store.

Define one small error type for the "HTTP 200 but `success: false`" case, e.g.
`AuthServiceError.unsuccessful(message: String?)`, so callers can distinguish it from `APIError`.

## 4. `CentrifugoClient`

React's client is ~200 lines and deliberately minimal. Match its wire behavior exactly.

### 4.1 Transport abstraction (so tests never open a socket)

```swift
public protocol WebSocketTransport: Sendable {
    func connect(to url: URL) async throws
    func send(_ text: String) async throws
    func receive() async throws -> String          // one text frame
    func close(code: Int, reason: String?)
    var closeEvents: AsyncStream<WebSocketCloseEvent> { get }
}
public struct WebSocketCloseEvent: Sendable, Equatable { public let code: Int; public let reason: String? }
```

Ship `URLSessionWebSocketTransport` (over `URLSessionWebSocketTask`) and let the tests supply a mock.
Binary frames are not used by this protocol — if one arrives, ignore it and keep reading.

### 4.2 Connect

- URL comes **verbatim** from `LoginOrRegisterResults.centrifugoWsUrl`. Do not construct or append
  anything.
- First frame sent on open, exactly:
  `{"id":1,"connect":{"token":"<centrifugoToken>"}}`
  The `id` is a monotonic counter starting at 0 and pre-incremented per outgoing frame, per client
  instance.
- **No subscribe frame is ever sent.** The channel is baked into the JWT and delivered server-side;
  React declares `centrifugoChannel` and never reads it anywhere. Do not add a subscribe.
- The connect reply is recognized **only by the presence of a `connect` key** in the received JSON.
  Every field inside it (`client`, `version`, `expires`, `ttl`, `subs`, `ping`, `pong`) is **ignored**.
  On receipt: state becomes connected.

### 4.3 Ping/pong

- A server ping is a frame whose JSON object is **empty** — detection is literally "zero keys".
- Reply with the two-character string `{}`.
- There is **no** client-side ping timer and no server-ping timeout. The client relies entirely on the
  server closing with code 3012. Do not add a heartbeat.

### 4.4 Messages and events

Expose an `AsyncStream<CentrifugoEvent>`:

```swift
public enum CentrifugoEvent: Sendable, Equatable {
    case connected
    case loginSucceeded(LoginPushData)
    case failed(String)          // the user-visible error string
    case closed(code: Int)
}
```

Recognition rules, in React's order:

1. empty object → ping, reply `{}`, emit nothing.
2. has `connect` → `.connected`.
3. has `push` → read `push.pub.data`; if `data.type == "login"`, emit `.loginSucceeded(data)` and then
   **close the socket** (React calls `ws.close()` right after success). The `channel` field is **not**
   validated — ignore it.
4. has `error` → `.failed(error.message ?? "Connection error")`. **Does not close the socket.**
5. JSON that fails to parse → `.failed("Failed to parse WebSocket message")`.

Close-code mapping, exactly (every other code emits `.closed(code:)` with **no** error string):

| Code | Emitted error string |
|---|---|
| 3012 | `Connection lost - No pong response` |
| 3500 | `Invalid or expired token` |
| 3501 | `Invalid or expired token` |
| anything else (incl. 1000, 1006) | none — just `.closed(code:)` |

Other error strings the client must produce, verbatim:

- transport/`onerror` → `WebSocket connection error`
- a throw while connecting → `Failed to connect to real-time service`

### 4.5 What must NOT be added (verified absent in React — **KI-26**)

| Behavior | React | Swift |
|---|---|---|
| Reconnection / retry / backoff | none | none |
| Timeout waiting for the login push | none | none |
| `subscribe` frame | none | none |
| Client heartbeat | none | none |
| Channel validation on the push | none | none |
| HTTP polling fallback | implemented but **zero callers** (`usePollLoginStatus`) | not ported |

The only recovery path is the user pressing **Resend Link**, which re-runs `loginOrRegister` and
connects again with fresh credentials. Reproduce that shape: `CentrifugoClient` is single-use per
connect; the caller creates a new session rather than the client retrying.

⚠️ These gaps are real product problems (the wizard can hang forever), and they are logged as
**KI-26** … **KI-30**. Do **not** fix them here — the owner decides, and parity keeps the two apps
comparable until then.

## 5. `EmailValidator`

React uses zod's built-in `.email()` with two messages:

```swift
public enum EmailValidator {
    public static func validate(_ email: String) -> String?   // nil == valid, else the message
    public static let emptyMessage   = "Email is required"
    public static let invalidMessage = "Please enter a valid email address"
}
```

- Empty (after no trimming — React checks `min(1)` on the raw string) → `emptyMessage`.
- Otherwise must look like `local@domain.tld`: non-empty local part, `@`, domain with at least one dot,
  no whitespace anywhere, no leading/trailing dot in either part, no consecutive dots.
- Validation runs **on submit**, not while typing (react-hook-form's default `onSubmit` mode) — that is
  S1b's concern, but note it so the API stays a pure function.

## 6. Tests

`AuthServiceTests` (reuse T1.1's `URLProtocolStub` — never a real network)
1. `loginOrRegister` posts to `/v1/auth/login-or-register` with body exactly `{"email":"a@b.com"}` and
   decodes `results.loginRequestId` / `centrifugoWsUrl` from the T1.2 fixture shape.
2. `loginOrRegister` with `success: false` throws `AuthServiceError.unsuccessful`, not a decode error.
3. `currentUser` decodes the `me_full` shape and returns `CurrentUserData`; `success: false` throws.
4. `currentUser` propagates an `APIError` (e.g. 401) unchanged — no special-casing (**KI-1** parity).
5. `deleteAccount` **succeeds** on a body with `success: false` (React never checks it) but throws on
   HTTP 500. Comment the test with the KI-22 reference.

`CentrifugoClientTests` (mock transport, no sockets, injected clock)
6. On connect the first frame sent is exactly `{"id":1,"connect":{"token":"tok"}}` — assert the string
   after normalizing key order, and assert **no second frame** follows (no subscribe).
7. Receiving `{}` sends exactly `{}` back and emits no event.
8. Receiving a connect reply emits `.connected`; extra/unknown fields inside it are ignored.
9. A login push (`{"push":{"channel":"x","pub":{"data":{…,"type":"login"}}}}`) emits
   `.loginSucceeded` with the decoded `LoginPushData`, and the transport is closed afterwards.
10. A push with `type != "login"` emits nothing.
11. A push whose `channel` differs from the one in `LoginOrRegisterResults` **still succeeds** (React
    does not validate it) — pin this so nobody "hardens" it.
12. An `error` frame emits `.failed("<message>")` and the socket stays open.
13. Malformed JSON emits `.failed("Failed to parse WebSocket message")`.
14. Close codes: 3012 / 3500 / 3501 emit their exact strings; 1000 and 1006 emit `.closed` with **no**
    error. Table-driven.
15. **No reconnection:** after any close, the client never calls `connect` again — assert the mock saw
    exactly one connect for the whole lifetime.
16. Frame ids increment monotonically across sends.

`EmailValidatorTests`
17. `""` → `emptyMessage`; `"a@b.com"` → nil; `"a@b"` → invalid; `"a b@c.com"` → invalid;
    `"a@@b.com"` → invalid; `".a@b.com"` and `"a.@b.com"` → invalid; `"a@b..com"` → invalid;
    a long but legal address → nil.

Finish with `bash refactor-flow/scripts/verify.sh` green, both stages.

## 7. Deviations log (filled by implementer)

Planner-declared up front: no reconnect, no timeout, no subscribe frame, no heartbeat, no channel
validation, no polling fallback — all verified absent in React and logged as KI-26…KI-30. The wizard
hanging forever is a known consequence, not an oversight.

**Implemented** in commit `feat(S1a): auth service and Centrifugo login client`. All five §4.5
absences are reproduced and pinned by tests 11 and 15. Files are exactly the five sources and four
test files of §2; `Package.swift`, the models and `APIClient` are untouched.

Deviations and judgement calls, all additive to the spec rather than against it:

1. **`WebSocketTransportError`** (in `Realtime/WebSocketTransport.swift`) was added alongside the
   §4.1 protocol, with cases `.closed` and `.notConnected`. Without it there is no way to tell "the
   socket finished" from "the socket errored" at the `receive()` call site, and a *normal* close
   would emit the spurious `WebSocket connection error` that React never shows. The protocol
   signatures themselves are exactly as specced.
2. **The connect frame is assembled as a string, not with `JSONEncoder`.** `JSONEncoder`'s key order
   is not stable across processes (the same build emitted `{"connect":…,"id":1}` on a second run), so
   the exact-wire-format requirement of §4.2 cannot be met through it. The token is still escaped by
   `JSONEncoder`.
3. **`CentrifugoEvent: Equatable`** is hand-written: `LoginPushData` (T1.2) is not `Equatable` and is
   not this slice's to modify, so two `.loginSucceeded` events compare on `type`, `token`,
   `user.id` and `user.email`.
4. **A push with `type == "login"` that fails to decode emits nothing.** React hands the partial
   object straight to its callback; Swift cannot build a partial `LoginPushData`. Dropping it keeps
   the failure inside the existing KI-26 shape (the wizard keeps waiting) rather than inventing an
   error state.
5. **Close-code delivery is normalized inside `URLSessionWebSocketTransport`,** because
   `URLSessionWebSocketTask` cannot express this protocol directly:
   - abnormal closes (1006) never reach `urlSession(_:webSocketTask:didCloseWith:reason:)`, only
     `didCompleteWithError:`, so the transport synthesizes a `1006` close event there and guarantees
     the client exactly one close event per socket;
   - `URLSessionWebSocketTask.CloseCode` is an Objective-C enum with a fixed case list, so
     `CloseCode(rawValue: 3012)` is `nil`. Incoming codes are read as `rawValue` and never switched
     over exhaustively; outgoing non-standard codes fall back to `.normalClosure`, which is harmless
     because the client only ever closes with 1000. The 3012/3500/3501 mapping therefore lives in
     `CentrifugoCloseCode`, on plain `Int`, and never touches the enum.
6. **The event stream is finished by the close event only** — not by a read-loop error. A server
   close makes `receive()` throw *and* fires the close event, in an order `URLSession` does not
   promise; finishing on the error would sometimes drop the 3012/3500/3501 message.

**Spec gap (§5, `EmailValidator`) — found, then resolved in favour of parity.** The prose ("domain
with at least one dot") is looser than zod's actual `.email()` regex, which additionally requires a
TLD of two or more letters. React is the source of truth, so the owner ruled for parity and §5's
prose is superseded: the domain now ends in `[A-Za-z]{2,}`, making `a@b.c` **invalid** and `a@b.co`
valid. Fixed in `fix(S1a): require a 2+ character TLD in EmailValidator (zod parity)`; both cases are
pinned in `EmailValidatorTests`.

---

### Device-test fix (2026-08-05) — the magic link did nothing

The owner reached "Check your email" on a real device, received the mail, clicked the link, and the
app **stayed on the waiting step**. `login-or-register` had succeeded and the socket had reported
`.connected` (the wizard only advances on that), so the push was arriving and being thrown away.
Two independent causes, both fixed; the diagnostics below exist so a third one cannot hide.

**1. The `type` string — §4.4's single accepted value was too narrow.**

The web client tests `push.pub.data.type === 'login'` (`useCentrifugoLogin.ts`) and this client was
ported from it. But the **shipped tvOS client accepted two spellings**, case-insensitively
(`appleApp-tvOS/Managers/CentrifugoLoginService.swift`, `CentrifugoRealtimeClient.handle(message:)`):

```swift
let eventType = payload.type?.lowercased()
if eventType == "login_success" || eventType == "login" {
```

Ground rule 4 makes the shipped client the reference, and here it is the *more tolerant* of the two.
`CentrifugoPushType` (`Realtime/CentrifugoEvent.swift`) now owns both spellings and normalizes with
`trimmingCharacters(in:) + lowercased()` before comparing. **Do not narrow this back to one string.**
§4.4's "only `type == "login"`" is superseded.

**2. Strict decoding of the payload — §7 deviation 4 is withdrawn.**

That deviation said a `type == "login"` push that fails to decode emits nothing, "keeping the failure
inside the existing KI-26 shape". On a device that shape is indistinguishable from "the user has not
clicked the link yet", and `LoginPushData` (T1.2) required `user.id`, `user.email`, `user.firstName`,
`user.lastName`, `user.role`, `user.isFirstTimeLogin`, `user.hasPlaylist`, `type` and `token` — nine
chances to lose a login. `LoginPushData` is now lenient in the **T1.2b** style; the tolerance is
copied from the legacy `LoginSuccessPayload` / `LoginSuccessUser` / `parseLoginSuccessPayload`, where
every field but `token` was `Optional` and the identity fields were read from both scopes and both
casings. Precisely:

| Leniency | Legacy precedent |
|---|---|
| `token` is the **only** required key; empty or `null` throws `LoginPushData.MissingToken` | `let token: String` — the one non-optional in `LoginSuccessPayload` |
| `type` defaults to `""` | `let type: String?` |
| `user` absent → `User.empty`; present-but-undecodable → same | `let user: LoginSuccessUser?` |
| every `user` string defaults to `""`, every flag to `false` | every `LoginSuccessUser` field was `Optional` |
| `firstName` / `lastName` also read as `first_name` / `last_name` | `case firstName = "first_name"`, and `userDict["firstName"] ?? userDict["first_name"]` |
| `isFirstTimeLogin` / `hasPlaylist` also read as `is_first_time_login` / `has_playlist` | same snake/camel pattern |
| `id`, `email`, `role`, `firstName`, `lastName` and both flags fall back to the **payload root** when `user` omits them | `LoginSuccessPayload` declared `id`, `role`, `firstName`, `lastName`, `isFirstTimeLogin` at the root *as well as* inside `user` |
| numbers decode into `String` fields, `"true"` / `"false"` into flags | inherited from T1.2b's `decodeLenient*` helpers |
| `subscription` / `selectedPlaylist` present-but-undecodable → `nil` (was: threw) | `decodeIfPresent` + the hand-rolled per-field parse |
| `push.channel` defaults to `""` — it is never validated anyway (§4.5) | `let channel: String?` |

**3. Diagnostics — `Realtime/CentrifugoDiagnostics.swift`. ⚠️ Remove in P-FINAL.**

`print`, `#if DEBUG`, no control flow. Two lines, pinned by `CentrifugoClientTests`:

- `[Centrifugo] unhandled frame: <raw frame>` — every frame that is not a ping, a `connect` reply,
  an `error` frame or a *login* push. **If a magic-link click still does nothing, this is the line to
  search for in the Xcode console**: the server's push will be sitting in it, and its `type` will be
  a third spelling.
- `[Centrifugo] login push failed to decode: <raw frame>` — recognized as a login, payload rejected.
  After the leniency above only a tokenless payload can produce it.

Frames are truncated at 2000 characters with the dropped count spelled out.

**4. The `.loginSucceeded` → close → session path was audited and is sound.** `emit` yields into an
`.unbounded` `AsyncStream`, so the event is buffered *before* `transport.close(code: 1000)` makes
`handleClose` call `finish()`; a finished stream still delivers what was already yielded.
`LoginWizardViewModel.listen(with:)` calls `connect` outside its consuming task (the S1b fix), and
`didProcessLoginPush` is set inside `handle`, one line before `applyLogin`, never earlier. No guard
and no lifetime in that path can drop the event.

**5. One more leniency, in the transport.** `URLSessionWebSocketTransport.receive()` dropped binary
frames outright. The shipped tvOS client read them as UTF-8 and handled them like text
(`CentrifugoRealtimeClient.listen()`), so it does now too — a dropped frame there would look exactly
like this bug. Only non-UTF-8 bytes are still skipped. Not unit-tested: `MockWebSocketTransport` is
string-based by design and no test opens a real socket.
