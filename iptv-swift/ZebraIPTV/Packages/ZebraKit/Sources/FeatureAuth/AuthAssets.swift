import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Where the auth screens get their two images.
///
/// **Two sources, on purpose** (spec §8):
///
/// - **The logo comes from the app target.** `appleApp-tvOS/Assets.xcassets/brand-logo.imageset`
///   already holds the identical mark the web app serves as `logo.svg` / `logo.png`, as a vector
///   PDF with `preserves-vector-representation`, so it stays crisp at both 288 pt (splash) and
///   112 pt (login). Duplicating it into the package would ship a second copy of the same artwork
///   and lose the vector. `tvOSApp.swift` hands it in; `appLogoName` is the one place its catalog
///   name is spelled, so the app-side string and this package cannot drift.
/// - **`intro-bg` comes from the package.** It has no catalog entry, and this slice may not add
///   files under `appleApp/`, so `Sources/FeatureAuth/Resources/intro-bg.png` (copied verbatim from
///   `apps/zebra_webos/public/intro-bg.png`, 1920 × 1080) is a package resource and resolves
///   through `Bundle.module` with no host wiring at all.
///
/// The screens still take `logo:` / `background:` parameters, so a preview or a test can inject
/// anything; these are only the defaults.
public enum AuthAssets {

    /// The `brand-logo` image set in the **app's** asset catalog. Not resolvable from the package —
    /// the host constructs `Image(AuthAssets.appLogoName)` and passes the result in.
    public static let appLogoName = "brand-logo"

    /// React's `/intro-bg.png`, carried by the package. `nil` only if the resource bundle is missing.
    ///
    /// Loaded from the file rather than through `Image("intro-bg", bundle: .module)`: the
    /// name-based lookup returned nothing for a loose (non-asset-catalog) resource in the app build
    /// — verified on the simulator, where the login screen came up black with the bundle sitting
    /// correctly inside the `.app`. Going through `Bundle.module.url(forResource:)` has no such
    /// ambiguity. Decoded once, because it is a 1920 × 1080 PNG and the screens re-render on focus.
    public static var introBackground: Image? { IntroBackgroundCache.image }

    // MARK: - Note on the logo files

    /// **The web logo files are padded; `brand-logo.pdf` is not.** `logo.png`'s ink is 96 × 120
    /// inside a 144 × 144 file (exact alpha bounding box) and `logo.svg`'s is 578 × 693 at 800 ×
    /// 800, while the catalog's PDF is cropped tight to the same artwork (ink aspect 0.833 in all
    /// three). Anyone matching a *web* screenshot point-for-point has to compensate for that
    /// padding; the auth screens do not, because they size the mark the way the native app does —
    /// `.aspectRatio(contentMode: .fit)` into a frame whose width comes from `IntroView` /
    /// `SplashScreenView`. Kept as a note because it is not obvious and it cost an afternoon once.
}

/// Decodes `intro-bg.png` out of the package bundle once, on first use.
private enum IntroBackgroundCache {
    static let image: Image? = {
        guard let url = Bundle.module.url(forResource: "intro-bg", withExtension: "png") else {
            return nil
        }
        #if canImport(UIKit)
        guard let loaded = UIImage(contentsOfFile: url.path) else { return nil }
        return Image(uiImage: loaded)
        #elseif canImport(AppKit)
        guard let loaded = NSImage(contentsOf: url) else { return nil }
        return Image(nsImage: loaded)
        #else
        return nil
        #endif
    }()
}
