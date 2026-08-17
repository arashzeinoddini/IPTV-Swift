import SwiftUI
import FeatureSearch
import UIKit
import ZebraCore
import FeatureHome
import FeaturePerson
import ZebraDesignSystem
import ZebraHero





/// One band of results on the search screen.
///
/// It was `Shared.FeedSection`, a Kotlin type this screen **constructed itself** — twelve fields of which
/// it filled four and passed constants for the rest. Nothing about a search band ever came from Kotlin.
struct SearchSection: Identifiable {
    let id: String
    let name: String
    let kind: SearchSectionKind
    let items: [ZebraCore.FeedItem]
}

enum SearchSectionKind {
    case movie, series, person, live

    var collectionKind: SearchCollectionKind {
        switch self {
        case .movie: return .movie
        case .series: return .series
        case .person: return .person
        case .live: return .live
        }
    }
}

struct SearchableList: View {

    /// **Swift, and it actually searches as you type.** The Kotlin wrapper polled a `StateFlow` every
    /// 500 ms and deliberately did not forward what was typed, so this screen only searched on submit.
    @State private var viewModel = FeatureSearch.SearchViewModel(service: FeedGraph.shared.search)
    @State private var searchText: String = ""
    @FocusState private var focusedContentId: String?
    @State private var focusedItem: ZebraCore.FeedItem?
    @State private var showingPersonDetail = false
    /// The shell's, for the modal latch the Person screen needs — see its `onModalPresented`. This
    /// view is only ever rendered inside the shell, which provides it.
    @EnvironmentObject private var navigationViewModel: NavigationViewModel

    @State private var detailItem: ZebraCore.FeedItem?
    @State private var isShowingDetail = false
    @State private var selectedPersonTmdbId: Int?
    /// The invisible box the owner asked for — mounted only while a hand-off is pending, so it can
    /// never trap a Left press on the way back to the rail. See the overlay in `body`.
    @FocusState private var isBridgeFocused: Bool
    @State private var isHandOffPending = false

    private let horizontalSpacing = Spacing.medium
    @State private var hasPrimedPersonFocus = false
    private let verticalSpacing = Spacing.large
    private let minimumQueryLength = 3

    let focusTrigger: Int
    var onSelectItem: ((ZebraCore.FeedItem) -> Void)?

    /// Details for a chosen result. A seam rather than something this screen builds, for the same reason
    /// `HomeScreen.detailDestination` is one: Details is an app-target view and the screen must not know
    /// how the app assembles it.
    private let detailDestination: ((ZebraCore.FeedItem) -> AnyView)?

    init(
        focusTrigger: Int = 0,
        onSelectItem: ((ZebraCore.FeedItem) -> Void)? = nil,
        detailDestination: ((ZebraCore.FeedItem) -> AnyView)? = nil
    ) {
        self.focusTrigger = focusTrigger
        self.onSelectItem = onSelectItem
        self.detailDestination = detailDestination
    }

