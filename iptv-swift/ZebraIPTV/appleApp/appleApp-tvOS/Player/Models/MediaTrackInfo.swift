import Foundation
import ZebraCore




public struct AudioTrack: Identifiable, Equatable {
    public let id: Int
    public let title: String
    public let language: String?
    public let codec: String?
    public let channelCount: Int?
    public let sampleRate: Int?
    public let isDefault: Bool
    public let isSelected: Bool

    public init(
        id: Int,
        title: String,
        language: String? = nil,
        codec: String? = nil,
        channelCount: Int? = nil,
        sampleRate: Int? = nil,
        isDefault: Bool = false,
        isSelected: Bool = false
    ) {
        self.id = id
        self.title = title
        self.language = language
        self.codec = codec
        self.channelCount = channelCount
        self.sampleRate = sampleRate
        self.isDefault = isDefault
        self.isSelected = isSelected
    }

    /// `FA - Farsi` — see `TrackLabel`, which is the rule all three clients share.
    ///
    /// **This used to compose `LANG • 6ch • CODEC` and only fall back to `title`**, so the one part a
    /// human wrote was the one part that never appeared. Codec and channel count are gone with it: they
    /// were tvOS's alone and they are what made these rows unrecognisable beside Flutter's and webOS's.
    public var displayName: String {
        TrackLabel.make(
            label: title,
            language: language,
            fallback: TrackLabel.fallback(kind: .audio, index: id)
        )
    }
}


public struct SubtitleTrack: Identifiable, Equatable {
    public let id: Int
    public let title: String
    public let language: String?
    public let codec: String?
    public let isForced: Bool
    public let isDefault: Bool
    public let isSelected: Bool

    public init(
        id: Int,
        title: String,
        language: String? = nil,
        codec: String? = nil,
        isForced: Bool = false,
        isDefault: Bool = false,
        isSelected: Bool = false
    ) {
        self.id = id
        self.title = title
        self.language = language
        self.codec = codec
        self.isForced = isForced
        self.isDefault = isDefault
        self.isSelected = isSelected
    }

    /// `FA - Farsi` — see `TrackLabel`. Same change as `AudioTrack.displayName`, and `Forced` goes with
    /// the codec: mpv already spells a forced track out in its `title` when the container says so, and
    /// `isForced` is hardcoded `false` on every track this app builds.
    public var displayName: String {
        TrackLabel.make(
            label: title,
            language: language,
            fallback: TrackLabel.fallback(kind: .subtitle, index: id)
        )
    }
}


public struct VideoQuality: Identifiable, Equatable {
    public let id: Int
    public let title: String
    public let width: Int?
    public let height: Int?
    public let fps: Double?
    public let bitrate: Int?
    public let codec: String?
    public let isSelected: Bool

    public init(
        id: Int,
        title: String,
        width: Int? = nil,
        height: Int? = nil,
        fps: Double? = nil,
        bitrate: Int? = nil,
        codec: String? = nil,
        isSelected: Bool = false
    ) {
        self.id = id
        self.title = title
        self.width = width
        self.height = height
        self.fps = fps
        self.bitrate = bitrate
        self.codec = codec
        self.isSelected = isSelected
    }

    public var displayName: String {
        var components: [String] = []
        if let height = height {
            components.append("\(height)p")
        }
        if let fps = fps, fps > 0 {
            components.append(String(format: "%.0ffps", fps))
        }
        if let bitrate = bitrate, bitrate > 0 {
            let mbps = Double(bitrate) / 1_000_000.0
            components.append(String(format: "%.1f Mbps", mbps))
        }
        if let codec = codec {
            components.append(codec.uppercased())
        }
        return components.isEmpty ? title : components.joined(separator: " • ")
    }

