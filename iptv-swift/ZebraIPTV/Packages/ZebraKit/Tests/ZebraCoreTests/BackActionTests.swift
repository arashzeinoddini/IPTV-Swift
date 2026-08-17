import XCTest
@testable import ZebraCore

/// The Back rule, pinned. It is four lines of logic that decide something the user feels on every
/// screen, and the only reason it is easy to get wrong is that "back" does three different things.
final class BackActionTests: XCTestCase {

    func testAModalTakesThePressBeforeAnythingElse() {
        // React registers modal handlers in the capture phase and stops propagation
        // (`useModalBackButton.ts:26-33`), so nothing below an open modal ever sees Back.
        XCTAssertEqual(
            BackAction.resolve(
                tab: .home, isSidebarFocused: true, isModalPresented: true, isPlayerPresented: true
            ),
            .dismissModal
        )
    }

    func testThePlayerOwnsItsOwnBack() {
        XCTAssertEqual(
            BackAction.resolve(
                tab: nil, isSidebarFocused: false, isModalPresented: false, isPlayerPresented: true
            ),
            .ignore
        )
    }

    func testOnATabBackGoesToThatTabsSidebarItem() {
        XCTAssertEqual(
            BackAction.resolve(
                tab: .movies, isSidebarFocused: false, isModalPresented: false, isPlayerPresented: false
            ),
            .focusSidebar(.movies)
        )
    }

    func testFromTheSidebarOnARootScreenReactExitsTheApp() {
        XCTAssertEqual(
            BackAction.resolve(
                tab: .home, isSidebarFocused: true, isModalPresented: false, isPlayerPresented: false
            ),
            .exitApp
        )
    }

    /// The distinction the owner asked about: a pushed screen has no tab, so Back is a real back.
    func testAPushedScreenPopsRegardlessOfWhereFocusIs() {
        for focused in [true, false] {
            XCTAssertEqual(
                BackAction.resolve(
                    tab: nil,
                    isSidebarFocused: focused,
                    isModalPresented: false,
                    isPlayerPresented: false
                ),
                .pop,
                "a screen with no sidebar tab always pops"
            )
        }
    }

    /// Account is a tab; everything reached *from* it is not. This is the case that decides whether
    /// Back on Help & Features returns to the account menu or jumps to the rail.
    func testAccountIsARootButItsSubPagesAreNot() {
        XCTAssertEqual(
            BackAction.resolve(
                tab: .account, isSidebarFocused: false, isModalPresented: false, isPlayerPresented: false
            ),
            .focusSidebar(.account)
        )
        XCTAssertEqual(
            BackAction.resolve(
                tab: nil, isSidebarFocused: false, isModalPresented: false, isPlayerPresented: false
            ),
            .pop
        )
    }

    func testTheTabsAreReactsList() {
        XCTAssertEqual(
            NavigationTab.allCases.map(\.rawValue),
            ["search", "home", "movies", "series", "lives", "favorites", "playlists", "account"],
            "SIDEBAR_DEFAULT_ITEMS, in its order (constants/index.ts:61-70)"
        )
    }
}