    var body: some View {
        // `.searchable`, plus the owner's invisible box. The two hand-off routes the device logs killed
        // are gone for the reasons they named: `resetFocus(in:)` re-resolves to the *rail* (the logged
        // steal — the content's preference has not re-rendered in the turn the reset runs), and a bare
        // `requestFocusUpdate` from UIKit is refused while SwiftUI holds the focused item. What the logs
        // *proved* is the one path every `landed=true` shared: an active `UISearchBarTextField` session
        // being **resigned** drags focus into the keyboard as that session's UI is released.
        //
        // So the hand-off is: the sidebar parks focus on its anchor (its proven exit from the rail), the
        // page mounts the invisible bridge below and moves focus onto it — a SwiftUI `@FocusState`
        // write, the one mover SwiftUI never fights — and the bridge fires
        // `SearchKeyboardFocus.activate()`, which starts a text session on the search field and resigns
        // it. (`.searchFocused` would be the one-line version, but it is unavailable on tvOS.)
        NavigationStack {
            searchResultsContent
                // **The Swift screen, not the KMP one** (KI-57). This route still pointed at
                // `PersonContentView`, whose detail request goes to a path the backend answers with
                // 404 (`DetailApi.kt:447` against `useGetPersonDetailsQuery.ts:57-59`) — so picking a
                // person in search *did* navigate, to a page that showed a skeleton forever. The
                // Details screen's own person route was moved in 85bc4d0; this one was missed.
                .navigationDestination(isPresented: $showingPersonDetail) {
                    if let tmdbId = selectedPersonTmdbId {
                        PersonScreen(
                            model: PersonViewModel(
                                tmdbId: tmdbId,
                                service: FeedGraph.shared.person,
                                queryClient: FeedGraph.shared.queryClient,
                                // Only for the hero's `/minify` while focus is on the credits.
                                feed: FeedGraph.shared.feed
                            ),
                            resumeFocusRequest: focusTrigger,
                            // The shell's own latch — it is what keeps the rail from stealing focus
                            // out of an open modal, and the shipped account modals set the same one.
                            onModalPresented: { navigationViewModel.isModalPresented = $0 },
                            onSelect: { feedItem in
                                // A credit opens through the same push a search result uses, so the
                                // two routes into Details behave alike.
                                // A credit with no `tmdbId` has no Details page to open.
                                detailItem = feedItem.tmdbId == nil ? nil : feedItem
                                isShowingDetail = detailItem != nil
                            }
                        )
                    }
                }
                .navigationDestination(isPresented: $isShowingDetail) {
                    if let detailItem, let detailDestination {
                        detailDestination(detailItem)
                    }
                }
                // The guide strip stays mounted so `SearchKeyboardFocus` always has a registered UIKit
                // environment to aim at; its guide is disarmed except inside an `activate()` window, so
                // it never bounces a Left press meant for the rail.
                .overlay(alignment: .leading) {
                    SearchFocusGuideStrip()
                        .frame(width: Self.focusBridgeWidth)
                        .frame(maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
                // **The invisible box.** Mounted only while a hand-off is pending: it takes focus (the
                // SwiftUI write), hands it to the keyboard (the activate call), and unmounts the moment
                // focus has moved on — so outside the hand-off window it does not exist, and Left from a
                // recent-search chip still reaches the rail.
                .overlay(alignment: .leading) {
                    if isHandOffPending {
                        Color.clear
                            .frame(width: Self.focusBridgeWidth)
                            .frame(maxHeight: .infinity)
                            .focusable(true)
                            .focused($isBridgeFocused)
                            .onChange(of: isBridgeFocused) { _, focused in
                                print("[SEARCH FOCUS] 🌉 bridge focused=\(focused)")
                                if focused {
                                    // The box's whole job: hold SwiftUI's focus hostage until the text
                                    // session is live, then let itself be unmounted so the resign can
                                    // re-resolve with no SwiftUI claim in the way. The unmount *is* the
                                    // `releaseBridge` step — see `SearchKeyboardFocus.beginHandOff`.
                                    SearchKeyboardFocus.beginHandOff {
                                        isHandOffPending = false
                                    }
                                } else {
                                    // Focus moved on (to the keyboard, or the user pressed a direction) —
                                    // the box's job is done either way.
                                    isHandOffPending = false
                                }
                            }
                    }
                }
                .searchable(text: $searchText, prompt: Self.searchPrompt)
                .onSubmit(of: .search) { submitSearch() }
        }
        .onAppear {
            print("[SEARCH FOCUS] 👀 SearchableList.onAppear")
        }
        .onDisappear { print("[SEARCH FOCUS] 🚪 SearchableList.onDisappear") }
        // A Search press while this page is already mounted (re-select, or the sidebar's Right press) —
        // the counter was bumped before the page existed on the *first* press, which is what `.task`
        // below covers.
        .onChange(of: focusTrigger) { _, _ in
            print("[SEARCH FOCUS] 🔁 focusTrigger bumped → hand-off")
            beginKeyboardHandOff()
        }
        .task {
            print("[SEARCH FOCUS] ⏳ SearchableList.task start")
            await viewModel.loadRecents()
            try? await Task.sleep(nanoseconds: 100_000_000)
            print("[SEARCH FOCUS] ✅ SearchableList.task done — recents=\(viewModel.recents.count)")
            // The open path: the sidebar bumped `searchFocusRequest` before this page was built, so no
            // `onChange` will fire — the fresh page starts its own hand-off.
            beginKeyboardHandOff()
        }
        .onChange(of: searchText) { _, newValue in
            print("[SEARCH FOCUS] ⌨️ searchText -> '\(newValue)'")
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            viewModel.updateQuery(trimmed)
        }
    }

    /// Waits for the platform keyboard to actually be installed — moving focus before that is how the
    /// engine ends up with no candidate and the rail steals it back (the `Snapshotting a view
    /// (UIKeyboardImpl) that is not in a visible window` runs) — then mounts the invisible box and puts
    /// focus on it. The box's `onChange` does the rest.
    private func beginKeyboardHandOff(attempt: Int = 0) {
        guard attempt < 20 else {
            print("[SEARCH FOCUS] 🤝 keyboard never became ready — giving up")
            return
        }
        guard SearchKeyboardFocus.keyboardIsReady else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                beginKeyboardHandOff(attempt: attempt + 1)
            }
            return
        }
        print("[SEARCH FOCUS] 🤝 keyboard ready (attempt \(attempt)) — mounting the bridge")
        isHandOffPending = true
        // Next turn, so the box exists before focus is asked of it. A repeat press can find the box
        // still focused from last time — no `onChange` will fire, so start the hand-off directly.
        DispatchQueue.main.async {
            if isBridgeFocused {
                SearchKeyboardFocus.beginHandOff {
                    isHandOffPending = false
                }
            } else {
                isBridgeFocused = true
            }
        }
    }


