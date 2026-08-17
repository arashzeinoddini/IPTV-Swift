import SwiftUI
import ZebraDesignSystem

/// Every number the account pages draw with, read off React at `1rem = 16px`, with the Tailwind class
/// named so a later reader can check it without re-deriving it.
enum AccountMetrics {

    // MARK: Profile — `AccountSetting.screen.tsx:103-196`

    /// `w-32 h-32`.
    static let avatarSize: CGFloat = 128
    /// `w-16 h-16` — the glyph inside it.
    static let avatarGlyphSize: CGFloat = 64
    /// `border-4`.
    static let avatarStrokeWidth: CGFloat = 4
    /// `space-y-8`.
    static let profileSpacing: CGFloat = 32
    /// `max-w-[50.5rem]`.
    static let profileMaxWidth: CGFloat = 808
    /// `!mt-28` above the guest's Sign In button — React's one deliberate override.
    static let guestButtonTopPadding: CGFloat = 112

    // MARK: Help & Features — `HelpFeatures.screen.tsx:208-240`

    /// `px-12`.
    static let helpHorizontalPadding: CGFloat = 48
    /// `aspect-video`.
    static let helpPosterAspect: CGFloat = 16.0 / 9.0
    /// `rounded-[2.5rem]`.
    static let helpPosterCornerRadius: CGFloat = 40
    /// `bg-black/60`.
    static let helpPosterFillOpacity: Double = 0.6
    /// `border-white/25`.
    static let helpPosterStrokeOpacity: Double = 0.25
    /// `lg:w-[38rem]`.
    static let helpChapterColumnWidth: CGFloat = 608
    /// `gap-1` between rungs, `py-3` inside each.
    static let helpChapterSpacing: CGFloat = 4
    static let helpChapterRowPadding: CGFloat = 12
    /// `gap-5` between the dot and the title.
    static let helpDotSpacing: CGFloat = 20
    /// `h-5 w-5`.
    static let helpDotSize: CGFloat = 20
    /// `h-3 w-3` — the tick.
    static let helpTickSize: CGFloat = 12
    /// `ring-2` / `border-2`.
    static let helpDotRingWidth: CGFloat = 2
    /// The ring sits outside the dot, which is what `ring-` does.
    static let helpDotRingScale: CGFloat = 1.4
    /// `ring-white/80`.
    static let helpDotRingOpacity: Double = 0.8
    /// `border-white/50`.
    static let helpDotHollowOpacity: Double = 0.5

    // MARK: About Zebra

    static let infoRowSpacing: CGFloat = 16
    /// Room for the action pill's focus growth — a `scaleEffect` occupies no layout.
    static let actionInset: CGFloat = 40

    // MARK: Confirm modals

    /// `space-y-4` between Cancel and the action.
    static let modalButtonSpacing: CGFloat = 16
    /// `mt-16` under the title.
    static let modalBodyTopPadding: CGFloat = 64
    /// `space-y-6`.
    static let modalContentSpacing: CGFloat = 24
}

public enum AccountStrings {
    public static let brandName = "IPTV Zebra"

    // Account menu — `Account.screen.tsx:32-71`
    public static let accountTitle = "Account"
    /// **The board's, not React's.** React says "Manage your connected sources or add a new one
    /// anytime" (`Account.screen.tsx:32`) — which is about playlists, on a screen that has nothing to
    /// do with them. The board replaced it.
    public static let accountDescription = "Everything related to your zebra experience"

    /// The line under the branded square, which **changes with the focused row** (board 1: it reads
    /// "View your plan and access details" while Subscription is focused). It is the only thing on the
    /// screen that explains what a row leads to, so it is not decoration.
    public static let profileCaption = "Manage your account details and sign-in settings"
    public static let helpCaption = "Learn what Zebra can do"
    public static let subscriptionCaption = "View your plan and access details"
    public static let customizationCaption = "Make Zebra look the way you want"
    public static let aboutCaption = aboutMenuCaption
    public static let comingSoon = "Coming soon"

    // About Zebra — the boards, which are the only specification: React has no such screen.
    public static let aboutDescription = "Manage your connected sources or add a new one anytime."
    public static let infoLabel = "INFO"
    public static let versionLabel = "Version"
    public static let updateLabel = "Update"
    public static let checking = "Checking…"
    public static let upToDate = "Up To Date"
    public static let updateAvailable = "Update Available"
    /// The check could not answer. Not "Up To Date": saying that because a request failed is a lie the
    /// user would act on.
    public static let unknownUpdate = "—"
    public static let updateInAppStore = "Update in App Store"
    public static let updateReadyCaption = "A new version is ready to install."
    public static let latestVersionCaption = "You're using the latest version."
    /// Also the menu row's caption (board 3).
    public static let aboutMenuCaption = "App version and update information"
    public static let profile = "Profile"
    public static let helpAndFeatures = "Help & Features"
    /// The board's line under the Help & Features title. React's screen has the heading alone
    /// (`HelpFeatures.screen.tsx:210`); every other page in this section carries a description and the
    /// board gives this one too.
    public static let helpPageDescription = "Get help and explore zebra features"
    public static let subscription = "Subscription"
    /// **Two rows React does not have.** The board adds them (board 1), so they exist here; neither
    /// has a page behind it yet, which is stated on screen rather than left as a dead press.
    public static let customization = "Customization"
    public static let aboutZebra = "About Zebra"

    // Profile — `AccountSetting.screen.tsx:98-148`
    public static let profileTitle = "Profile"
    public static let profileDescription = "Manage your account details and sign-in settings."
    public static let guestPrompt = "Sign in to continue your Zebra experience."
    public static let signIn = "Sign In"
    public static let logOut = "Log Out"
    public static let deleteAccount = "Delete Account"

    // Log-out modal — `LogoutConfirmModal.tsx:45-84`
    public static let logoutTitle = "Log Out from IPTV?"
    public static let logoutBody =
        "You'll be signed out from your account, but your playlists will stay saved for next time"
    public static let cancel = "Cancel"
    public static let confirmLogOut = "Confirm & Log Out"

    // Delete-account modal — `DeleteAccountConfirmModal.tsx:75-110`
    public static let deleteTitle = "Delete your zebra account?"
    public static let deleteBody =
        "This will permanently remove your account and all saved playlists. you'll need to create a new one if you want to use zebra again."
    public static let deleting = "Deleting..."
    /// Shown in place of `deleteBody` when the request failed.
    ///
    /// React keeps its sheet up on error for a stated reason — *"so user can try again or cancel"*
    /// (`DeleteAccountConfirmModal.tsx:48-52`) — and then only `console.error`s, so on the web the sheet
    /// simply sits there having apparently done nothing. `AccountViewModel.deleteFailed` was ported for
    /// exactly this and nothing read it, which reproduced the gap rather than the intent: a user pressing
    /// **Delete Account** on a dead network got no acknowledgement at all.
    public static let deleteFailedBody =
        "We couldn't delete your account. Check your connection and try again."
}
