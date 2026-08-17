import Foundation

/// Which engine the Play button opens.
///
/// **Off by default, and that is the point.** The shipped `Player/**` is 7,400 lines of VLCKit with the
/// caching proxy, track selection, the info panel and the seek bar; `MPVPlayerScreen` is a first version
/// that plays and shows a subtitle. Flipping the whole app onto it to try one behaviour would trade a
/// working player for an experiment.
///
/// Same shape as `GalleryLaunchArgument` and `AuthPreviewLaunchArgument`, so it is enabled the same way:
/// Xcode → Product → Scheme → Edit Scheme → Run → Arguments → `-ZebraMPVPlayer`.
public enum MPVPlayerLaunchArgument {
    public static let flag = "-ZebraMPVPlayer"

    /// `arguments` is injectable so the check is testable without launching a process.
    public static func isPresent(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(flag)
    }

    // MARK: - The probe

    /// Opens the player straight from launch, on a URL given on the command line.
    ///
    /// **Why this exists: tvOS has no touch.** Driving the app to its Play button needs a paired remote,
    /// and injecting a tap instead takes the simulator's HID service down with it
    /// (`SimHIDVirtualServiceManager serviceForIndigoHIDData:` → `backboardd` abort). So there is no way
    /// to reach the player from a script through the UI. This skips the UI entirely:
    ///
    /// ```
    /// xcrun simctl launch booted com.zebraiptv.tvOS -ZebraMPVProbe <url>
    /// ```
    ///
    /// Debug-gated at the call site, same as the component gallery.
    public static let probeFlag = "-ZebraMPVProbe"

    /// The URL that followed `-ZebraMPVProbe`, if it parses. `nil` disables the probe.
    public static func probeURL(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> URL? {
        guard let index = arguments.firstIndex(of: probeFlag), index + 1 < arguments.count else {
            return nil
        }
        return URL(string: arguments[index + 1])
    }

    /// Opens the **shipped** player — `VLCPlayerWrapperView`, the 7,400-line one with the controls,
    /// the track picker and the caching proxy — straight from launch.
    ///
    /// ```
    /// xcrun simctl launch booted com.zebraiptv.tvOS -ZebraShippedPlayerProbe <url>
    /// ```
    ///
    /// **Why a second probe.** `-ZebraMPVProbe` reaches `MPVPlayerScreen`, which is a different screen
    /// with different controls, so it can say nothing about the shipped player's behaviour. Every player
    /// bug reported so far has been in the shipped one — Back, the track pickers, the remembered
    /// subtitle — and none of them could be reproduced from a script, because reaching the Play button
    /// needs a session, a feed, and a remote. The tvOS simulator does answer the keyboard (arrows, Enter,
    /// Esc), so once the player is on screen it *can* be driven; getting there was the whole obstacle.
    ///
    /// Debug-gated at the call site, same as the gallery.
    public static let shippedProbeFlag = "-ZebraShippedPlayerProbe"

    /// The URL that followed `-ZebraShippedPlayerProbe`, if it parses.
    public static func shippedProbeURL(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> URL? {
        guard let index = arguments.firstIndex(of: shippedProbeFlag), index + 1 < arguments.count else {
            return nil
        }
        return URL(string: arguments[index + 1])
    }

    /// `-mpvopt key=value`, repeatable. Debug only — a way to try a different video output without a
    /// rebuild, which matters because each rebuild of this app is minutes.
    public static func optionOverrides(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> [(String, String)] {
        var result: [(String, String)] = []
        for (index, argument) in arguments.enumerated() where argument == "-mpvopt" && index + 1 < arguments.count {
            let pair = arguments[index + 1].split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            result.append((String(pair[0]), String(pair[1])))
        }
        return result
    }
}
