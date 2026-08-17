import Foundation
import Observation
import OSLog
import ZebraCore

/// The Live TV screen's three columns, in Swift.
///
/// Replaces `LiveTVViewModelWrapper`, which polled a Kotlin `StateFlow` **ten times a second** for the
/// whole life of the app — the single most expensive thing in the project, and the cause of a churn the
/// owner measured on screens three modules away. There is no timer here. There is nothing to poll: the
/// state *is* the state.
///
/// The screen's surface is preserved exactly (`categories`, `channels`, `selectCategory`,
/// `loadMoreChannels`, …) so `LiveTVPageView` — which the research calls the most complete screen in the
/// app after the player — changes only where it must.
@MainActor
@Observable
public final class LiveTVViewModel {
    /// `perPage = 20` for both lists (`LiveCategoriesList.tsx:46`, `LiveChannelsList.tsx:42`).
    public static let pageSize = 20

    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "livetv")

    // MARK: State

    public private(set) var categories: [LiveCategory] = []
    public private(set) var channels: [LiveChannel] = []
    public private(set) var selectedCategory: LiveCategory?
    public private(set) var selectedChannel: LiveChannel?

    public private(set) var isLoading = false
    public private(set) var isLoadingChannels = false
    public private(set) var isLoadingMore = false
    public private(set) var hasMoreCategories = false
    public private(set) var hasMoreChannels = false

    /// **Rendered, unlike the wrapper's.** The Kotlin bridge published an error string that no view ever
    /// read (research B-11), so a failed category load showed an empty column and said nothing.
    public private(set) var error: String?

    /// Every channel this session has seen, by `streamId`.
    ///
    /// The screen and the search results both look up channels that are not in the current category's
    /// page — a live search result has to be playable before Live TV has ever been opened. The wrapper
    /// called this "the pool" and it is the one piece of its machinery worth keeping.
    public private(set) var pool: [Int: LiveChannel] = [:]

    // MARK: Dependencies

    @ObservationIgnored private let service: any LiveTVServiceProtocol
    @ObservationIgnored private let credentials: () -> XtreamAccount?
    @ObservationIgnored private let onWatch: (Int) async -> Void

    @ObservationIgnored private var categoryPage = 1
    @ObservationIgnored private var channelPage = 1
    @ObservationIgnored private var hasAppeared = false

    /// - Parameters:
    ///   - credentials: the selected playlist's Xtream login, for the EPG. `nil` means no usable
    ///     playlist, and the EPG is simply not fetched — the screen's own gate has already refused in
    ///     that case.
    ///   - onWatch: report a channel as watched. `POST /v1/watching`, through `WatchProgressReporter`.
    public init(
        service: any LiveTVServiceProtocol,
        credentials: @escaping () -> XtreamAccount?,
        onWatch: @escaping (Int) async -> Void = { _ in }
    ) {
        self.service = service
        self.credentials = credentials
        self.onWatch = onWatch
    }

    // MARK: - Lifecycle

    /// The screen appeared. Loads once and selects the first category, which is what makes the second
    /// column non-empty on arrival.
    public func onLiveViewAppeared() async {
        guard !hasAppeared else { return }
        hasAppeared = true
        await loadCategories()
        if selectedCategory == nil, let first = categories.first {
            await selectCategory(first)
        }
    }

    /// Kept for symmetry with the screen's `onAppear`/`onDisappear`, and deliberately empty.
    ///
    /// The wrapper needed these because it owned a 10 Hz `Timer` that had to be started and stopped.
    /// There is nothing to start here — the state is the state — so the screen's calls are honoured and
    /// do nothing, rather than the screen having to know which model it is talking to.
    public func start() {}
    public func stop() {}

    // MARK: - Categories

    public func loadCategories() async {
        isLoading = true
        error = nil
        categoryPage = 1
        do {
            let paged = try await service.categories(page: categoryPage, perPage: Self.pageSize)
            categories = paged.items
            hasMoreCategories = paged.pages.last?.pagination?.hasNext ?? false
        } catch {
            self.error = Self.message(for: error)
            Self.logger.error("live categories failed: \(self.error ?? "", privacy: .public)")
        }
        isLoading = false
    }

    public func loadMoreCategories() async {
        guard hasMoreCategories, !isLoadingMore else { return }
        isLoadingMore = true
        categoryPage += 1
        do {
            let paged = try await service.categories(page: categoryPage, perPage: Self.pageSize)
            let known = Set(categories.map(\.categoryId))
            categories += paged.items.filter { !known.contains($0.categoryId) }
            hasMoreCategories = paged.pages.last?.pagination?.hasNext ?? false
        } catch {
            categoryPage -= 1
            Self.logger.error("live categories page failed: \(String(describing: error), privacy: .public)")
        }
        isLoadingMore = false
    }

    // MARK: - Channels

    public func selectCategory(_ category: LiveCategory) async {
        guard selectedCategory?.categoryId != category.categoryId else { return }
        selectedCategory = category
        channels = []
        selectedChannel = nil
        channelPage = 1
        await loadChannels(page: 1, replacing: true)
    }

    public func loadMoreChannels() async {
        guard hasMoreChannels, !isLoadingChannels, !isLoadingMore else { return }
        channelPage += 1
        await loadChannels(page: channelPage, replacing: false)
    }

    private func loadChannels(page: Int, replacing: Bool) async {
        guard let category = selectedCategory else { return }
        if replacing { isLoadingChannels = true } else { isLoadingMore = true }
        do {
            let paged = try await service.channels(
                categoryId: category.categoryId, page: page, perPage: Self.pageSize
            )
            if replacing {
                channels = paged.items
            } else {
                let known = Set(channels.map(\.streamId))
                channels += paged.items.filter { !known.contains($0.streamId) }
            }
            for channel in paged.items { pool[channel.streamId] = channel }
            hasMoreChannels = paged.pages.last?.pagination?.hasNext ?? false
        } catch {
            if !replacing { channelPage -= 1 }
            self.error = Self.message(for: error)
            Self.logger.error("live channels failed: \(self.error ?? "", privacy: .public)")
        }
        isLoadingChannels = false
        isLoadingMore = false
    }

    public func selectChannel(_ channel: LiveChannel) {
        selectedChannel = channel
        pool[channel.streamId] = channel
    }

    /// A channel the screen knows about but the current page does not hold — a search result, or one
    /// selected before its category was loaded.
    public func channel(streamId: Int) -> LiveChannel? {
        channels.first { $0.streamId == streamId } ?? pool[streamId]
    }

    // MARK: - Favourites and watching

    public func isStreamIdInFavorites(streamId: Int) -> Bool {
        channel(streamId: streamId)?.isFavorite ?? false
    }

    /// Mark the channel as watched. One POST, no position — a live stream has nothing to resume.
    public func trackWatching(streamId: Int) async {
        await onWatch(streamId)
    }

    // MARK: - EPG

    /// The provider's short EPG for a channel.
    ///
    /// **Returns `nil` on failure rather than an empty list**, which is the distinction the shipped
    /// screen lost (research B-12): it cleared the entries before the request and every failure path was
    /// a bare `return`, so a provider that refused looked exactly like a channel with no programmes.
    public func epg(for channel: LiveChannel) async -> [LiveEPGEntry]? {
        guard let credentials = credentials() else { return nil }
        do {
            return try await service.epg(
                providerUrl: credentials.providerUrl,
                username: credentials.username,
                password: credentials.password,
                streamId: channel.streamId
            )
        } catch {
            Self.logger.error("EPG failed for \(channel.streamId): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private static func message(for error: Error) -> String {
        if let apiError = error as? APIError { return apiError.message }
        return APIError.fallbackMessage
    }
}