    // MARK: - Search

    /// Verbatim from the Figma for this screen.
    static let searchPrompt = "Search Movies, Shows, Cast And More"

    /// Narrow enough to sit in the gutter the page's leading inset already leaves, wide enough for the
    /// focus engine to treat it as a target rather than a hairline.
    static let focusBridgeWidth: CGFloat = 8

    private func submitSearch() {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumQueryLength else { return }
        viewModel.updateQuery(trimmed)
    }

    private var searchResultsContent: some View {

        ScrollViewReader { proxy in

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: verticalSpacing) {
                    
                    if !viewModel.recents.isEmpty && searchText.isEmpty {
                        recentSearchesView
                    }

                    let hasAnyResults = !searchFeedSections.isEmpty
                    if viewModel.isSearching {
                        loadingView
                    } else if !hasAnyResults {
                        EmptyView()
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(searchFeedSections, id: \.id) { section in
                                SearchFeedSectionRow(
                                    section: section,
                                    focusedContentId: $focusedContentId,
                                    focusedItem: $focusedItem,
                                    onTap: { item in
                                        switch item.type {
                                        case .movie, .series:
                                            onSelectItem?(item)
                                            // **A push, not a broadcast** (KI-56). While search was a
                                            // `fullScreenCover` it had to dismiss itself and shout
                                            // `.searchNavigateToDetail` at whatever page was underneath —
                                            // and every receiver was a Kotlin screen, so once those
                                            // were ported nothing listened, and choosing a result from
                                            // Home, Movies, Series or Favorites did nothing at all. A
                                            // page pushes its own detail.
                                            detailItem = item
                                            isShowingDetail = true
                                        case .person:
                                            if let tmdbId = item.tmdbId {
                                                selectedPersonTmdbId = tmdbId
                                                showingPersonDetail = true
                                            }
                                        case .live:
                                            onSelectItem?(item)
                                        case .genre:
                                            break
                                        }
                                    },
                                    onNearEnd: { type in
                                        // **Search is paginated, per row.** The first response is page 1
                                        // of every band and carries a `searchId`; each band asks for its
                                        // own next page with that id. React fires three items from the
                                        // end (`SearchFeedRow.tsx:169`).
                                        Task { await viewModel.loadMore(type.collectionKind) }
                                    }
                                )
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .defaultScrollAnchor(.top)
            .contentMargins(0)
            .scrollIndicators(.hidden)

        }

    }
    

    private var emptyState: some View {
        HStack {
            Spacer()

            VStack(alignment: .center, spacing: 8) {
                Spacer()
                Text("Search for something")
                    .font(Font.sfPro(size: 25, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                Text("Type at least \(minimumQueryLength) characters to see results.")
                    .font(Font.sfPro(size: 23, weight: .medium))
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                Spacer()
                
            }
            Spacer()

        }
    }

    private var loadingView: some View {
        VStack(spacing: Spacing.large) {
            ForEach(0..<3, id: \.self) { _ in
                ShimmerWidgetRow()
            }
        }
    }

    private var recentSearchesView: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.medium) {
                    ForEach(viewModel.recents, id: \.self) { query in
                        CustomButton(
                            style: .search,
                            action: {
                                searchText = query
                                viewModel.updateQuery(query)
                            },
                            title: query,
                            icon: "clock",
                            iconPosition: .leading,
                            alignment: .leading,
                            fontSize: 25
                        )
                    }
                }
            }
        }
        .padding(.vertical, Spacing.medium)
    }

