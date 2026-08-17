import Foundation
import Observation
import OSLog
import ZebraCore

/// Turns "this card is focused" into "this is the hero's subject", debounce and `/minify` included.
///
/// Home has done this since S2, inside `HomeViewModel`, tangled with its rows and its header card. The
/// Person screen needs the same thing and none of the rest: React reuses the very same `ActiveHero`
/// component there, driven by the same store (`PersonHero.tsx:20-30`), so the behaviour a user sees
/// while arrowing across a person's credits is *identical* to Home's. This is that behaviour with
/// nothing else attached.
///
/// `HomeViewModel` is deliberately **not** migrated onto it. Its version carries rules this one has no
/// business knowing — the header-card handover, the genre branch, `switchHeroToContentIfNeeded` — and
/// rewriting a screen that works to share code with a screen that does not yet exist is how working
/// screens break.
///
/// ## The two rules that are not obvious
///
/// **Never blank a hero that has content.** A cache miss keeps the previous subject on screen until the
/// new details arrive, and a failed request leaves it there for good rather than replacing it with a
/// skeleton (S2 §4.3.2). Only a hero that started empty may fall back to the feed item alone.
///
/// **The debounce is not about the network.** It is what stops the hero thrashing while the user scrubs
/// along a row; it applies even on a cache hit in React, and the token check is what makes a superseded
/// fetch lose a race it would otherwise win by finishing late.
@MainActor
@Observable
public final class HeroSubjectLoader {

    private static let logger = Logger(subsystem: "com.zebraiptv.tvOS", category: "hero")

    /// What the hero should draw, or `nil` for "nothing focused" — which the caller renders as its own
    /// resting state, not as a shimmer. On Person that resting state is the person hero.
    public private(set) var subject: HeroSubject?

    @ObservationIgnored private let feed: any FeedServiceProtocol
    @ObservationIgnored private let queryClient: QueryClient
    @ObservationIgnored private let debounce: TimeInterval
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async -> Void

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var token = 0

    public init(
        feed: any FeedServiceProtocol,
        queryClient: QueryClient,
        debounce: TimeInterval = 0.5,
        sleep: @Sendable @escaping (TimeInterval) async -> Void = { seconds in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.feed = feed
        self.queryClient = queryClient
        self.debounce = debounce
        self.sleep = sleep
    }

    // MARK: - Input

    /// A card took focus.
    ///
    /// Kinds without a `/minify` endpoint are ignored rather than cleared — a person card in a credits
    /// row must not blank the hero on its way past.
    public func focus(_ item: FeedItem) {
        guard item.drivesHero, let tmdbId = item.tmdbId else { return }
        // Re-focusing the subject already on screen is not a change.
        if subject?.item.id == item.id, subject?.details != nil { return }

        task?.cancel()
        token += 1
        let currentToken = token

        task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.sleep(self.debounce)
            guard !Task.isCancelled, currentToken == self.token else { return }
            await self.commit(item: item, tmdbId: tmdbId, token: currentToken)
        }
    }

    /// Focus left the cards — the caller's own hero takes over again.
    public func clear() {
        task?.cancel()
        token += 1
        subject = nil
    }

    /// Test seam: awaits the in-flight fetch. Production never calls it.
    public func settle() async {
        await task?.value
    }

    // MARK: - The fetch

    private func commit(item: FeedItem, tmdbId: Int, token: Int) async {
        let key = ContentStatusResolver.minifyKey(tmdbId: tmdbId, kind: item.type)
        let options = QueryOptions.longLived

        if queryClient.cache.isFresh(key, staleTime: options.staleTime),
           let cached = try? queryClient.cache.value(forKey: key, as: MinifyContentDetails.self) {
            display(HeroSubject(item: item, details: cached), token: token)
            return
        }

        let startedEmpty = subject == nil

        do {
            let details: MinifyContentDetails = try await queryClient.fetch(key, options: options) {
                [feed] in try await feed.minify(tmdbId: tmdbId, kind: item.type)
            }
            display(HeroSubject(item: item, details: details), token: token)
        } catch {
            // See the type doc: a hero with content keeps it. Only an empty one falls back to the card.
            if startedEmpty {
                display(HeroSubject(item: item, details: nil), token: token)
            }
            Self.logger.debug(
                "hero minify \(tmdbId, privacy: .public) failed: \(String(describing: error), privacy: .public)"
            )
        }
    }

    private func display(_ subject: HeroSubject, token: Int) {
        guard token == self.token else { return }
        self.subject = subject
    }
}
