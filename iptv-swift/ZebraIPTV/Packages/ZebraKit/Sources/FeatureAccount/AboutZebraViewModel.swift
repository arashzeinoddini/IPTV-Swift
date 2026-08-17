import Foundation
import Observation
import SwiftUI
import ZebraDesignSystem
import os

/// This build's version, and whether the store has a newer one.
///
/// ## Where the numbers come from
///
/// The installed version is `CFBundleShortVersionString`. This package has no bundle of its own worth
/// reading, but it is linked into the app, so `Bundle.main` **is** the app — no host plumbing needed.
///
/// The store's version comes from Apple's public lookup endpoint, `itunes.apple.com/lookup`, keyed by
/// bundle id. There is no framework API for "is my tvOS app up to date"; the lookup endpoint is how
/// this is done, and it needs no key and no account.
///
/// ## What it does when it cannot tell
///
/// **It says nothing rather than guessing.** A failed lookup, an app not yet on the store, or a
/// version string it cannot compare all resolve to `.unknown`, which draws the version row and no
/// update row at all. Reporting "Up To Date" because a request failed would be a lie the user acts on.
@MainActor
@Observable
public final class AboutZebraViewModel {
    private static let logger = Logger(subsystem: "com.zebraiptv.tvos", category: "about")

    public enum UpdateState: Equatable, Sendable {
        case checking
        case upToDate
        case available
        /// The check failed, or the answer could not be compared.
        case unknown
    }

    public private(set) var state: UpdateState = .checking

    private let bundleId: String
    private let installedVersion: String
    private let lookup: @Sendable (String) async throws -> String?

    /// - Parameters:
    ///   - lookup: injectable so the comparison can be tested without the network. The default is
    ///     Apple's endpoint.
    public init(
        bundleId: String = Bundle.main.bundleIdentifier ?? "",
        installedVersion: String = Bundle.main.shortVersion,
        lookup: (@Sendable (String) async throws -> String?)? = nil
    ) {
        self.bundleId = bundleId
        self.installedVersion = installedVersion
        self.lookup = lookup ?? AppStoreLookup.latestVersion
    }

    public var version: String { installedVersion }

    public func check() async {
        guard state == .checking else { return }
        guard !bundleId.isEmpty else {
            state = .unknown
            return
        }
        do {
            guard let store = try await lookup(bundleId) else {
                // Not on the store yet — a TestFlight-only build hits this, and it is not an error.
                state = .unknown
                return
            }
            state = AppVersion.isNewer(store, than: installedVersion) ? .available : .upToDate
        } catch {
            Self.logger.error("update check failed: \(String(describing: error))")
            state = .unknown
        }
    }

    // MARK: - What the screen reads

    public var hasUpdate: Bool { state == .available }

    public var updateValue: String {
        switch state {
        case .checking: return AccountStrings.checking
        case .upToDate: return AccountStrings.upToDate
        case .available: return AccountStrings.updateAvailable
        case .unknown: return AccountStrings.unknownUpdate
        }
    }

    public var updateTint: Color {
        state == .available ? ZebraColors.textPrimary : ZebraColors.textSecondary
    }

    /// The line under the branded square — the boards give one for each of the two real states.
    public var caption: String {
        switch state {
        case .available: return AccountStrings.updateReadyCaption
        case .upToDate: return AccountStrings.latestVersionCaption
        case .checking, .unknown: return AccountStrings.aboutMenuCaption
        }
    }
}

/// Apple's public lookup, which is the only way to ask this question.
enum AppStoreLookup {
    /// `nil` when the store has never heard of this bundle id — a build that only exists in
    /// TestFlight, which is not a failure.
    static let latestVersion: @Sendable (String) async throws -> String? = { bundleId in
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleId),
            // Without this the endpoint answers from a cache that can be days stale.
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))
        ]
        guard let url = components?.url else { return nil }

        let (data, _) = try await URLSession.shared.data(from: url)
        let payload = try JSONDecoder().decode(LookupResponse.self, from: data)
        return payload.results.first?.version
    }

    private struct LookupResponse: Decodable {
        struct Result: Decodable { let version: String }
        let results: [Result]
    }
}

/// Comparing two dotted version strings.
///
/// Pure, so the awkward cases are testable without a network: `1.10.0` is newer than `1.9.0` even
/// though it sorts earlier as text, and `1.2` and `1.2.0` are the same version.
public enum AppVersion {
    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let a = parts(candidate)
        let b = parts(installed)
        guard !a.isEmpty, !b.isEmpty else { return false }

        for index in 0..<max(a.count, b.count) {
            let left = index < a.count ? a[index] : 0
            let right = index < b.count ? b[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    /// Non-numeric components stop the parse rather than being guessed at, so a build string like
    /// `1.2.0-beta` compares on `1.2.0` and never claims to be newer than itself.
    private static func parts(_ version: String) -> [Int] {
        var result: [Int] = []
        for component in version.split(separator: ".") {
            guard let number = Int(component) else { break }
            result.append(number)
        }
        return result
    }
}

public extension Bundle {
    /// `CFBundleShortVersionString`, or an empty string. The screen shows whatever is there.
    var shortVersion: String {
        infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }
}