    /// The four bands, in React's order: Movies, Series, Persons, Live (`Search.screen.tsx`).
    ///
    /// A band with nothing in it is omitted rather than shown empty.
    private var searchFeedSections: [SearchSection] {
        var sections: [SearchSection] = []

        let movies = viewModel.titles(for: .movie)
        if !movies.isEmpty {
            sections.append(SearchSection(
                id: "search_movies",
                name: "Movies",
                kind: .movie,
                items: movies.map(titleItem)
            ))
        }

        let series = viewModel.titles(for: .series)
        if !series.isEmpty {
            sections.append(SearchSection(
                id: "search_series",
                name: "Series",
                kind: .series,
                items: series.map(titleItem)
            ))
        }

        let persons = viewModel.persons()
        if !persons.isEmpty {
            sections.append(SearchSection(
                id: "search_people",
                name: "People",
                kind: .person,
                items: persons.enumerated().map { idx, person in
                    toContentItem(
                        // The index is part of the id because a person can legitimately appear twice —
                        // once per department — and two rows with one id break the focus engine.
                        id: "person_\(person.tmdbId)_\(idx)",
                        title: person.name ?? "",
                        poster: FeedImageURL.make(from: person.profilePath)?.absoluteString,
                        backdrop: FeedImageURL.make(from: person.profilePath)?.absoluteString,
                        type: "person",
                        summary: person.knownForDepartment,
                        tmdbId: person.tmdbId
                    )
                }
            ))
        }

        let live = viewModel.liveChannels()
        if !live.isEmpty {
            sections.append(SearchSection(
                id: "search_live",
                name: "Live TV",
                kind: .live,
                items: live.map { channel in
                    toContentItem(
                        id: "live_\(channel.streamId)",
                        title: channel.name ?? "",
                        poster: FeedImageURL.make(from: channel.poster)?.absoluteString,
                        backdrop: FeedImageURL.make(from: channel.poster)?.absoluteString,
                        type: "live",
                        streamId: String(channel.streamId),
                        // **The URL rides here.** It is the only place a live channel's stream arrives
                        // outside the channel list, and it is what makes a live result playable before
                        // Live TV has ever been opened.
                        summary: channel.streamLink,
                        categoryName: channel.categoryName
                    )
                }
            ))
        }

        return sections
    }

    private func titleItem(_ title: SearchTitle) -> ZebraCore.FeedItem {
        toContentItem(
            id: "\(title.type ?? "movie")_\(title.tmdbId)",
            title: title.name ?? "",
            poster: FeedImageURL.make(from: title.poster ?? title.backdrop)?.absoluteString,
            backdrop: FeedImageURL.make(from: title.backdrop ?? title.poster)?.absoluteString,
            type: title.type ?? "movie",
            tmdbId: title.tmdbId
        )
    }

    private func toContentItem(
        id: String,
        title: String,
        poster: String?,
        backdrop: String?,
        type: String,
        isPlayable: Bool = true,
        streamId: String? = nil,
        summary: String? = nil,
        categoryName: String? = nil,
        tmdbId: Int? = nil
    ) -> ZebraCore.FeedItem {
        ZebraCore.FeedItem(
            wireID: id,
            tmdbId: tmdbId,
            name: title,
            poster: poster,
            backdrop: backdrop,
            type: FeedItemKind(rawValue: type) ?? .movie,
            isPlayable: isPlayable,
            streamId: streamId.flatMap(Int.init),
            // The live section smuggles the playable URL through `summary`, which is what makes a live
            // result playable before Live TV has ever been opened. `FeedItem` has a field for it.
            streamLink: type == "live" ? summary : nil,
            description: categoryName
        )
    }


}

private struct SearchFeedSectionRow: View {
    let section: SearchSection
    @FocusState.Binding var focusedContentId: String?
    @Binding var focusedItem: ZebraCore.FeedItem?
    var onTap: ((ZebraCore.FeedItem) -> Void)?
    var onNearEnd: ((SearchSectionKind) -> Void)?

    private let horizontalSpacing = Spacing.medium
    @State private var hasPrimedPersonFocus = false

