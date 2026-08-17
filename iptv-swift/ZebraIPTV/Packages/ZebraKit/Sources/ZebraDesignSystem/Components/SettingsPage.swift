import SwiftUI

/// The frame every account page shares: a centred title and subtitle, then the branded square on the
/// left and the page's own controls on the right.
///
/// React's `AccountSettingLayout` (`AccountSettingLayout.tsx:8-33`) plus what the boards added, and it
/// lives in the design system rather than in a feature because two of them draw with it now — the
/// account menu and the subscription status page. Payment must not have to depend on Account to have a
/// page frame.
public struct SettingsPageLayout<Content: View>: View {
    let title: String
    let description: String
    /// The line under the branded square. On the boards it states the consequence — "Access continues
    /// until Feb 12, 2027" — and on the menu it tracks the focused row.
    var subtitle: String?
    /// The brand mark, handed in by the host.
    ///
    /// This package carries no asset catalog, so it cannot reach the app's `brand-logo` — the same
    /// constraint `FeatureAuth` already solves this way (`AuthAssets`, and `tvOSApp` builds the
    /// `Image`). Before this it drew an SF `play.tv.fill`, which is a generic television and not the
    /// zebra: the owner spotted it against React, whose box holds the real logo
    /// (`AccountSettingLayout.tsx:20`).
    var logo: Image?
    @ViewBuilder let content: Content

    public init(
        title: String,
        description: String,
        subtitle: String? = nil,
        logo: Image?,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.description = description
        self.subtitle = subtitle
        self.logo = logo
        self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            body(content: content)
        }
        .frame(maxWidth: SettingsPageMetrics.pageMaxWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        SettingsPageHeader(title: title, description: description)
    }

