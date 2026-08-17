import Foundation
import Observation
import OSLog

/// When a watch position is worth telling the server about.
///
/// React's `watchProgress.store.ts` is a module-level machine with six mutable globals; this is the part
/// of it that decides *whether to POST*, which is the part that can be got wrong invisibly. Extracted so
/// the three triggers are tested rather than inferred from a player's callbacks.
///
/// ## The three triggers, and why there are three
///
/// 1. **The first play.** `onPlay` with `_hasInitialSynced == false` fires immediately
///    (`:224-235`). Without it a title watched for ninety seconds and abandoned would leave no trace at
///    all, because the periodic tick had not come round yet.
/// 2. **Every two minutes.** `API_SYNC_INTERVAL_MS = 2 * 60 * 1000` (`:52`), checked from the position
///    update (`:213-215`). The player here reports every 30 s, so most ticks are dropped — which is the
///    point: four writes a minute for a two-hour film is 480 requests to say the same thing.
/// 3. **Exit**, unconditionally (`:326`). This is the one that matters to the user, because it is the
///    position `Resume` will offer.
///
/// **Live streams report once and never again.** `updatePosition` returns early for them (`:194`) and the
/// payload carries no position anyway — the POST exists to mark the channel as recently watched, and
/// repeating it says nothing new.
///
/// ## What it deliberately does not do
///
/// **No local mirror.** React writes every throttled position into `localStorage` and syncs the leftovers
/// at the next app start (`syncStoredWatchingProgress`), which is a crash-recovery buffer for a browser
/// tab that can be closed mid-frame. The equivalent here would be a second source of truth for the resume
/// position, and this platform already has one that works — the query cache, written by
/// `WatchProgressCachePatch` after each successful report and read back by `DetailsViewModel.reappear()`.
/// Flagged rather than silently dropped: if the owner wants crash recovery, this is where it goes.
///
/// ## The cache write
///
/// A report is two halves, and for a long time this only did the first: tell the server, then tell the
/// app. React pairs them in one function (`doApiSyncAndUpdate` → `updateCacheAfterSync`,
/// `watchProgress.store.ts:144-159`) and they are paired here for the same reason — every screen that
/// shows *where you got to* reads the cache, so a POST with no cache write leaves the user looking at the
/// position from whenever the feed was last fetched. See `WatchProgressCachePatch` for what that costs.
@MainActor
@Observable
public final class WatchProgressReporter {
    /// `API_SYNC_INTERVAL_MS` (`watchProgress.store.ts:52`).
    public static let syncInterval: TimeInterval = 120

    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "watching")

    @ObservationIgnored private let service: any WatchProgressServiceProtocol
    /// Optional so a test — or a caller with no cache to speak of — can report without one. Production
    /// always passes it; `FeedGraph` is where that happens.
    @ObservationIgnored private let queryClient: QueryClient?
    @ObservationIgnored private let now: @Sendable () -> Date

    @ObservationIgnored private var meta: WatchingMeta?
    @ObservationIgnored private var hasSyncedOnce = false
    @ObservationIgnored private var lastSyncAt: Date?

    /// The server's id for the row this session is writing, once it has given one. The Details screen
    /// needs it to offer *remove from continue watching*.
    public private(set) var watchId: Int?

    public init(
        service: any WatchProgressServiceProtocol,
        queryClient: QueryClient? = nil,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.service = service
        self.queryClient = queryClient
        self.now = now
    }

    // MARK: - Lifecycle

    /// A new thing is being played.
    ///
    /// React flushes the *previous* title's position first when tracking was already running
    /// (`startTracking`, `:169-180`) — playing an episode straight after another must not lose where the
    /// first one got to. That is the caller's job here: it has the position, this does not.
    public func begin(_ meta: WatchingMeta) {
        self.meta = meta
        hasSyncedOnce = false
        lastSyncAt = nil
        watchId = nil
    }

    /// The player started or resumed. Reports **immediately** the first time and never again.
    public func playbackStarted(current: Double, duration: Double) async {
        guard let meta, !hasSyncedOnce else { return }
        hasSyncedOnce = true
        await send(meta, current: current, duration: duration, label: "initial")
    }

    /// The player's periodic tick. Reports only once `syncInterval` has passed since the last one.
    public func positionChanged(current: Double, duration: Double) async {
        guard let meta else { return }
        // Live has nothing to update: no position in the payload, and React returns early (`:194`).
        guard meta.kind != .live else { return }
        guard hasSyncedOnce else { return }
        guard let lastSyncAt, now().timeIntervalSince(lastSyncAt) >= Self.syncInterval else { return }
        await send(meta, current: current, duration: duration, label: "periodic")
    }

    /// The player closed. Reports unconditionally and forgets the session.
    public func playbackEnded(current: Double, duration: Double) async {
        guard let meta else { return }
        await send(meta, current: current, duration: duration, label: "exit")
        self.meta = nil
        hasSyncedOnce = false
        lastSyncAt = nil
    }

    // MARK: - The write

    private func send(_ meta: WatchingMeta, current: Double, duration: Double, label: String) async {
        guard let payload = WatchingPayload.build(meta: meta, current: current, duration: duration) else {
            // Not a failure: `build` returning nil is a rule refusing to send something wrong. The most
            // common one is a duration the player has not measured yet.
            Self.logger.debug("progress \(label, privacy: .public) skipped — nothing worth sending")
            return
        }

        // **Stamped before the await, not after.** React sets `_lastApiSyncAt` on the way in and again on
        // success (`:146,151`), and the first of those is what stops a slow request from letting the next
        // tick fire a second one beside it.
        lastSyncAt = now()

        if let id = await service.report(payload) {
            watchId = id
        }

        // **After the POST, and unconditionally.** React only patches when the request came back
        // truthy (`:150-157`); this patches either way, because the two failures are not symmetrical. A
        // patch written against a POST that failed makes the app show a position the user really did
        // reach and the server will hear about on the next tick or on exit. Skipping it makes the app
        // show a position the user left behind minutes ago. The first is optimistic; the second is wrong.
        if let queryClient {
            WatchProgressCachePatch.apply(
                meta: meta,
                current: current,
                duration: duration,
                watchId: watchId,
                queryClient: queryClient
            )
        }
        Self.logger.debug("progress \(label, privacy: .public) sent")
    }
}