    var body: some View {
        let isPersonSection = section.kind == SearchSectionKind.person
        let isLiveSection = section.kind == SearchSectionKind.live

        ZStack(alignment: .topLeading) {
            Text(section.name)
                .font(Font.sfPro(size: 31, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: isLiveSection ? 32 : horizontalSpacing) {
                    ForEach(Array(section.items.enumerated()), id: \.element.id) { idx, item in
                        itemView(item: item, idx: idx, isPersonSection: isPersonSection, isLiveSection: isLiveSection)
                    }
                }
                .scrollTargetLayout()
            }
            .defaultScrollAnchor(.leading)
            .padding(.top, 45) 
        }

        
    }

    @ViewBuilder
    private func itemView(item: ZebraCore.FeedItem, idx: Int, isPersonSection: Bool, isLiveSection: Bool) -> some View {
        if isPersonSection {
            personItem(item: item, idx: idx)
        } else if isLiveSection {
            liveItem(item: item, idx: idx)
        } else {
            contentItem(item: item, idx: idx)
        }
    }

    /// A person result.
    ///
    /// This used to borrow `CastCrewItemView` and `DetailCastCrewData` from the **legacy Details screen**,
    /// which is how a 5,600-line KMP cluster stayed compiled to serve one card in Search. `PersonCardView`
    /// is the app's own, takes the three things a person has, and belongs to nobody else's screen.
    private func personItem(item: ZebraCore.FeedItem, idx: Int) -> some View {
        Button {
            onTap?(item)
        } label: {
            PersonCardView(
                imageURL: (item.poster ?? item.backdrop).flatMap { URL(string: $0) },
                name: item.name ?? "",
                role: item.description ?? item.type.rawValue
            )
        }
        .buttonStyle(FocusableCardButtonStyle(contentType: "PERSON"))
        .focused($focusedContentId, equals: item.id)
        .onChange(of: focusedContentId) { _, newValue in
            handleFocusChange(newValue: newValue, item: item, idx: idx)
        }
    }

    private func liveItem(item: ZebraCore.FeedItem, idx: Int) -> some View {
        LiveTileView(
            item: item,
            isFocused: focusedContentId == item.id,
            onTap: {
                onTap?(item)
            }
        )
        .focused($focusedContentId, equals: item.id)
        .onChange(of: focusedContentId) { _, newValue in
            handleFocusChange(newValue: newValue, item: item, idx: idx)
        }
    }

    private func contentItem(item: ZebraCore.FeedItem, idx: Int) -> some View {
        ContentCardView(
            imageURL: item.poster.flatMap { URL(string: $0) },
            contentType: item.isPlayable ? "playable" : nil,
            isPlayable: item.isPlayable,
            showsLockForNonPlayable: !(false),
            onTap: {
                onTap?(item)
            }
        )
        .focused($focusedContentId, equals: item.id)
        .onChange(of: focusedContentId) { _, newValue in
            handleFocusChange(newValue: newValue, item: item, idx: idx)
        }
    }

    private func handleFocusChange(newValue: String?, item: ZebraCore.FeedItem, idx: Int) {
        guard newValue == item.id else { return }
        focusedItem = item

        if section.kind == .person && !hasPrimedPersonFocus {
            hasPrimedPersonFocus = true
            let neighborId: String? = {
                if idx > 0 { return section.items[idx - 1].id }
                if idx + 1 < section.items.count { return section.items[idx + 1].id }
                return nil
            }()
            if let neighborId {
                DispatchQueue.main.async {
                    focusedContentId = neighborId
                    DispatchQueue.main.async {
                        focusedContentId = item.id
                    }
                }
            }
        }

        let threshold = max(3, section.items.count - 3)
        if idx >= threshold {
            onNearEnd?(section.kind)
        }
    }
}

struct SearchableList_Previews: PreviewProvider {
    static var previews: some View {
        SearchableList()
            .previewLayout(.sizeThatFits)
    }
}






/// Internal, not private: the live overlay is presented by the shell now that search is a page rather
/// than a cover of its own.
struct SearchLivePlayerOverlayView: View {
    let streamURL: URL
    let channelName: String
    let onDismiss: () -> Void

