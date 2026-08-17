import Foundation

/// "The header card has already been spent" — one bit, shared by Home, Movies and Series.
///
/// S2 §4.2's rule is *"the header card is shown once … there is no way back to the header card for that
/// session."* Inside one screen `HomeViewModel.switchHeroToContentIfNeeded` enforces it. Across the three
/// screens something has to carry the fact, or a guest would be prompted on Home, again on Movies and
/// again on Series — three showings of a card whose whole design is that it appears once.
///
/// React needs no equivalent because its hero reads a **global** store: `MainHero` renders `PublicHero`
/// only while `useActiveHeroMoviesDetailsStore().movieDetails` is empty, and that store is filled the
/// first time any card anywhere takes focus (`components/shared/hero/index.tsx:28-46`). This type is that
/// global, reduced to the one bit the tvOS hero actually branches on.
///
/// A reference type on purpose: the three view models must observe each other's writes, and they are all
/// main-actor, so no synchronization is needed beyond the actor.
@MainActor
public final class HeaderCardLatch {
    public private(set) var isConsumed = false

    public init(isConsumed: Bool = false) {
        self.isConsumed = isConsumed
    }

    /// One-way. There is no `reset()`, deliberately — see the type doc, and S2 §4.2's
    /// "do not turn this into a toggle".
    public func consume() {
        isConsumed = true
    }
}
