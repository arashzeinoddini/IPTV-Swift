// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZebraKit",
    platforms: [
        .tvOS(.v18),
        // macOS is required so `swift test` runs on the host (the fast half of the verify gate).
        // **15, not 14**: `onScrollGeometryChange` (tvOS 18 / macOS 15) is what drives
        // `VerticalScrollFade`, and a platform fork to keep a host minimum nobody builds for would be
        // worse than the bump. The build host is macOS 26.
        .macOS(.v15)
    ],
    products: [
        // Single umbrella product. Future targets are appended to `targets:` below so the
        // app target never needs another project.pbxproj change.
        .library(
            name: "ZebraKit",
            targets: ["ZebraCore", "ZebraDesignSystem", "ZebraHero", "FeatureAuth", "FeatureHome", "FeatureDetails", "FeaturePerson", "FeatureAccount", "FeaturePayment", "FeaturePlaylists", "FeatureLiveTV", "FeatureSearch", "FeaturePlayerMPV"]
        )
    ],
    dependencies: [
        // T1.5f §4.7 — sanctioned: the app target already ships Kingfisher (project.pbxproj pins
        // `upToNextMajorVersion` from 7.10.0; this is the same range). Supersedes T1.5b's
        // "no dependencies" note. ZebraDesignSystem only — no other target may import it.
        .package(url: "https://github.com/onevcat/Kingfisher.git", from: "7.10.0"),
        // **libmpv, LGPL variant.** The `MPVKit` product is the non-GPL one — the tvOS binary's own
        // build string reads `-Dgpl=false`, which is what makes it LGPLv2.1+ and the same licence
        // family as the TVVLCKit the app already ships. `MPVKit-GPL` must never be used.
        //
        // It is here rather than in the app target because it is a Swift package: no CocoaPods, no
        // `project.pbxproj` edit, and the same dependency serves iOS and iPadOS later.
        .package(url: "https://github.com/mpvkit/MPVKit.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "ZebraCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "ZebraDesignSystem",
            dependencies: [
                .product(name: "Kingfisher", package: "Kingfisher")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FeatureAuth",
            dependencies: ["ZebraCore", "ZebraDesignSystem"],
            // `intro-bg.png` only. The logo is *not* here: it already ships in the app's asset
            // catalog as `brand-logo`, and the host passes it in (see `AuthAssets`). The
            // background has no catalog entry and `appleApp/` is off-limits to this slice, so the
            // package carries it. `.process` flattens the directory, which is what
            // `Image("intro-bg", bundle: .module)` needs.
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The hero — the *same* hero Home, Movies, Series, Favorites and Details all render.
        //
        // It lived in `FeatureHome` until S7, which is where S2 built it and the right place for it while
        // only feed screens used one. Details renders the identical component (research §1.3a: React's
        // Details hero *is* `HeroCommonUi`, the feed hero), and a feature may not depend on another
        // feature — so rather than a second copy that would drift, the hero moved down a layer. Nothing
        // Home-specific came with it: `HomeHeroView`, `HeroMode` and `resolveHeroBackdropSource` are
        // still `FeatureHome`'s.
        .target(
            name: "ZebraHero",
            dependencies: ["ZebraCore", "ZebraDesignSystem"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FeatureHome",
            dependencies: ["ZebraCore", "ZebraDesignSystem", "ZebraHero"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FeaturePayment",
            dependencies: ["ZebraCore", "ZebraDesignSystem"],
            path: "Sources/FeaturePayment"
        ),
        .target(
            name: "FeatureAccount",
            dependencies: ["ZebraCore", "ZebraDesignSystem"],
            path: "Sources/FeatureAccount"
        ),
        .target(
            name: "FeaturePerson",
            dependencies: ["ZebraCore", "ZebraDesignSystem", "ZebraHero"],
            path: "Sources/FeaturePerson"
        ),
        .target(
            name: "FeatureDetails",
            dependencies: ["ZebraCore", "ZebraDesignSystem", "ZebraHero"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ZebraCoreTests",
            dependencies: ["ZebraCore"],
            // All fixtures live under Tests/ZebraCoreTests/Fixtures/<Area>/ (SWIFT_ARCHITECTURE §4).
            // `.copy` keeps the <Area> subdirectories intact inside the test bundle.
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ZebraDesignSystemTests",
            dependencies: ["ZebraDesignSystem"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeatureAuthTests",
            dependencies: ["FeatureAuth"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeatureHomeTests",
            dependencies: ["FeatureHome", "ZebraHero"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeatureDetailsTests",
            dependencies: ["FeatureDetails"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FeatureSearch",
            dependencies: ["ZebraCore", "ZebraDesignSystem"],
            path: "Sources/FeatureSearch",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FeatureLiveTV",
            dependencies: ["ZebraCore", "ZebraDesignSystem"],
            path: "Sources/FeatureLiveTV",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FeaturePlaylists",
            dependencies: ["ZebraCore", "ZebraDesignSystem"],
            path: "Sources/FeaturePlaylists",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeatureAccountTests",
            dependencies: ["FeatureAccount"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeatureSearchTests",
            dependencies: ["FeatureSearch"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeaturePlaylistsTests",
            dependencies: ["FeaturePlaylists"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FeaturePlayerMPV",
            dependencies: [
                "ZebraCore",
                "ZebraDesignSystem",
                .product(name: "MPVKit", package: "MPVKit")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeaturePlayerMPVTests",
            dependencies: ["FeaturePlayerMPV"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FeaturePaymentTests",
            dependencies: ["FeaturePayment"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