    @State private var isPlaying = true
    @State private var errorMessage: String?
    @State private var hasRenderedFirstFrame = false
    @State private var retryAttempt: Int? = nil
    @FocusState private var backButtonFocused: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            SimpleLiveTVPlayer(
                streamURL: streamURL,
                channelName: channelName,
                isPlaying: $isPlaying,
                errorMessage: $errorMessage,
                hasRenderedFirstFrame: $hasRenderedFirstFrame,
                retryAttempt: $retryAttempt
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)

            if retryAttempt != nil {
                Color.black.opacity(0.6)
                VStack(spacing: 16) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.2)
                    if let attempt = retryAttempt, attempt >= 2 {
                        Text("Retrying \(attempt)/3")
                            .font(Font.sfPro(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
            } else if !hasRenderedFirstFrame {
                Color.black.opacity(0.35)
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(1.5)
            }

            if let msg = errorMessage, !msg.isEmpty {
                VStack {
                    Text(msg)
                        .font(.headline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.7))
            }

            Button(action: onDismiss) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                    Text("Back")
                }
                .font(Font.sfPro(size: 28, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.2)))
            }
            .buttonStyle(.plain)
            .focused($backButtonFocused)
            .padding(60)
            .onAppear { backButtonFocused = true }
        }
        .onExitCommand(perform: onDismiss)
    }
}

// MARK: - The focus bridge

/// The invisible focusable item the owner described, built with the API that exists for exactly that:
/// `UIFocusGuide`. A guide is a focusable *region* with no pixels that the engine can never actually
/// rest on — the instant a move resolves to it, the engine takes the guide's
/// `preferredFocusEnvironments` instead. That redirect is the "pass it to the keyboard": no synthetic
/// key press has to be faked (tvOS has no public way to fake one), because the redirect *is* the move.
///
/// This matters because the direct requests all failed for a reason the log finally showed: the
/// keyboard's keys are not focusable `UIView`s at all — `firstFocusableView(in: UIKeyboard)` found
/// nothing, and `requestFocusUpdate(to:)` aimed at the field or the keyboard view was refused every
/// time, while a plain directional move from the Home button walks into the keyboard fine. The engine
/// can resolve *into* the keyboard; it just will not be *pointed at* it. A guide's redirect is the
/// resolve path, not the pointing path.
struct SearchFocusGuideStrip: UIViewRepresentable {
    func makeUIView(context: Context) -> SearchFocusGuideView { SearchFocusGuideView() }
    func updateUIView(_ uiView: SearchFocusGuideView, context: Context) {}
}

final class SearchFocusGuideView: UIView {

    let guide = KeyboardFocusGuide()

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Disarmed until `SearchKeyboardFocus.activate` arms it, and disarmed again once the keyboard
        // has focus. Left from a recent-search chip crosses this strip on the way to the rail; an
        // always-armed guide would bounce that press into the keyboard and the rail would be
        // unreachable. A door, not a wall — in both directions.
        guide.isEnabled = false
        addLayoutGuide(guide)
        NSLayoutConstraint.activate([
            guide.topAnchor.constraint(equalTo: topAnchor),
            guide.bottomAnchor.constraint(equalTo: bottomAnchor),
            guide.leadingAnchor.constraint(equalTo: leadingAnchor),
            guide.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { SearchKeyboardFocus.register(self) }
    }

    /// The programmatic half. `UIFocusGuide` is not itself a `UIFocusEnvironment`, so the open path's
    /// `requestFocusUpdate` is aimed at this view instead — and this is what the engine consults while
    /// resolving that request. Same targets as the guide, same lazy lookup.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        guard let window else { return [] }
        if let keyboard = SearchKeyboardFocus.keyboardView(in: window) { return [keyboard] }
        if let field = SearchKeyboardFocus.firstTextField(in: window) { return [field] }
        return []
    }
}

/// Resolves its target lazily, at the moment the engine asks — the keyboard does not exist yet when
/// the guide is created, so a stored `preferredFocusEnvironments` would be stale.
final class KeyboardFocusGuide: UIFocusGuide {
    override var preferredFocusEnvironments: [UIFocusEnvironment]! {
        get {
            guard let window = owningView?.window else { return [] }
            if let keyboard = SearchKeyboardFocus.keyboardView(in: window) {
                return [keyboard]
            }
            if let field = SearchKeyboardFocus.firstTextField(in: window) {
                return [field]
            }
            return []
        }
        set { super.preferredFocusEnvironments = newValue }
    }
}

