import Foundation
import ZebraCore
@testable import FeatureDetails

/// A scriptable `ContentServiceProtocol` that records every call — so "guests make no versions request"
/// is an assertion about an empty array rather than about a flag.
@MainActor
final class ContentServiceStub: ContentServiceProtocol, @unchecked Sendable {
    enum StubError: Error, Equatable { case scripted }

    var staticResult: Result<ContentStatic, Error> = .success(Fx.content())
    var versionsResult: Result<[ContentVersion], Error> = .success([])
    var seasonsResult: Result<[ContentSeason], Error> = .success([])
    var castCrewResult: Result<CastCrew, Error> = .success(CastCrew())
    var similarResult: Result<[SimilarContent], Error> = .success([])
    var selectVersionError: Error?

    private(set) var staticCalls: [Int] = []
    private(set) var versionsCalls: [Int] = []
    private(set) var seasonsCalls: [Int] = []
    private(set) var castCrewCalls: [Int] = []
    private(set) var similarCalls: [Int] = []
    private(set) var selectVersionCalls: [SelectVersionRequest] = []

    nonisolated func staticData(tmdbId: Int, kind: ContentKind) async throws -> ContentStatic {
        try await MainActor.run {
            staticCalls.append(tmdbId)
            return try staticResult.get()
        }
    }

    nonisolated func versions(tmdbId: Int, kind: ContentKind) async throws -> [ContentVersion] {
        try await MainActor.run {
            versionsCalls.append(tmdbId)
            return try versionsResult.get()
        }
    }

    nonisolated func seasons(tmdbId: Int) async throws -> [ContentSeason] {
        try await MainActor.run {
            seasonsCalls.append(tmdbId)
            return try seasonsResult.get()
        }
    }

    nonisolated func castCrew(tmdbId: Int, kind: ContentKind) async throws -> CastCrew {
        try await MainActor.run {
            castCrewCalls.append(tmdbId)
            return try castCrewResult.get()
        }
    }

    nonisolated func similar(tmdbId: Int, kind: ContentKind) async throws -> [SimilarContent] {
        try await MainActor.run {
            similarCalls.append(tmdbId)
            return try similarResult.get()
        }
    }

    nonisolated func selectVersion(_ request: SelectVersionRequest) async throws {
        try await MainActor.run {
            selectVersionCalls.append(request)
            if let selectVersionError { throw selectVersionError }
        }
    }
}

@MainActor
final class ProviderSeriesServiceStub: ProviderSeriesServiceProtocol, @unchecked Sendable {
    var result: Result<ProviderSeriesInfo, Error> = .failure(ProviderSeriesError.unavailable)
    private(set) var calls: [Int] = []

    nonisolated func seriesInfo(
        seriesId: Int,
        credentials: PlaylistCredentials
    ) async throws -> ProviderSeriesInfo {
        try await MainActor.run {
            calls.append(seriesId)
            return try result.get()
        }
    }
}

@MainActor
final class FavoritesServiceStub: FavoritesServiceProtocol, @unchecked Sendable {
    var result: Result<Bool, Error> = .success(true)
    private(set) var calls: [FavoriteToggleTarget] = []

    nonisolated func toggle(_ target: FavoriteToggleTarget) async throws -> Bool {
        try await MainActor.run {
            calls.append(target)
            return try result.get()
        }
    }
}

@MainActor
final class YouTubeMetadataServiceStub: YouTubeMetadataServiceProtocol, @unchecked Sendable {
    var result = YouTubeMetadata(title: "Official Trailer", authorName: "A24")
    private(set) var calls: [String] = []

    nonisolated func metadata(for videoURL: String) async throws -> YouTubeMetadata {
        await MainActor.run {
            calls.append(videoURL)
            return result
        }
    }
}

@MainActor
enum DetailsTestQueryClient {
    static func make() -> QueryClient {
        QueryClient(
            cache: QueryCache(),
            persister: NullQueryPersister(),
            sleep: { _ in },
            persistDebounce: 0
        )
    }
}

/// No disk, so nothing in a test writes a file or waits on one.
struct NullQueryPersister: QueryPersister {
    func load() async throws -> PersistedCache? { nil }
    func save(_ snapshot: PersistedCache) async throws {}
    func removeAll() async throws {}
}
