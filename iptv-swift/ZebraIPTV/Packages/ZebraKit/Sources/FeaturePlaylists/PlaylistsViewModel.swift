import Foundation
import Observation
import OSLog
import ZebraCore

/// The playlists screen's state, in Swift.
///
/// Replaces `PlaylistsViewModelWrapper`, which polled a Kotlin `StateFlow`. The screen's surface is kept
/// deliberately close to the wrapper's — `playlists`, `isLoading`, `hasMore`, `refresh()`,
/// `selectPlaylist(id:)` and the rest — because the screen itself is good and ground rule 4 says the
/// existing tvOS implementation is where a port starts.
///
/// ## What this screen owns that no other does
///
/// The active playlist. `PUT /v1/hybrid-playlist/{id}` is the only way to change it, and changing it
/// invalidates **everything** — every feed, every detail, every cached channel — because the content the
/// app can see is a function of which provider account is selected. That flush is
/// `resetAllCachesOnPlaylistSwitch` in React (`clear-react-query-cache.ts:108-128`) and
/// `QueryClient.adoptSession` plus a prefix sweep here.
@MainActor
@Observable
public final class PlaylistsViewModel {
    /// React asks for a hundred at once (`Playlist.screen.tsx:76`), which is not pagination so much as
    /// "everyone has fewer than a hundred playlists".
    public static let pageSize = 100

    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "playlists")

    // MARK: State

    public private(set) var playlists: [UserSelectedPlaylist] = []
    public private(set) var isLoading = false
    public private(set) var hasMore = false
    public private(set) var error: String?

    /// The id the user just chose, held until the list is reloaded. See `select(id:)`.
    public private(set) var selectedOverride: String?

    /// Whether this playlist is the active one — the server's answer, or the user's if they have just
    /// pressed Select and the reload has not landed.
    public func isSelected(_ playlist: UserSelectedPlaylist) -> Bool {
        if let selectedOverride { return playlist.id == selectedOverride }
        return playlist.isSelected
    }

    /// Non-`nil` while a build is running. The wizard renders it; this owns it.
    public private(set) var build: PlaylistBuildState?
    /// Set once the build stops, so the wizard can show its summary or its failure.
    public private(set) var buildOutcome: PlaylistBuildOutcome?

    // MARK: Dependencies

    @ObservationIgnored private let service: any PlaylistsServiceProtocol
    @ObservationIgnored private let queryClient: QueryClient
    @ObservationIgnored private let makeEventSource: @MainActor () -> any PlaylistProgressSource
    @ObservationIgnored private let onPlaylistSwitched: () async -> Void

    @ObservationIgnored private var hasLoadedOnce = false
    @ObservationIgnored private var page = 1
    @ObservationIgnored private var buildTask: Task<Void, Never>?
    @ObservationIgnored private var buildSource: (any PlaylistProgressSource)?

    /// - Parameter onPlaylistSwitched: re-read the session. React calls `getCurrentUser()` and writes the
    ///   result back, because **the backend decides which playlist is selected** — the client never sets
    ///   it locally (`AddPlaylistWizard.tsx:204-251`).
    public init(
        service: any PlaylistsServiceProtocol,
        queryClient: QueryClient,
        makeEventSource: @MainActor @escaping () -> any PlaylistProgressSource,
        onPlaylistSwitched: @escaping () async -> Void = {}
    ) {
        self.service = service
        self.queryClient = queryClient
        self.makeEventSource = makeEventSource
        self.onPlaylistSwitched = onPlaylistSwitched
    }

    deinit { buildTask?.cancel() }

    // MARK: - Loading

    /// Load once per screen. The screen calls this from `onAppear`, which fires on every return.
    public func ensureLoaded() async {
        guard !hasLoadedOnce else { return }
        await reload()
    }

    /// Throw away what we have and ask again — the pull-to-refresh path, and what a create or delete
    /// needs afterwards.
    public func reload() async {
        hasLoadedOnce = true
        isLoading = true
        error = nil
        page = 1
        do {
            let paged = try await service.list(page: page, perPage: Self.pageSize)
            playlists = paged.items
            selectedOverride = nil
            hasMore = paged.pages.last?.pagination?.hasNext ?? false
        } catch {
            self.error = Self.message(for: error)
            Self.logger.error("playlist list failed: \(self.error ?? "", privacy: .public)")
        }
        isLoading = false
    }

    public func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        page += 1
        do {
            let paged = try await service.list(page: page, perPage: Self.pageSize)
            // By id, because the server re-orders on `isSelected` and a straight append duplicates.
            let known = Set(playlists.map(\.id))
            playlists += paged.items.filter { !known.contains($0.id) }
            hasMore = paged.pages.last?.pagination?.hasNext ?? false
        } catch {
            page -= 1
            Self.logger.error("playlist page \(self.page + 1) failed: \(String(describing: error), privacy: .public)")
        }
        isLoading = false
    }

    // MARK: - Selecting

    /// Make this the active playlist.
    ///
    /// The optimistic write is what makes the tick move under the user's thumb; the cache flush is what
    /// stops every screen behind this one from showing the previous provider's content.
    @discardableResult
    public func select(id: String) async -> Bool {
        guard let target = playlists.first(where: { $0.id == id }), !isSelected(target) else { return false }

        // **An overlay, not a rewritten model.** `UserSelectedPlaylist` is a wire type with no memberwise
        // init, and inventing one so the tick can move early would mean a second way to construct the
        // thing the server owns. `selectedOverride` is read by `isSelected(_:)` and cleared by the reload.
        let previous = selectedOverride
        selectedOverride = id

        do {
            try await service.select(id: id)
            await flushForPlaylistSwitch()
            await onPlaylistSwitched()
            return true
        } catch {
            selectedOverride = previous
            self.error = Self.message(for: error)
            Self.logger.error("playlist select failed: \(self.error ?? "", privacy: .public)")
            return false
        }
    }

    // MARK: - Deleting

    @discardableResult
    public func delete(id: String) async -> Bool {
        do {
            try await service.delete(id: id)
            playlists.removeAll { $0.id == id }
            // React invalidates the list and **nothing else** (`useDeletePlaylistMutation.ts:65-75`), and
            // that is right: deleting a playlist the user was not watching changes no content.
            queryClient.invalidate(prefix: QueryKeys.playlists)
            return true
        } catch {
            self.error = Self.message(for: error)
            Self.logger.error("playlist delete failed: \(self.error ?? "", privacy: .public)")
            return false
        }
    }

    public func details(id: String) async -> PlaylistDetails? {
        do {
            return try await service.details(id: id)
        } catch {
            Self.logger.error("playlist details failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    // MARK: - Creating

    /// Start a build. Returns once the POST has answered; the rest arrives over the socket.
    public func create(title: String?, url: String, username: String, password: String) async {
        build = .waiting
        buildOutcome = nil
        error = nil

        let creation: PlaylistCreation
        do {
            creation = try await service.create(
                CreatePlaylistRequest(url: url, username: username, password: password, title: title)
            )
        } catch {
            // React keeps the user on step 1 with the message (`AddPlaylistWizard.tsx:100-109`) — and
            // reads Axios's own string rather than the server's `message` field, which is a bug there.
            // This reads ours.
            build = nil
            buildOutcome = nil
            self.error = Self.message(for: error)
            Self.logger.error("playlist create failed: \(self.error ?? "", privacy: .public)")
            return
        }

        listenForProgress(of: creation)
    }

    /// Give up on the build and forget it. The socket is closed; the server carries on regardless.
    public func cancelBuild() {
        buildTask?.cancel()
        buildTask = nil
        buildSource?.close()
        buildSource = nil
        build = nil
        buildOutcome = nil
    }

    private func listenForProgress(of creation: PlaylistCreation) {
        let source = makeEventSource()
        buildSource = source
        let stream = source.connect(
            token: creation.centrifugoToken,
            channel: creation.centrifugoChannel,
            wsURL: creation.centrifugoWsUrl
        )

        buildTask?.cancel()
        buildTask = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                switch event {
                case .connected:
                    build?.isConnected = true

                case let .playlistProgress(update):
                    guard var state = build else { continue }
                    state = state.applying(update, forPlaylist: creation.id)
                    build = state
                    guard state.status.isFinished else { continue }
                    await finishBuild(state)
                    return

                case let .failed(message):
                    // **Not terminal**, which is React's behaviour: the line appears and the step stays.
                    build?.connectionError = message

                case .closed:
                    // A socket that closes before `success` leaves the user on the bar forever in React
                    // (KI-26's shape, restated for this flow). Here it is an outcome.
                    if let state = build, !state.status.isFinished {
                        buildOutcome = .failed(PlaylistBuildStrings.genericFailure)
                    }
                    return

                case .loginSucceeded:
                    continue
                }
            }
        }
    }

    private func finishBuild(_ state: PlaylistBuildState) async {
        buildOutcome = PlaylistBuildOutcome.resolve(state)
        buildSource?.close()
        buildSource = nil

        guard case .succeeded = buildOutcome else { return }
        // **The backend selects the new playlist, not the client** (`AddPlaylistWizard.tsx:204-251`): the
        // session is re-read and whatever it says is now active. So the same flush a manual switch needs.
        await flushForPlaylistSwitch()
        await onPlaylistSwitched()
        await reload()
    }

    // MARK: - The flush

    /// Everything the content layer knows is a function of the active playlist, so all of it goes.
    ///
    /// React's `resetAllCachesOnPlaylistSwitch` (`clear-react-query-cache.ts:108-128`). Here the query
    /// cache is one object, so this is one call plus the session-scoped stores it does not own.
    private func flushForPlaylistSwitch() async {
        // `clear()` and not `adoptSession`: the session is the same user, it is the *content* that has
        // changed underneath them. It also deletes the persisted snapshot, which React's own
        // `clearReactQueryCache` forgets to do (KI-8) — leaving a race that can resurrect the previous
        // playlist's cache on the next launch.
        await queryClient.clear()
        queryClient.invalidate(prefix: QueryKeys.playlists)
    }

    private static func message(for error: Error) -> String {
        if case let PlaylistsServiceError.unsuccessful(message) = error, let message, !message.isEmpty {
            return message
        }
        if let apiError = error as? APIError { return apiError.message }
        return APIError.fallbackMessage
    }
}

// MARK: - The socket seam

/// What the view model needs from a Centrifugo connection.
///
/// `CentrifugoClient` already has this shape; the protocol exists so a test can yield events directly
/// rather than script the wire protocol — the same seam `LoginEventSource` provides for the login wizard.
public protocol PlaylistProgressSource: Sendable {
    @MainActor func connect(token: String, channel: String, wsURL: String) -> AsyncStream<CentrifugoEvent>
    @MainActor func close()
}

// MARK: - The production socket

/// `CentrifugoClient` speaking `PlaylistProgressSource`.
///
/// The build socket takes the same three credentials the login socket does, in a different envelope, so
/// this is a shape adapter and nothing else. Single-use, like the client it wraps: a second build builds a
/// second one.
public struct CentrifugoPlaylistProgressSource: PlaylistProgressSource {
    private let client: CentrifugoClient

    public init(client: CentrifugoClient) {
        self.client = client
    }

    @MainActor
    public func connect(token: String, channel: String, wsURL: String) -> AsyncStream<CentrifugoEvent> {
        client.connect(token: token, channel: channel, wsURL: wsURL)
    }

    @MainActor
    public func close() {
        client.close()
    }
}
