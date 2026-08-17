import Foundation

/// Persists get_series_info API response (raw JSON) per series + playlist credentials,
/// using file-based cache in NSCachesDirectory (large payload friendly on tvOS).
/// Entries are keyed by seriesId + baseUrl + username so different playlists get separate data.
enum SeriesInfoCache {

    private static let keyPrefix = "series_info_"
    private static let folderName = "series_info"

    private static func cacheKey(seriesId: String, baseUrl: String, username: String) -> String {
        // Stable, process-restart-safe key: base64 of "baseUrl_username", truncated to 32 chars.
        // String.hashValue is randomised per launch so we can't use it here.
        let raw = "\(baseUrl)_\(username)"
        let encoded = Data(raw.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
        let suffix = String(encoded.prefix(32))
        return "\(keyPrefix)\(seriesId)_\(suffix)"
    }

    private static var cacheDirectoryURL: URL? {
        guard let baseURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return baseURL.appendingPathComponent("ZebraIPTV", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    private static func fileURL(for key: String) -> URL? {
        guard let dir = cacheDirectoryURL else { return nil }
        return dir.appendingPathComponent(key, isDirectory: false)
    }

    private static func ensureDirectoryExists() {
        guard let dir = cacheDirectoryURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: nil
            )
        } catch {
            print("⚠️ [SeriesInfo] failed to create cache directory: \(error)")
        }
    }

    /// Persist raw JSON response for get_series_info into cache files.
    static func save(seriesId: String, baseUrl: String, username: String, jsonData: Data) {
        ensureDirectoryExists()
        let key = cacheKey(seriesId: seriesId, baseUrl: baseUrl, username: username)
        guard let url = fileURL(for: key) else { return }
        do {
            try jsonData.write(to: url, options: .atomic)
        } catch {
            print("⚠️ [SeriesInfo] failed to save cache for seriesId=\(seriesId): \(error)")
        }
    }

    /// Load cached raw JSON if present.
    static func load(seriesId: String, baseUrl: String, username: String) -> Data? {
        let key = cacheKey(seriesId: seriesId, baseUrl: baseUrl, username: username)
        guard let url = fileURL(for: key) else { return nil }
        return try? Data(contentsOf: url)
    }
}