/// Moves focus into the search keyboard on the open path — Enter on the rail's Search button, where
/// there is no directional move for the guide to catch, so the request has to be made in code.
/// Set by `UIResponder.zebraCaptureFirstResponder` during the sendAction round-trip; a file-scope
/// global because extensions cannot hold storage.
private weak var capturedFirstResponder: UIResponder?

extension UIResponder {
    @objc fileprivate func zebraCaptureFirstResponder() {
        capturedFirstResponder = self
    }
}

enum SearchKeyboardFocus {

    /// `.searchable`'s `UITextField` is not in the hierarchy on the page's first frame — `onAppear`
    /// fires before UIKit has installed the search presentation. So the open path retries: every
    /// 100 ms, up to this many times (~1.5 s), which is generous for one view installation and short
    /// enough that a genuine "the field is never coming" shows up in the log within two seconds.
    private static let maxAttempts = 15

    private static weak var guideHost: SearchFocusGuideView?

    /// The real `UISearchController` from `TVSearchHost` — a UIKit focus environment the engine
    /// resolves natively, unlike anything `.searchable`'s SwiftUI embedding exposed.
    private static weak var searchController: UISearchController?

    static func register(_ host: SearchFocusGuideView) { guideHost = host }

    static func register(_ controller: UISearchController) { searchController = controller }

    /// True once the platform keyboard is actually installed in the key window. The hand-off must not
    /// open its no-candidates window before this: on the page's first build the keyboard is not attached
    /// yet (`Snapshotting a view (UIKeyboardImpl) that is not in a visible window` in the log), every
    /// focus request inside the window then finds nothing to land on, and the rail steals focus back
    /// when it re-enables.
    static var keyboardIsReady: Bool {
        guard let window = keyWindow else { return false }
        return keyboardView(in: window) != nil
    }

    /// Class name of whatever the focus engine reports as focused right now — `UIKeyboard` is the
    /// hand-off's success condition. Read by `SidebarNavigationView` when it closes the hand-off window.
    static var focusedItemName: String {
        guard let window = keyWindow,
              let item = UIFocusSystem.focusSystem(for: window)?.focusedItem else { return "nil" }
        return String(describing: type(of: item))
    }

    /// **The hand-off, in the order the device log of 2026-08-06 dictated.**
    ///
    /// That run finally showed the resign trick working *and* failing in the same breath: the text
    /// session was created (`began=true`), found (`first responder = UISearchBarTextField`) and
    /// resigned — fifteen times — and after every resign the focused item was still
    /// `UIKitFocusableViewResponderItem`: the invisible bridge itself. The release *does* re-resolve
    /// focus, but SwiftUI defends whatever of its own is focused, and the bridge was focused. The
    /// successful `landed=true` rounds all had one thing this run lacked: no SwiftUI focusable holding
    /// on at the moment of the resign.
    ///
    /// So the order is everything, and it is:
    ///  1. get a live text session on the search field (`becomeFirstResponder`, retried until the
    ///     sendAction round-trip actually finds it as first responder);
    ///  2. arm the guide strip, so the re-resolution about to happen has a UIKit path into the keyboard
    ///     from exactly where focus is about to disappear;
    ///  3. **unmount the bridge** (`releaseBridge`) — SwiftUI loses its focused view and has nothing
    ///     left to defend;
    ///  4. next runloop turn: resign the session. The engine re-resolves with no SwiftUI claim in the
    ///     way, and the release drags it into the keyboard — the exact mechanism behind every
    ///     `landed=true` ever logged.
    static func beginHandOff(attempt: Int = 0, releaseBridge: @escaping () -> Void) {
        DispatchQueue.main.async {
            guard attempt < maxAttempts else {
                print("[SEARCH FOCUS] 🌉 hand-off gave up after \(attempt) attempts — asking UIFocusDebugger why")
                diagnose()
                return
            }
            guard let window = keyWindow, keyboardView(in: window) != nil else {
                print("[SEARCH FOCUS] 🌉 keyboard not in the window yet (attempt \(attempt))")
                retryHandOff(after: attempt, releaseBridge: releaseBridge)
                return
            }
            // Step 1 — a live session. `.searchable` registers no `UISearchController`, so the field
            // is found by walking the window; the search presentation installs exactly one `UITextField`.
            guard let responder = currentFirstResponder() else {
                if let field = (searchController?.searchBar).flatMap({ firstTextField(in: $0) }) ?? firstTextField(in: window) {
                    let began = field.becomeFirstResponder()
                    print("[SEARCH FOCUS] 🌉 no first responder — starting the search field's text session (began=\(began))")
                } else {
                    print("[SEARCH FOCUS] 🌉 no first responder and no text field in the window yet")
                }
                retryHandOff(after: attempt, releaseBridge: releaseBridge)
                return
            }
            print("[SEARCH FOCUS] 🌉 session live: \(type(of: responder)) — arming guide, dropping the bridge")

            // Steps 2 and 3.
            guideHost?.guide.isEnabled = true
            releaseBridge()

            // Step 4 — next turn, so SwiftUI has actually processed the unmount before the release.
            DispatchQueue.main.async {
                print("[SEARCH FOCUS] 🌉 resigning \(type(of: responder)) with no SwiftUI focusable left to defend")
                responder.resignFirstResponder()
                if let system = UIFocusSystem.focusSystem(for: window) {
                    if let target: UIFocusEnvironment = searchController ?? guideHost {
                        system.requestFocusUpdate(to: target)
                    }
                    system.updateFocusIfNeeded()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    verifyHandOff(in: window)
                }
            }
        }
    }

