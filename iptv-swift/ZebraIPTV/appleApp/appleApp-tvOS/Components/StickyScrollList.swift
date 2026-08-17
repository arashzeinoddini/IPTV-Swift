import SwiftUI



private struct NoFocusEffectButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.clear)
            .contentShape(Rectangle())
    }
}




struct StickyScrollList<Item: Identifiable, ItemView: View>: View where Item.ID: Hashable {


    let items: [Item]
    @Binding var selectedItem: Item?
    @FocusState.Binding var focusedItemID: Item.ID?
    let onItemSelected: (Item) -> Void
    let itemView: (Item, Bool, Bool) -> ItemView


    var itemSpacing: CGFloat = 12
    var horizontalPadding: CGFloat = 4
    var stickyThreshold: CGFloat = 20
    var autoFocusFirst: Bool = true
    var enableStickyFooter: Bool = true
    var menuContent: ((Item) -> AnyView)? = nil


    var hasMoreItems: Bool = false
    var isLoadingMore: Bool = false
    var onLoadMore: (() -> Void)? = nil
    var paginationThreshold: Int = 3


    var itemFocusEnabled: Bool = true

    // Height of each row — used to compute scroll offset.
    // Matches the 64pt item height + itemSpacing used in LiveTVCategoryList / LiveTVChannelGrid.
    var itemHeight: CGFloat = 64

    @State private var showStickyHeader = false
    @State private var showStickyFooter = false
    @State private var lastFocusedItemId: Item.ID? = nil

    // Offset-based scrolling: we translate the LazyVStack upward by this amount
    // so the focused item stays visible. This completely avoids ScrollView +
    // ScrollViewReader + proxy.scrollTo, which on tvOS with scrollDisabled(true)
    // causes the focus engine to emit nil after every programmatic scroll.
    @State private var scrollOffset: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                // Clip region — items that scroll out of bounds are hidden
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        LazyVStack(alignment: .leading, spacing: itemSpacing) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                itemButton(for: item)
                                    .padding(.horizontal, 8)
                                    .id(item.id)
                                    .onAppear {
                                        let threshold = max(0, items.count - paginationThreshold)
                                        if index >= threshold && hasMoreItems && !isLoadingMore {
                                            onLoadMore?()
                                        }
                                    }
                            }
                        }
                        .padding(.horizontal, horizontalPadding)
                        .offset(y: scrollOffset)
                        .animation(.easeInOut(duration: 0.15), value: scrollOffset)
                    }
                    .clipped()

                // Sticky header — ghost copy of selected item pinned to top
                if showStickyHeader, let selected = selectedItem {
                    VStack(spacing: 0) {
                        itemButton(for: selected)
                            .padding(.horizontal, horizontalPadding)
                            .padding(.vertical, 8)
                            .background(
                                ZebraIPTVTheme.Colors.background
                                    .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
                            )
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                // Sticky footer — ghost copy of selected item pinned to bottom
                if showStickyFooter, let selected = selectedItem {
                    VStack(spacing: 0) {
                        Spacer()
                        itemButton(for: selected)
                            .padding(.horizontal, horizontalPadding)
                            .padding(.vertical, 8)
                            .background(
                                ZebraIPTVTheme.Colors.background
                                    .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: -4)
                            )
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onChange(of: focusedItemID) { oldId, newId in
                let ts = String(format: "%.3f", Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000))
                print("[STICKY LIST CtxMenu] [\(ts)] focusedItemID: \(oldId.map { "\($0)" } ?? "nil") → \(newId.map { "\($0)" } ?? "nil")  lastFocused=\(lastFocusedItemId.map { "\($0)" } ?? "nil")")

                if let newId {
                    lastFocusedItemId = newId
                    // Compute scroll offset so the focused item is centred in the viewport.
                    // No ScrollView / proxy.scrollTo involved — just a plain offset on
                    // LazyVStack, which never disrupts the tvOS focus engine.
                    if let idx = items.firstIndex(where: { $0.id == newId }) {
                        let rowH = itemHeight + itemSpacing
                        let itemTop = CGFloat(idx) * rowH
                        let itemCenter = itemTop + itemHeight / 2
                        let viewCenter = geometry.size.height / 2
                        let raw = viewCenter - itemCenter
                        // Clamp: don't scroll above top or below bottom of content
                        let contentHeight = CGFloat(items.count) * rowH - itemSpacing
                        let minOffset = min(0, geometry.size.height - contentHeight)
                        scrollOffset = max(minOffset, min(0, raw))
                    }

                    // Update sticky header/footer visibility
                    if let idx = items.firstIndex(where: { $0.id == newId }) {
                        let rowH = itemHeight + itemSpacing
                        let itemTop = CGFloat(idx) * rowH + scrollOffset
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showStickyHeader = itemTop < -stickyThreshold
                            showStickyFooter = enableStickyFooter && (itemTop + itemHeight > geometry.size.height + stickyThreshold)
                        }
                    }
                } else if menuContent != nil {
                    print("[STICKY LIST CtxMenu] [\(ts)] → nil with menuContent set — retaining lastFocusedItemId=\(lastFocusedItemId.map { "\($0)" } ?? "nil") for 1s")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        if focusedItemID == nil {
                            print("[STICKY LIST CtxMenu] 1s expiry — clearing lastFocusedItemId")
                            lastFocusedItemId = nil
                        } else {
                            print("[STICKY LIST CtxMenu] 1s expiry — focus restored to \(focusedItemID.map { "\($0)" } ?? "nil"), keeping lastFocusedItemId")
                        }
                    }
                } else {
                    lastFocusedItemId = nil
                }
            }
            .onAppear {
                guard autoFocusFirst, let firstItem = items.first else { return }
                print("[STICKY LIST] onAppear: scheduling auto-focus on \(firstItem.id) (current focusedItemID=\(String(describing: focusedItemID)))")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    guard focusedItemID == nil else {
                        print("[STICKY LIST] onAppear delay: focusedItemID already set to \(String(describing: focusedItemID)), skipping")
                        return
                    }
                    print("[STICKY LIST] onAppear delay: setting focusedItemID=\(firstItem.id)")
                    focusedItemID = firstItem.id
                }
            }
        }
    }



    @ViewBuilder
    private func itemButton(for item: Item) -> some View {
        let isSelected = selectedItem?.id == item.id
        let isFocused = focusedItemID == item.id
        let isVisuallyFocused = isFocused || (menuContent != nil && lastFocusedItemId == item.id && focusedItemID == nil)

        if let menuContent {
            Button(action: {
                withAnimation(.easeInOut) {
                    onItemSelected(item)
                }
            }) {
                itemView(item, isSelected, isVisuallyFocused)
            }
            .buttonStyle(NoFocusEffectButtonStyle())
            .focused($focusedItemID, equals: item.id)
            .focusable(itemFocusEnabled)
            .contextMenu { menuContent(item) }
        } else {
            Button(action: {
                withAnimation(.easeInOut) {
                    onItemSelected(item)
                }
            }) {
                itemView(item, isSelected, isFocused)
            }
            .buttonStyle(NoFocusEffectButtonStyle())
            .focused($focusedItemID, equals: item.id)
            .focusable(itemFocusEnabled)
        }
    }
}
