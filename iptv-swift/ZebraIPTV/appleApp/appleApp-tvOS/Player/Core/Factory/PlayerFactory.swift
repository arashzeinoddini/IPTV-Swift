import Foundation




@MainActor
public enum PlayerFactory {}


public struct PlayerConfiguration {
    public var preferredAudioLanguage: String?
    public var preferredSubtitleLanguage: String?
    public var autoPlay: Bool
    public var cacheEnabled: Bool
    public var hardwareAcceleration: Bool

    public init(
        preferredAudioLanguage: String? = nil,
        preferredSubtitleLanguage: String? = nil,
        autoPlay: Bool = true,
        cacheEnabled: Bool = true,
        hardwareAcceleration: Bool = true
    ) {
        self.preferredAudioLanguage = preferredAudioLanguage
        self.preferredSubtitleLanguage = preferredSubtitleLanguage
        self.autoPlay = autoPlay
        self.cacheEnabled = cacheEnabled
        self.hardwareAcceleration = hardwareAcceleration
    }

    public static var `default`: PlayerConfiguration {
        PlayerConfiguration()
    }
}
