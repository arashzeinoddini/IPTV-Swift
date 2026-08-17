import SwiftUI

/// Every number the settings-page frame draws with — the branded square, the header, the row pills.
///
/// Read off React at `1rem = 16px` and reconciled with the boards, with the Tailwind class named so a
/// later reader can check a value without re-deriving it.
public enum SettingsPageMetrics {
    // MARK: Layout — `AccountSettingLayout.tsx:9-32`

    /// `max-w-[114rem]`.
    public static let pageMaxWidth: CGFloat = 1824
    /// `pt-12` on the header.
    public static let headerTopPadding: CGFloat = 48
    /// `mt-5` between title and description.
    public static let headerSpacing: CGFloat = 20
    /// `mt-16` above the body.
    public static let bodyTopPadding: CGFloat = 64
    /// `gap-16` between the square and the controls.
    public static let columnSpacing: CGFloat = 64
    /// `pl-36` / `pr-24`.
    public static let bodyLeadingPadding: CGFloat = 144
    public static let bodyTrailingPadding: CGFloat = 96
    /// `max-w-3xl`.
    public static let contentMaxWidth: CGFloat = 768
    /// `gap-5` between the controls.
    public static let controlSpacing: CGFloat = 20

    /// `h-[29.7rem] w-[29.7rem]`.
    public static let brandCardSide: CGFloat = 475
    /// `rounded-[7rem]`.
    public static let brandCardCornerRadius: CGFloat = 112
    /// `gap-8` **inside** the square.
    ///
    /// It used to stand in for the `gap-10` under the square as well, on the grounds that 8 pt on a
    /// 475 pt square is not worth two constants. That was wrong twice over: the caption sits closer than
    /// it should, and a reader checking the layout against React finds a number that matches one class
    /// and quietly contradicts another.
    public static let brandCardSpacing: CGFloat = 32
    /// `gap-10` between the square and the caption under it (`AccountSettingLayout.tsx:18`).
    public static let brandCaptionSpacing: CGFloat = 40
    /// `h-40 w-40`.
    public static let brandLogoSize: CGFloat = 160
    /// `bg-white/10`.
    public static let brandCardFillOpacity: Double = 0.1
    /// `border border-white/20`.
    public static let brandCardStrokeOpacity: Double = 0.2
    public static let brandCardStrokeWidth: CGFloat = 1

    /// `h-8 w-8`, `opacity-90` (`Account.screen.tsx:45`).
    public static let chevronSize: CGFloat = 32
    public static let chevronOpacity: Double = 0.9


    /// Between a row's title and its trailing value.
    public static let rowDetailSpacing: CGFloat = 16
    /// The boards draw the trailing value in the same size, dimmed rather than recoloured — so it
    /// stays legible on the white focused pill as well as on the dark resting one.
    public static let rowDetailOpacity: Double = 0.6
}
