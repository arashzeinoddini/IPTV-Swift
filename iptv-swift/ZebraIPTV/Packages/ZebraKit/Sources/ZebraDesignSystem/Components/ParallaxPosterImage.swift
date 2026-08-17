import SwiftUI

// The package also builds for macOS, where the tests run and where there is no `UIImageView` — and no
// focus engine to tilt anything either. The whole type is tvOS/iOS-only rather than stubbed, so a macOS
// caller gets a compile error instead of a silent no-op.
#if canImport(UIKit)
import UIKit

/// tvOS's own focus parallax, wrapped for SwiftUI.
///
/// **This is not a hand-rolled effect and should not become one.** The tilt that follows the user's thumb
/// on the remote, and the specular sheen that sweeps with it, are drawn by the system from the artwork
/// itself — `UIImageView.adjustsImageWhenAncestorFocused`. SwiftUI has no equivalent modifier, so the one
/// line of UIKit is the whole reason this type exists. There is no way to reproduce it from SwiftUI:
/// the remote's touch position is not exposed, and a tilt driven by anything else is a different effect
/// that happens to look similar while standing still.
///
/// ## What comes with it
///
/// The flag is a package: parallax, sheen, **and** the system's own focus scale and shadow. That last
/// pair matters here, because `PosterCard` already grows its own frame on focus — a size the owner tuned
/// on a device across several rounds. The two compose rather than fight: the system's scale is applied to
/// the image *inside* the card's frame, so the card's footprint and growth are untouched and the sheen
/// rides on top. If it ever reads as too much, the thing to turn down is this view, not the card's
/// geometry.
///
/// ## Why it takes a `UIImage` rather than a URL
///
/// Loading stays where it is. `LazyImageView` owns the Kingfisher chain, the placeholder, the failure
/// tile and the fade; this draws what that produced. Splitting it the other way would mean a second
/// image pipeline living inside a design-system leaf.
public struct ParallaxPosterImage: UIViewRepresentable {
    private let image: UIImage
    private let contentMode: UIView.ContentMode
    private let isFocused: Bool

    /// - Parameter isFocused: whether **this card** holds focus.
    ///
    ///   ⚠️ **Load-bearing, and the reason the first version was wrong.** The flag's name says
    ///   *ancestor*, and it means it: the effect fires whenever any ancestor is focused. Inside a
    ///   SwiftUI row the focused ancestor is the row, not the card — so with the flag hard-coded to
    ///   `true`, every mounted card in the row tilted at once. The owner saw three.
    ///
    ///   Gating it on the card's own focus makes the ancestor question moot: an unfocused card has the
    ///   flag off and cannot draw the effect at all, whatever is focused above it.
    public init(image: UIImage, contentMode: UIView.ContentMode = .scaleAspectFill, isFocused: Bool) {
        self.image = image
        self.contentMode = contentMode
        self.isFocused = isFocused
    }

    public func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: image)
        view.adjustsImageWhenAncestorFocused = isFocused
        view.contentMode = contentMode
        view.clipsToBounds = true
        // The card clips to its own rounded rect and the image must fill whatever the card gives it, so
        // the view may never impose its artwork's intrinsic size on the layout.
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    public func updateUIView(_ view: UIImageView, context: Context) {
        if view.image !== image { view.image = image }
        view.contentMode = contentMode
        if view.adjustsImageWhenAncestorFocused != isFocused {
            view.adjustsImageWhenAncestorFocused = isFocused
        }
    }
}
#endif
