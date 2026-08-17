import Foundation



@MainActor
public protocol PlayerProtocol: AnyObject {
    

    
    
    
    
    func prepare(url: String, sourceURL: String?, startPositionMs: Int?) async throws

    
    func play()

    
    func pause()

    
    func stop()

    
    func seekTo(positionMs: Int64)

    
    func setVolume(_ volume: Float)

    

    
    func getMediaInfo() -> MediaInfo

    
    func selectAudioTrack(_ trackId: Int)

    
    func selectSubtitleTrack(_ trackId: Int?)

    

    
    var playbackState: PlaybackState { get }

    
    var isBuffering: Bool { get }

    
    var error: PlayerError? { get }
}



public protocol PlayerStateObserver: AnyObject {
    func playerDidUpdateState(_ state: PlaybackState)
    func playerDidUpdateBuffering(_ isBuffering: Bool)
    func playerDidEncounterError(_ error: PlayerError)
}
