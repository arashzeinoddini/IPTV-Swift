import Foundation

/// ⚠️ **Debug-only console tracing for the login socket. Remove in P-FINAL.**
///
/// Why it exists: a login that never arrives is *invisible* from the app side. The wizard has no
/// timeout by design (**KI-26**), so a push the client fails to recognize or to decode looks exactly
/// like "the user has not clicked the link yet" — which is how the `login_success` / strict-decoding
/// bug survived all the way to a device test. Two lines in the Xcode console tell the owner which of
/// those two it is, with the server's actual bytes attached.
///
/// Nothing here participates in control flow: every emitter is `#if DEBUG` and returns `Void`. The
/// prefixes and the truncation are plain values so a test can pin the exact string the owner is told
/// to search for.
public enum CentrifugoDiagnostics {

    /// A frame that is neither a ping, a `connect` reply, an `error` frame, nor a login push.
    ///
    /// **This is the line to search for when a magic-link click does nothing**: if the server's push
    /// shows up here, its `type` is a spelling `CentrifugoPushType` does not accept.
    public static let unhandledFramePrefix = "[Centrifugo] unhandled frame:"

    /// A frame the client *did* recognize as a login push, whose payload would not decode. Only
    /// `LoginPushData.MissingToken` can cause this now (see that type) — anything else means the
    /// wire shape changed above `pub.data`.
    public static let undecodablePushPrefix = "[Centrifugo] login push failed to decode:"

    /// Long enough for a real login push (~1 KB with a subscription and a playlist), short enough
    /// that the console stays readable.
    public static let maxLoggedFrameLength = 2_000

    /// `text` capped at `limit`, with the number of dropped characters spelled out so a truncated
    /// log is never mistaken for a truncated *frame*.
    public static func truncate(_ text: String, limit: Int = maxLoggedFrameLength) -> String {
        guard limit > 0 else { return "" }
        guard text.count > limit else { return text }
        return "\(text.prefix(limit))… (+\(text.count - limit) more characters)"
    }

    static func logUnhandledFrame(_ text: String) {
        emit(unhandledFramePrefix, text)
    }

    static func logUndecodablePush(_ text: String) {
        emit(undecodablePushPrefix, text)
    }

    private static func emit(_ prefix: String, _ text: String) {
        #if DEBUG
        // `print`, not a logger: this is a temporary debug aid on a debug build, and the owner reads
        // it in the Xcode console. P-FINAL deletes the whole type.
        print("\(prefix) \(truncate(text))")
        #endif
    }
}
