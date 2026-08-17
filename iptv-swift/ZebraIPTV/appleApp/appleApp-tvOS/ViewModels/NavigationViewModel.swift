import Foundation
import Combine

class NavigationViewModel: ObservableObject {
    

    @Published var selectedItem: NavigationItem = .home

    @Published var selectionCounter: Int = 0

    @Published var isSidebarExpanded: Bool = false {
        didSet {
            
        }
    }

    @Published var isSidebarFocused: Bool = false {
        didSet {
            
        }
    }

    @Published var isModalPresented: Bool = false

    /// The rail is inert because a screen is pushed on top of the feed — **not** because a modal is up.
    ///
    /// This used to be written into `isModalPresented`, which is read by forty other places that mean
    /// the word literally. On a pushed screen the latch was set the moment focus left the rail and
    /// nothing ever cleared it, so the app spent the rest of that screen's life believing a modal was
    /// open. `BackAction` then resolved every press to `dismissModal` and deferred to a modal that did
    /// not exist — which is why Back did nothing on Details, and why the owner reported that Back
    /// closes neither a dropdown nor a modal.
    ///
    /// Split out rather than deleted: `blocksRailFocus` keeps the four consumers behaving exactly as
    /// before, while everything that asks "is a modal open?" now gets the truth.
    @Published var isRailSuppressedForPushedScreen: Bool = false

    /// What the rail's own guards want: either reason is enough to keep focus off it.
    var blocksRailFocus: Bool { isModalPresented || isRailSuppressedForPushedScreen }

    @Published var shouldHideSidebarForModal: Bool = true

    /// When true, sidebar must not expand (e.g. Live TV moving focus from detail to channels; focus can land on sidebar before our handler runs).
    @Published var suppressSidebarExpansionForContentTransition: Bool = false

    @Published var homeFocusRequest: Int = 0

    @Published var moviesFocusRequest: Int = 0

    @Published var tvShowsFocusRequest: Int = 0

    @Published var favoritesFocusRequest: Int = 0

    @Published var playlistsFocusRequest: Int = 0

    @Published var accountFocusRequest: Int = 0

    @Published var favoritesHasItems: Bool = false {
        didSet {
            
        }
    }

    @Published var homeHasItems: Bool = false {
        didSet {
            
        }
    }

    @Published var contentResumeFocusRequest: Int = 0
    @Published var homeRefreshRequest: Int = 0
    @Published var moviesRefreshRequest: Int = 0
    @Published var tvShowsRefreshRequest: Int = 0
    @Published var favoritesRefreshRequest: Int = 0
    @Published var playlistsRefreshRequest: Int = 0
    @Published var liveTVRefreshRequest: Int = 0
    @Published var searchFocusRequest: Int = 0

    

    func expandSidebar() {
        isSidebarExpanded = true
    }

    func collapseSidebar() {
        isSidebarExpanded = false
    }

    func selectItem(_ item: NavigationItem, forceReload: Bool = false) {
        

        if item != selectedItem {
            selectedItem = item
            
        }

        selectionCounter += 1
        switch item {
        case .favorites:
            
            favoritesHasItems = false
            favoritesFocusRequest += 1
            favoritesRefreshRequest += 1
        case .home:
            
            homeHasItems = false
            homeFocusRequest += 1
        case .movies:
            moviesFocusRequest += 1
            moviesRefreshRequest += 1
        case .seriesTvShows:
            tvShowsFocusRequest += 1
            tvShowsRefreshRequest += 1
        case .playLists:
            playlistsFocusRequest += 1
            playlistsRefreshRequest += 1
        case .liveTvChannel:
            break
        case .account:
            accountFocusRequest += 1
        case .search:
            searchFocusRequest += 1
        default:
            break
        }

        isSidebarFocused = false
        isSidebarExpanded = false
        
    }
}
