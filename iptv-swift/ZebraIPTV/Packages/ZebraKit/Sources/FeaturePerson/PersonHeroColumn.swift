import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// The person's own hero text: name, birthday, roles.
///
/// ⚠️ **React shows a placeholder image here, never the person.** `backdropImage` is hard-coded to
/// `/person-backdrop-placeholder.png` (`PersonHero.tsx:74`) even though `personData.profilePath` is
/// right there and the screen's own `BackgroundFader` uses it (`Person.screen.tsx:71`). Filed for the
/// owner to classify — tvOS draws the real portrait, because a placeholder where a face belongs reads
/// as a bug on a 4K panel, and the data is present.
/// ## The shape, and why it changed (owner, 2026-08-09)
///
/// This used to be a self-contained band: a 960 pt backdrop trailing-aligned inside a 400 pt slot, with
/// the text beside it. Stacked above the scroller that produced the hard horizontal seam in the owner's
/// screenshot — *"خوشگل و یک‌دست نشد"* — and it is not what either client does.
///
/// **React's backdrop is the whole page.** `Person.screen.tsx:73` mounts `<BackgroundFader
/// image={profilePath} />` at the page root, behind everything, and `ActiveHero` mounts its own when a
/// credit takes over (`ActiveHero.tsx:107-109`). tvOS Home says the same thing in its own idiom:
/// `HomeScreen.body` is a `ZStack` of `HomeHeroView` — full-bleed, unclipped — with the feed scrolling
/// **over** it, and the feed reserves the hero's height with a clear spacer rather than sitting in a
/// box below it (`HomeScreen.rowsColumn:197-199`).
///
/// So this is now the text column only. `PersonScreen` owns the backdrop layer and composes the two the
/// way Home does, which is what makes the screen match the rest of the app.
struct PersonHeroColumn: View {
    let details: PersonDetails

    var body: some View {
        VStack(alignment: .leading, spacing: PersonMetrics.heroLineSpacing) {
            Text(details.name)
                .zebraTextStyle(ZebraTypography.title)
                .foregroundStyle(ZebraColors.textPrimary)

            if let birthday = PersonBirthday.line(details.birthday) {
                Text(birthday)
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
            }

            if !details.roles.isEmpty {
                // `roles.join(' · ')` (`PersonHero.tsx:97`).
                Text(details.roles.joined(separator: " · "))
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