    private func body(content: Content) -> some View {
        HStack(alignment: .top, spacing: SettingsPageMetrics.columnSpacing) {
            brandCard
            VStack(alignment: .leading, spacing: SettingsPageMetrics.controlSpacing) {
                content
            }
            .frame(maxWidth: SettingsPageMetrics.contentMaxWidth, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .padding(.top, SettingsPageMetrics.bodyTopPadding)
        .padding(.leading, SettingsPageMetrics.bodyLeadingPadding)
        .padding(.trailing, SettingsPageMetrics.bodyTrailingPadding)
    }

    private var brandCard: some View {
        VStack(spacing: SettingsPageMetrics.brandCaptionSpacing) {
            VStack(spacing: SettingsPageMetrics.brandCardSpacing) {
                ZebraLogo(image: logo)
                    .frame(width: SettingsPageMetrics.brandLogoSize, height: SettingsPageMetrics.brandLogoSize)
                // `IPTV Zebra`, capital Z — React's (`AccountSettingLayout.tsx:21`). `ZebraModalStyle.brandTitle`
                // is the modal header's "IPTV zebra" and is left alone.
                Text(SettingsPageStrings.brandName)
                    .zebraTextStyle(ZebraTypography.settingsBrandWordmark)
                    .foregroundStyle(ZebraColors.textPrimary)
            }
            .frame(width: SettingsPageMetrics.brandCardSide, height: SettingsPageMetrics.brandCardSide)
            .background(
                RoundedRectangle(cornerRadius: SettingsPageMetrics.brandCardCornerRadius, style: .continuous)
                    .fill(ZebraColors.textPrimary.opacity(SettingsPageMetrics.brandCardFillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: SettingsPageMetrics.brandCardCornerRadius, style: .continuous)
                    .strokeBorder(
                        ZebraColors.textPrimary.opacity(SettingsPageMetrics.brandCardStrokeOpacity),
                        lineWidth: SettingsPageMetrics.brandCardStrokeWidth
                    )
            )

            if let subtitle {
                // React's `!text-2xl` with **no** weight and no colour of its own
                // (`AccountSettingLayout.tsx:24`), so it inherits the page's body text. `bodyLarge` is
                // the same 24 but semibold, which read as a second heading under the square.
                Text(subtitle)
                    .zebraTextStyle(ZebraTypography.brandCaption)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .multilineTextAlignment(.center)
            }
        }
        // **The column is the square's width, and the caption wraps inside it.**
        //
        // Without this the caption sets the column's width, and since the caption changes with the
        // focused row, focusing a row with longer copy widened the left column and shoved the whole
        // right-hand list sideways — the owner measured it at about 32 pt between "Manage your account
        // details and sign-in settings" and "Learn what Zebra can do".
        //
        // A layout must not move because of what it says. The square is the fixed thing here, so it
        // sets the width and the words wrap to it.
        .frame(width: SettingsPageMetrics.brandCardSide)
    }
}

/// A row in the account menu: a label, and a chevron pushed to the trailing edge.
///
/// React's is a `Button` with `justify-between` holding a `<span>` and a `ChevronRight`
/// (`Account.screen.tsx:34-46`). `FocusableButton` is the package's pill, so this is only its label.
public struct SettingsRow: View {
    let title: String
    /// The grey value on the right, before the chevron — the boards' `Plan   Yearly ›`. `nil` for a
    /// plain menu row.
    var detail: String?
    let action: () -> Void

    public init(title: String, detail: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.action = action
    }

    public var body: some View {
        FocusableButton(size: .large, isFullWidth: true, action: action) {
            HStack(spacing: SettingsPageMetrics.rowDetailSpacing) {
                Text(title)
                    .zebraTextStyle(ZebraTypography.title)
                Spacer(minLength: 0)
                if let detail {
                    Text(detail)
                        .zebraTextStyle(ZebraTypography.title)
                        .opacity(SettingsPageMetrics.rowDetailOpacity)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: SettingsPageMetrics.chevronSize, weight: .semibold))
                    .opacity(SettingsPageMetrics.chevronOpacity)
            }
        }
    }
}

/// The brand mark inside the branded square.
///
/// `image` is the host's `Image("brand-logo")`. The fallback is a generic glyph and is deliberately
/// *only* a fallback: it is what shipped before this took a parameter, and it looked like a television
/// rather than the product.
public struct ZebraLogo: View {
    private let image: Image?

    public init(image: Image? = nil) {
        self.image = image
    }

    public var body: some View {
        // **The fallback is a diagnostic, not a design.** `play.tv.fill` is what the Profile page drew for
        // a week: it takes `SettingsPageLayout` without a logo, so the branded square held a system TV
        // glyph instead of the wordmark — the owner, twice, *"the profile page's box isn't right"*, while
        // a round of typography fixes went past the actual problem. The layout's `logo` has no default any
        // more, so a caller cannot forget again; this branch survives only for previews and the gallery,
        // which have no asset catalog to read from.
        (image ?? Image(systemName: "play.tv.fill"))
            .resizable()
            // `object-contain` (`AccountSettingLayout.tsx:20`) — the mark is not square, so filling
            // would crop it.
            .aspectRatio(contentMode: .fit)
            .foregroundStyle(ZebraColors.textPrimary)
    }
}

public enum SettingsPageStrings {
    /// `AccountSettingLayout.tsx:21`.
    public static let brandName = "IPTV Zebra"
}


// MARK: - Header

/// The title over its grey line of description, at the top of every page in this section.
///
/// Extracted because Help & Features has the same header and an entirely different body — a video and a
/// chapter ladder where the other pages have the branded square and a row list. Sharing the header is
/// what keeps the two from drifting apart by a few points of padding.
public struct SettingsPageHeader: View {
    private let title: String
    private let description: String

    public init(title: String, description: String) {
        self.title = title
        self.description = description
    }

    public var body: some View {
        VStack(spacing: SettingsPageMetrics.headerSpacing) {
            Text(title)
                .zebraTextStyle(ZebraTypography.titleLarge)
                .foregroundStyle(ZebraColors.textPrimary)
            Text(description)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, SettingsPageMetrics.headerTopPadding)
    }
}
