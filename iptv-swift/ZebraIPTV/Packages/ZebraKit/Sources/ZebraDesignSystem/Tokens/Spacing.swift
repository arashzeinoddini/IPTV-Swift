import SwiftUI

/// The spacing scale — a 4-point grid that already matches the web app's default-Tailwind usage 1:1
/// (`gap-2` = 8, `gap-4` = 16, `p-6` = 24, `space-x-8` = 32, `p-10` = 40, `h-16` = 64).
///
/// ⚠️ **The frozen Player imports this type**, and its member names were chosen to match the Kotlin
/// `Spacing` object so that swap could be mechanical. It has happened —
/// `VLCPlayerWrapperView.swift:323` and its neighbours read `Spacing.medium` from here — so renaming a
/// member now breaks `Player/**`, which is frozen and cannot be edited to follow.
/// `small`, `medium`, `large`, `xLarge` and `xxLarge` are the ones it uses, and
/// `PlayerTokenParityTests` covers them.
///
/// Deliberately **not** ported: `WidgetSpacing.vitrinHorizontalSpacing = 16` from KMP — the web's
/// feed row gap is 32 (`ZebraLayout.feedRowItemSpacing`).
public enum Spacing {
    public static let none: CGFloat = 0
    public static let xxxSmall: CGFloat = 2
    public static let xxSmall: CGFloat = 4
    public static let xSmall: CGFloat = 8
    public static let small: CGFloat = 12
    public static let medium: CGFloat = 16
    public static let large: CGFloat = 20
    public static let xLarge: CGFloat = 24
    public static let xxLarge: CGFloat = 32
    public static let xxxLarge: CGFloat = 40
    public static let giant: CGFloat = 48
    public static let xGiant: CGFloat = 64
}