    /// Reports *where* focus actually settled — that name is the diagnosis every earlier round lacked.
    /// One shot, no retry: the bridge is gone by now, and yanking focus off whatever the user can see
    /// (a recents chip, the rail) would feel like the app fighting them.
    private static func verifyHandOff(in window: UIWindow) {
        let focused = UIFocusSystem.focusSystem(for: window)?.focusedItem
        let name = focused.map { String(describing: type(of: $0)) } ?? "nil"
        let keyboard = keyboardView(in: window)
        let landed = name.contains("Keyboard") || name.contains("UIKB")
            || ((focused as? UIView).flatMap { view in keyboard.map { view.isDescendant(of: $0) } } ?? false)
        print("[SEARCH FOCUS] 🌉 focusedItem after hand-off = \(name) (landed=\(landed))")

        // Disarm either way — see the note in `SearchFocusGuideView.init`. An armed guide left behind
        // would bounce the next Left press (meant for the rail) back into the keyboard.
        guideHost?.guide.isEnabled = false
        if !landed { diagnose() }
    }

    /// `UIFocusDebugger` is the engine's own explanation — `status()` names the focused item and its
    /// environment chain, and `simulateFocusUpdateRequest(from:)` runs the exact request `activate`
    /// makes and prints why it resolves where it does. Every earlier round guessed; this asks.
    private static func diagnose() {
        print("[SEARCH FOCUS] 🩺 status:\n\(UIFocusDebugger.status())")
        if let controller = searchController {
            print("[SEARCH FOCUS] 🩺 simulate request from searchController:\n\(UIFocusDebugger.simulateFocusUpdateRequest(from: controller))")
        }
        if let host = guideHost {
            print("[SEARCH FOCUS] 🩺 simulate request from guide strip:\n\(UIFocusDebugger.simulateFocusUpdateRequest(from: host))")
        }
    }

    private static func retryHandOff(after attempt: Int, releaseBridge: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            beginHandOff(attempt: attempt + 1, releaseBridge: releaseBridge)
        }
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    /// `sendAction(to: nil)` delivers to the first responder, whoever that is — the documented way
    /// to reach it without walking view hierarchies and guessing classes.
    private static func currentFirstResponder() -> UIResponder? {
        capturedFirstResponder = nil
        UIApplication.shared.sendAction(#selector(UIResponder.zebraCaptureFirstResponder), to: nil, from: nil, for: nil)
        return capturedFirstResponder
    }

    fileprivate static func firstTextField(in view: UIView) -> UITextField? {
        if let field = view as? UITextField { return field }
        for subview in view.subviews {
            if let found = firstTextField(in: subview) { return found }
        }
        return nil
    }

    /// The inline keyboard strip's subtree. The class is UIKit-internal, so this matches by name —
    /// the device log itself prints it (`Snapshotting a view (…, UIKeyboardImpl)`), which is what makes
    /// the match dependable enough here.
    fileprivate static func keyboardView(in view: UIView) -> UIView? {
        if String(describing: type(of: view)).contains("Keyboard") { return view }
        for subview in view.subviews {
            if let found = keyboardView(in: subview) { return found }
        }
        return nil
    }
}