    public var detailedName: String {
        var parts: [String] = []

        if let height = height {
            parts.append("\(height)p")
        }

        if let fps = fps, fps > 0 {
            parts.append(String(format: "%.0ffps", fps))
        }

        if let bitrate = bitrate {
            let mbps = Double(bitrate) / 1_000_000
            parts.append(String(format: "%.1f Mbps", mbps))
        }

        if let codec = codec {
            parts.append(codec.uppercased())
        }

        return parts.isEmpty ? displayName : parts.joined(separator: " • ")
    }
}


public struct MediaInfo {
    public let audioTracks: [AudioTrack]
    public let subtitleTracks: [SubtitleTrack]
    public let videoQualities: [VideoQuality]
    public let duration: Double?
    public let videoCodec: String?
    public let audioCodec: String?

    public var hasMultipleAudioTracks: Bool {
        audioTracks.count > 1
    }

    public var hasSubtitles: Bool {
        !subtitleTracks.isEmpty
    }

    public var hasMultipleQualities: Bool {
        videoQualities.count > 1
    }

    public var isHLSOrDASH: Bool {
        hasMultipleQualities
    }
}



public struct VideoMetadata {
    public let title: String?
    public let artist: String?
    public let album: String?
    public let genre: String?
    public let date: String?
    public let description: String?
    public let copyright: String?
    
    public let resolution: VideoResolution?
    public let codec: String?
    public let bitrate: Int?
    public let fps: Double?
    public let hasClosedCaptions: Bool
    
    public let audioCodec: String?
    public let audioChannels: Int?
    public let audioSampleRate: Int?
    public let audioBitrate: Int?
    
    public let containerFormat: String?
    public let fileSize: Int64?
    public let duration: Double?
    
    public struct VideoResolution {
        public let width: Int
        public let height: Int
        
        public var qualityLabel: String {
            if width >= 7680 || height >= 4320 {
                return "8K"
            } else if width >= 3840 || height >= 2160 {
                return "4K"
            } else if width >= 1920 || height >= 1080 {
                return "HD"
            } else if width >= 1280 || height >= 720 {
                return "HD"
            } else {
                return "SD"
            }
        }
        
        public var displayString: String {
            return "\(width)×\(height) (\(qualityLabel))"
        }
    }
    
    public init(
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        genre: String? = nil,
        date: String? = nil,
        description: String? = nil,
        copyright: String? = nil,
        resolution: VideoResolution? = nil,
        codec: String? = nil,
        bitrate: Int? = nil,
        fps: Double? = nil,
        hasClosedCaptions: Bool = false,
        audioCodec: String? = nil,
        audioChannels: Int? = nil,
        audioSampleRate: Int? = nil,
        audioBitrate: Int? = nil,
        containerFormat: String? = nil,
        fileSize: Int64? = nil,
        duration: Double? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.date = date
        self.description = description
        self.copyright = copyright
        self.resolution = resolution
        self.codec = codec
        self.bitrate = bitrate
        self.fps = fps
        self.hasClosedCaptions = hasClosedCaptions
        self.audioCodec = audioCodec
        self.audioChannels = audioChannels
        self.audioSampleRate = audioSampleRate
        self.audioBitrate = audioBitrate
        self.containerFormat = containerFormat
        self.fileSize = fileSize
        self.duration = duration
    }
}

/// Lets a remembered `SubtitlePreference` be matched against this stream's tracks.
///
/// An extension rather than fields on the struct: the matching rules live in `ZebraCore` beside the
/// preference itself, shared with the other two clients' algorithm, and the player's track type should
/// not have to know about them.
extension SubtitleTrack: TrackDescribing {
    public var trackLanguage: String? { language }
    /// `title` is non-optional here and often holds mpv's fallback (`"Sub 2"`), which is not a name the
    /// user chose. `displayName`'s own fallbacks are worse to match on, so the raw title goes out and
    /// `SubtitleLanguage.normalizedTitle` drops it when empty.
    public var trackTitle: String? { title }
}

extension AudioTrack: TrackDescribing {
    public var trackLanguage: String? { language }
    public var trackTitle: String? { title }
}
