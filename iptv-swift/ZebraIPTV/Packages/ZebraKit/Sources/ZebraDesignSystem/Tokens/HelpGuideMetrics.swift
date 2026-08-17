import SwiftUI

/// Every number the Help & Features guide draws with.
///
/// Read off React at `1rem = 16px`, with the Tailwind class named so a later reader can check a value
/// without re-deriving it (`HelpFeatures.screen.tsx`).
public enum HelpGuideMetrics {
    /// `max-w-[120rem]` on the body row (`:222`).
    public static let bodyMaxWidth: CGFloat = 1920
    /// `px-12` on the screen.
    public static let horizontalPadding: CGFloat = 48
    /// `lg:gap-16` between the panel and the ladder.
    public static let columnSpacing: CGFloat = 64
    /// `lg:w-[38rem]` — the ladder is a fixed column, so a long chapter title cannot widen it and shove
    /// the video. The same rule the settings pages' brand column needed.
    public static let ladderWidth: CGFloat = 608

    /// `aspect-video`.
    public static let panelAspectRatio: CGFloat = 16.0 / 9.0
    /// `rounded-[2.5rem]` on the intro panel (`:224`).
    public static let introCornerRadius: CGFloat = 40
    /// `rounded-[1.3rem]` on the video (`:273`).
    public static let videoCornerRadius: CGFloat = 21
    /// `bg-black/60` / `bg-black/40` — one value; the difference is invisible on this background.
    public static let panelFillOpacity: Double = 0.6
    /// `border-white/25`.
    public static let introStrokeOpacity: Double = 0.25
    /// `ring-2`.
    public static let videoFocusStroke: CGFloat = 2

    /// `h-32 w-32 md:h-40 md:w-40` — the TV takes the larger (`:225`).
    public static let brandLogoSize: CGFloat = 160
    /// `mt-8` under the logo.
    public static let brandSpacing: CGFloat = 32
    /// `mt-3` above the clock (`:298`).
    public static let clockSpacing: CGFloat = 12

    /// `gap-1` between rows (`:231`).
    public static let rowSpacing: CGFloat = 4
    /// `px-2 py-4` inside a row (`:82`).
    public static let rowHorizontalPadding: CGFloat = 8
    public static let rowVerticalPadding: CGFloat = 16
    /// `rounded-3xl`.
    public static let rowCornerRadius: CGFloat = 24
    /// `bg-white/10` behind the focused row.
    public static let rowFocusFillOpacity: Double = 0.1
    /// `gap-5` between the bullet and the title.
    public static let bulletSpacing: CGFloat = 20

    /// `h-5 w-5` (`:29`).
    public static let bulletSize: CGFloat = 20
    /// `h-3 w-3` on the tick.
    public static let bulletTickSize: CGFloat = 12
    /// `border-2` / `ring-2`.
    public static let bulletStroke: CGFloat = 2
    /// `ring-white/80` around the current bullet.
    public static let bulletRingOpacity: Double = 0.8
    /// `border-white/50` on a chapter still ahead.
    public static let bulletAheadOpacity: Double = 0.5

    /// `my-8` around the divider, `bg-white/20`.
    public static let dividerSpacing: CGFloat = 32
    public static let dividerOpacity: Double = 0.2
    /// `space-y-3` / `space-y-2` under it.
    public static let captionSpacing: CGFloat = 12

    /// `gap-6` between the two buttons (`:331`).
    public static let buttonSpacing: CGFloat = 24
    /// `mt-16` before `Start Guide`, `mt-12` before the pair — the larger, so the row does not jump when
    /// the guide starts.
    public static let controlsTopPadding: CGFloat = 64
    /// `pb-16` on the screen.
    public static let controlsBottomPadding: CGFloat = 64

    /// How often the clock is read. Not per frame: the ladder only changes when the clock crosses a
    /// chapter boundary, and writing `@Observable` state sixty times a second is the shape of KI-40.
    public static let clockTick: Double = 0.25
}
