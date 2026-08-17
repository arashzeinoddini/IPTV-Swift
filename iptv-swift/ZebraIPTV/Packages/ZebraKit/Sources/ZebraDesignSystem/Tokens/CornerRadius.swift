import SwiftUI

/// The corner-radius scale.
///
/// ⚠️ **The frozen Player imports this type.** Its member names were chosen to match the Kotlin
/// `CornerRadius` object so that swap could be mechanical; it has happened, so renaming a member now
/// breaks `Player/**`, which is frozen and cannot be edited to follow. `medium` (8) and `xLarge` (16) are
/// the ones it uses, and `PlayerTokenParityTests` covers them.
///
/// `xxxxLarge` (32) and `giant` (40) had no Kotlin counterpart; the web uses both.
public enum CornerRadius {
    /// `rounded-none`.
    public static let none: CGFloat = 0
    /// `rounded`.
    public static let xSmall: CGFloat = 4
    /// `rounded-md`.
    public static let small: CGFloat = 6
    /// `rounded-lg` — inputs.
    public static let medium: CGFloat = 8
    /// `rounded-xl` — sidebar item.
    public static let large: CGFloat = 12
    /// `rounded-2xl`.
    public static let xLarge: CGFloat = 16
    /// No direct web equivalent; kept for scale continuity with KMP.
    public static let xxLarge: CGFloat = 20
    /// `rounded-3xl` — every card / poster (28 uses).
    public static let xxxLarge: CGFloat = 24
    /// `rounded-[2rem]` — base Card. New relative to KMP.
    public static let xxxxLarge: CGFloat = 32
    /// `rounded-[2.5rem]` — plan card. New relative to KMP.
    public static let giant: CGFloat = 40
    /// `rounded-full` — every button (26 uses). A large finite value, so it can be used with
    /// `RoundedRectangle` directly; SwiftUI clamps it to half the smaller side.
    public static let circle: CGFloat = 999
}
